# Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
# SPDX-License-Identifier: MIT-0

import logging
from typing import Dict, Any, Optional
from strands import tool

logger = logging.getLogger("search-tools")


@tool
def web_search(
    keywords: str,
    max_results: Optional[int] = 5,
) -> Dict[str, Any]:
    """Search the web for current information using DuckDuckGo.

    Use for weather, news, general knowledge, how-to guides, or anything
    outside the product catalog.

    Args:
        keywords: Search terms
        max_results: Number of results to return (default 5)

    Returns:
        Dict with search results including title, url, and snippet
    """
    from ddgs import DDGS

    logger.info(f"web_search: keywords='{keywords}', max_results={max_results}")

    try:
        results = DDGS().text(keywords, region="us-en", max_results=max_results or 5)

        if not results:
            return {"status": "success", "keywords": keywords, "count": 0, "results": []}

        formatted = [
            {
                "position": idx,
                "title": r.get("title", ""),
                "url": r.get("href", ""),
                "snippet": r.get("body", ""),
            }
            for idx, r in enumerate(results, 1)
        ]

        return {
            "status": "success",
            "keywords": keywords,
            "count": len(formatted),
            "results": formatted,
        }

    except Exception as e:
        logger.error(f"Web search error: {e}")
        return {"status": "error", "keywords": keywords, "error": str(e)}
