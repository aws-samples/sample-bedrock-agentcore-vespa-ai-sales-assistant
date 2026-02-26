# Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
# SPDX-License-Identifier: MIT-0

import os
import json
import logging
import tempfile
from typing import Any, Dict, List, Optional

log = logging.getLogger(__name__)

_vespa_app = None
_TEMP_DIR = tempfile.gettempdir()
_CERT_PATH = os.path.join(_TEMP_DIR, "vespa_cert.pem")
_KEY_PATH = os.path.join(_TEMP_DIR, "vespa_key.pem")

# Default configuration
DEFAULT_TOPK = int(os.getenv("VESPA_TOPK", "10"))
DEFAULT_SCHEMA = os.getenv("VESPA_SCHEMA", "product")
DEFAULT_COLUMNS = json.loads(
    os.getenv("VESPA_COLUMNS", '["id","category","title","description","average_rating","price"]')
)
VALID_CATEGORIES = [
    "Industrial_and_Scientific",
    "Kindle_Store",
    "Musical_Instruments",
    "Office_Products",
    "Patio_Lawn_and_Garden",
    "Pet_Supplies",
    "Sports_and_Outdoors",
    "Tools_and_Home_Improvement",
    "Toys_and_Games",
]


def _find_local_certs():
    """Auto-detect Vespa certificates from ~/.vespa/.
    
    Priority: VESPA_APP env var (from setup-env.sh) > config.yaml > newest cert dir.
    """
    vespa_dir = os.path.expanduser("~/.vespa")
    if not os.path.isdir(vespa_dir):
        return None, None

    # Priority 1: VESPA_APP env var (set by setup-env.sh)
    # Priority 2: ~/.vespa/config.yaml active application
    active_app = os.getenv("VESPA_APP", "").strip()

    if not active_app:
        config_path = os.path.join(vespa_dir, "config.yaml")
        if os.path.isfile(config_path):
            try:
                with open(config_path) as f:
                    for line in f:
                        if line.strip().startswith("application:"):
                            active_app = line.split(":", 1)[1].strip()
                            break
            except Exception:
                pass

    if active_app:
        cert_dir = os.path.join(vespa_dir, active_app)
        cert = os.path.join(cert_dir, "data-plane-public-cert.pem")
        key = os.path.join(cert_dir, "data-plane-private-key.pem")
        if os.path.isfile(cert) and os.path.isfile(key):
            log.info(f"Vespa certs: {cert_dir}")
            return cert, key

    # Fallback: newest cert directory
    candidates = []
    for entry in sorted(os.listdir(vespa_dir)):
        cert_dir = os.path.join(vespa_dir, entry)
        if os.path.isdir(cert_dir) and entry.endswith(".default"):
            cert = os.path.join(cert_dir, "data-plane-public-cert.pem")
            key = os.path.join(cert_dir, "data-plane-private-key.pem")
            if os.path.isfile(cert) and os.path.isfile(key):
                candidates.append((os.path.getmtime(cert), cert, key, cert_dir))

    if not candidates:
        return None, None

    candidates.sort(reverse=True)
    _, cert, key, cert_dir = candidates[0]
    log.info(f"Vespa certs (newest fallback): {cert_dir}")
    return cert, key


def _get_vespa_app():
    """Lazy-initialize the Vespa client with mTLS certificates."""
    global _vespa_app
    if _vespa_app is not None:
        return _vespa_app

    from vespa.application import Vespa

    vespa_url = os.environ["VESPA_URL"].rstrip("/")

    # Priority: explicit env vars > AWS Secrets Manager > auto-detect from ~/.vespa/
    cert_path = os.getenv("VESPA_CERT_PATH")
    key_path = os.getenv("VESPA_KEY_PATH")
    cert_arn = os.getenv("VESPA_CERT_SECRET_ARN")
    key_arn = os.getenv("VESPA_KEY_SECRET_ARN")

    if cert_path and key_path:
        # Explicit local paths
        _vespa_app = Vespa(url=vespa_url, cert=cert_path, key=key_path)
    elif cert_arn and key_arn:
        # Deployed: fetch from AWS Secrets Manager
        import boto3
        region = os.getenv("AWS_REGION", os.getenv("BEDROCK_REGION", "us-east-1"))
        secrets = boto3.client("secretsmanager", region_name=region)

        log.info(f"Fetching Vespa certs from AWS Secrets Manager (region={region})")
        cert_pem = secrets.get_secret_value(SecretId=cert_arn)["SecretString"]
        key_pem = secrets.get_secret_value(SecretId=key_arn)["SecretString"]

        # Write certs with restricted permissions (owner read/write only)
        old_umask = os.umask(0o177)
        try:
            with open(_CERT_PATH, "w") as f:
                f.write(cert_pem)
            with open(_KEY_PATH, "w") as f:
                f.write(key_pem)
        finally:
            os.umask(old_umask)

        _vespa_app = Vespa(url=vespa_url, cert=_CERT_PATH, key=_KEY_PATH)
    else:
        # Auto-detect from ~/.vespa/ (local dev)
        cert, key = _find_local_certs()
        if cert and key:
            _vespa_app = Vespa(url=vespa_url, cert=cert, key=key)
        else:
            raise ValueError(
                "No Vespa certificates found. Either:\n"
                "  - Run 'vespa auth cert' to generate certs in ~/.vespa/\n"
                "  - Set VESPA_CERT_PATH and VESPA_KEY_PATH in .env\n"
                "  - Set VESPA_CERT_SECRET_ARN and VESPA_KEY_SECRET_ARN for deployed mode"
            )

    log.info(f"Vespa client initialized: {vespa_url}")
    return _vespa_app


def query_products(
    user_query: str,
    categories: List[str],
    filters: List[str],
    topk: int = DEFAULT_TOPK,
    columns: List[str] = DEFAULT_COLUMNS,
    schema: str = DEFAULT_SCHEMA,
) -> List[Dict[str, Any]]:
    """Execute a hybrid search query against Vespa."""
    import vespa.querybuilder as qb
    from vespa.querybuilder import QueryField as qf

    app = _get_vespa_app()

    field_aliases = {"rating": "average_rating"}

    condition_expr = (
        qb.nearestNeighbor(field="embedding", query_vector="q_embedding")
        | qb.userInput(user_query)
    )

    if categories:
        condition_expr = condition_expr & qf("category").in_(*categories)

    if filters:
        parsed = _parse_conditions(filters, field_aliases)
        if parsed:
            condition_expr = condition_expr & qb.all(*parsed)

    query = qb.select(columns).from_(schema).where(condition_expr)
    log.info(f"Vespa query: {query}")

    import time
    start = time.time()
    try:
        resp = app.query(
            yql=query,
            ranking="hybrid",
            body={"input.query(q_embedding)": f"embed({user_query})"},
            hits=topk,
        )
        elapsed = time.time() - start
        log.info(f"Vespa query took {elapsed:.2f}s")
    except Exception as e:
        elapsed = time.time() - start
        log.error(f"Vespa query FAILED after {elapsed:.2f}s: {e}")
        raise

    results = [hit.get("fields", {}) for hit in (resp.hits or [])]
    log.info(f"Vespa results: {len(results)}")
    return results


def _parse_conditions(conditions_list, field_aliases):
    """Parse filter condition strings into Vespa query builder conditions."""
    import re
    import ast
    from vespa.querybuilder import QueryField as qf

    operators = {
        ">": lambda f, v: f > v,
        "<": lambda f, v: f < v,
        "=": lambda f, v: f == v,
        "!=": lambda f, v: f != v,
        ">=": lambda f, v: f >= v,
        "<=": lambda f, v: f <= v,
        "==": lambda f, v: f == v,
    }
    parsed = []

    for cond_str in conditions_list:
        cond_str = str(cond_str).strip()
        # Limit condition string length to prevent abuse
        if len(cond_str) > 500:
            log.warning(f"Skipping oversized condition: {cond_str[:50]}...")
            continue

        if " in " in cond_str:
            match = re.match(r"(\w+)\s+in\s+(.+)", cond_str)
            if match:
                field = field_aliases.get(match.group(1), match.group(1))
                try:
                    raw_value = match.group(2).strip()
                    # Only allow list literals for safety
                    if not raw_value.startswith("["):
                        log.warning(f"Skipping non-list 'in' value: {cond_str}")
                        continue
                    values = ast.literal_eval(raw_value)
                    if isinstance(values, list) and len(values) <= 100:
                        parsed.append(qf(field).in_(*values))
                except (ValueError, SyntaxError) as e:
                    log.warning(f"Could not parse 'in' condition: {cond_str} ({e})")
            continue

        parts = cond_str.split(" ", 2)
        if len(parts) < 3:
            continue

        field, operator, value = parts
        field = field_aliases.get(field, field)

        try:
            value = float(value)
        except Exception:
            value = value.strip().strip("'\"")

        if operator in operators:
            parsed.append(operators[operator](qf(field), value))

    return parsed


def normalize_categories(raw: Any) -> List[str]:
    if not raw:
        return []
    if isinstance(raw, str):
        return [raw.strip()] if raw.strip() else []
    return [str(item).strip() for item in raw if str(item).strip()]


def normalize_filters(raw: Any) -> List[str]:
    if not raw:
        return []
    if isinstance(raw, str):
        return [raw.strip()] if raw.strip() and raw.strip().lower() != "none" else []
    return [str(item).strip() for item in raw if str(item).strip() and str(item).strip().lower() != "none"]
