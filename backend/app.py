# Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
# SPDX-License-Identifier: MIT-0

import os
import logging
from typing import Optional
from dotenv import load_dotenv

# Load environment variables BEFORE importing tools (they read env vars at import time)
load_dotenv()

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import StreamingResponse
from pydantic import BaseModel
from strands import Agent
from strands.models.bedrock import BedrockModel
from strands_tools import current_time
from tools.vespa_tools import vespa_retriever
from tools.search_tools import web_search
from streaming import parse_agent_events
from utils import get_user_id

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger("vespa-sales-agent")

app = FastAPI()

# CORS: Allow all origins for development and sample deployment.
# For production use, restrict allow_origins to your specific domain(s).
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

SYSTEM_PROMPT = """You are a friendly retail sales assistant who helps shoppers discover products that match their needs.

Available tools:
1. vespa_retriever - Search the Amazon e-commerce product catalog
   Parameters:
   - user_query (required): The original user query
   - search_keywords (required): Expanded keywords with synonyms for improved search coverage
   - category (optional): Product category filter
   - price_filter (optional): Price constraint like "price < 100" (prices are in cents, so $30 = 3000)
   - rating_filter (optional): Rating constraint like "average_rating >= 4.0"

   Valid categories: Tools_and_Home_Improvement, Industrial_and_Scientific, Musical_Instruments,
   Office_Products, Patio_Lawn_and_Garden, Pet_Supplies, Sports_and_Outdoors, Toys_and_Games, Kindle_Store

   Examples:
   - "screwdriver" → search_keywords: "screwdriver set magnetic precision toolkit Phillips flathead torx", category: "Tools_and_Home_Improvement"
   - "laptop under $500" → search_keywords: "laptop notebook computer portable", category: "Office_Products", price_filter: "price < 50000"
   - "highly rated dog toys" → search_keywords: "dog toys chew fetch interactive", category: "Pet_Supplies", rating_filter: "average_rating >= 4.0"

2. web_search - Search the web for current information
   Use for: weather, news, general knowledge, how-to guides
   Parameters: keywords (required), max_results (optional)

Tool Selection:
- Product shopping queries → vespa_retriever (always expand keywords!)
- Weather/news/general info → web_search

Response Guidelines:
- Call tools immediately - don't ask clarifying questions first
- Always expand search_keywords with synonyms and related terms
- Provide specific, actionable product recommendations
- Call vespa_retriever ONCE per query
- Do not mention internal system behavior
"""

model = BedrockModel(
    model_id=os.getenv("AGENT_MODEL_ID", "global.anthropic.claude-haiku-4-5-20251001-v1:0"),
    max_tokens=4000,
    temperature=0.7,
    region_name=os.getenv("BEDROCK_REGION", "us-east-1"),
)

# Agent instances per session
agents: dict[str, Agent] = {}


def get_or_create_agent(session_id: str, user_id: str) -> Agent:
    """Get or create an agent instance per session."""
    if session_id not in agents:
        logger.info(f"Creating vespa sales agent for session {session_id}")
        agents[session_id] = Agent(
            name="Vespa Sales Agent",
            model=model,
            system_prompt=SYSTEM_PROMPT,
            tools=[
                current_time,
                vespa_retriever,
                web_search,
            ],
            callback_handler=None,
            trace_attributes={
                "session.id": session_id,
                "user.id": user_id,
            },
        )
    return agents[session_id]


class InvocationRequest(BaseModel):
    prompt: Optional[str] = None

# Maximum prompt length to prevent abuse (characters)
MAX_PROMPT_LENGTH = 10000


@app.get("/ping")
def health_check():
    """Health check endpoint"""
    return {"status": "healthy"}


@app.post("/invocations")
async def invocations(payload: InvocationRequest, request: Request):
    """Main agent invocation endpoint with streaming.

    Security: Input validation is performed on prompt length. Authentication
    is handled upstream by Amazon Cognito and Amazon Bedrock AgentCore's
    CustomJWTAuthorizer before requests reach this endpoint.
    """
    session_id = request.headers.get(
        "X-Amzn-Bedrock-AgentCore-Runtime-Session-Id", "unknown"
    )
    user_id = get_user_id(request.headers.get("Authorization", ""))

    if not payload.prompt:
        return {"error": "No prompt provided"}

    if len(payload.prompt) > MAX_PROMPT_LENGTH:
        return {"error": f"Prompt exceeds maximum length of {MAX_PROMPT_LENGTH} characters"}

    logger.info(f"Session: {session_id}, User: {user_id}, Prompt length: {len(payload.prompt)}")

    agent = get_or_create_agent(session_id, user_id)
    agent_stream = agent.stream_async(payload.prompt)
    parsed_stream = parse_agent_events(agent_stream)

    return StreamingResponse(parsed_stream, media_type="application/x-ndjson")
