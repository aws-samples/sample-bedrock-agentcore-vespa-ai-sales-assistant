# Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
# SPDX-License-Identifier: MIT-0

import logging
import time
from typing import Dict, Any, Optional
from strands import tool
from tools.aws.vespa_client import (
    query_products,
    normalize_categories,
    normalize_filters,
)

logger = logging.getLogger("vespa-tools")

# Dedup: track recent queries to prevent the model from calling twice
_recent_query: Optional[str] = None
_recent_result: Dict[str, Any] = {}
_recent_ts: float = 0


@tool
def vespa_retriever(
    user_query: str,
    search_keywords: str,
    category: Optional[str] = None,
    price_filter: Optional[str] = None,
    rating_filter: Optional[str] = None,
) -> Dict[str, Any]:
    """Search the product catalog using Vespa hybrid search (semantic + keyword).

    Args:
        user_query: The original user query
        search_keywords: Expanded keywords with synonyms for improved search coverage
        category: Product category filter (e.g. Tools_and_Home_Improvement, Office_Products)
        price_filter: Price constraint like "price < 100" or "price >= 50"
        rating_filter: Rating constraint like "average_rating >= 4.0"

    Returns:
        Dict with search results including product details
    """
    global _recent_query, _recent_result, _recent_ts

    # Input validation
    if not user_query or not user_query.strip():
        return {"error": "user_query is required and cannot be empty"}
    if len(user_query) > 2000:
        return {"error": "user_query exceeds maximum length of 2000 characters"}
    if search_keywords and len(search_keywords) > 2000:
        return {"error": "search_keywords exceeds maximum length of 2000 characters"}

    logger.info(
        f"vespa_retriever: query='{user_query[:100]}', keywords='{(search_keywords or '')[:100]}', "
        f"category='{category}', price='{price_filter}', rating='{rating_filter}'"
    )

    # Dedup: if exact same parameters within 60s, return cached result
    now = time.time()
    cache_key = f"{user_query}|{search_keywords}|{category}|{price_filter}|{rating_filter}"
    if _recent_query == cache_key and _recent_result and (now - _recent_ts) < 60:
        logger.info(f"vespa_retriever: DEDUP — returning cached result for '{user_query}'")
        return {**_recent_result, "note": "Results already retrieved. Present these to the user."}

    search_text = search_keywords if search_keywords else user_query

    categories = normalize_categories([category] if category else [])
    filters = normalize_filters(
        [f for f in [price_filter, rating_filter] if f]
    )

    results = query_products(
        user_query=search_text,
        categories=categories,
        filters=filters,
    )

    result = {
        "user_query": user_query,
        "search_keywords": search_text,
        "category": categories[0] if len(categories) == 1 else categories,
        "filters": filters,
        "result_count": len(results),
        "results": results,
    }

    _recent_query = cache_key
    _recent_result = result
    _recent_ts = now
    return result
