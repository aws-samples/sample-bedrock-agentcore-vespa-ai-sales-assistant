# Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
# SPDX-License-Identifier: MIT-0

import base64
import json
import logging

logger = logging.getLogger(__name__)


def decode_jwt(token: str) -> dict:
    """Decode JWT payload without cryptographic verification.

    SECURITY NOTE: This function extracts claims from the JWT payload for
    logging and session tracking purposes only. It does NOT verify the token
    signature. Token signature verification is performed by Amazon Cognito
    and Amazon Bedrock AgentCore's CustomJWTAuthorizer before the request
    reaches this application. Do not use the returned claims for authorization
    decisions without upstream signature verification.

    CUSTOMER RESPONSIBILITY: When deploying this sample, ensure that the
    Amazon Cognito User Pool and Amazon Bedrock AgentCore CustomJWTAuthorizer
    are properly configured with the correct discovery URL and allowed client
    IDs. The security of this application depends on these upstream services
    being correctly configured per the AWS Shared Responsibility Model.
    """
    try:
        payload_part = token.split(".")[1]
        padding = 4 - len(payload_part) % 4
        if padding != 4:
            payload_part += "=" * padding
        return json.loads(base64.urlsafe_b64decode(payload_part))
    except Exception:
        logger.debug("Failed to decode JWT payload")
        return {}


def get_user_id(auth_header: str) -> str:
    """Extract user ID (sub claim) from Authorization header."""
    if auth_header.startswith("Bearer "):
        claims = decode_jwt(auth_header[7:])
        return claims.get("sub", "unknown")
    return "unknown"
