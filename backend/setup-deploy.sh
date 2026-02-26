#!/bin/bash
set -e

echo "🚀 Preparing backend .env for AWS deployment"
echo ""

if [ ! -f .env ]; then
  echo "❌ .env not found. Run ./setup-env.sh first."
  exit 1
fi

AWS_REGION=$(grep '^AWS_REGION=' .env | cut -d'=' -f2)
if [ -z "$AWS_REGION" ]; then
  AWS_REGION="us-east-1"
fi

# 1. Find Vespa secrets in Secrets Manager
echo "🔍 Looking for Vespa secrets in Secrets Manager..."
SECRETS=$(aws secretsmanager list-secrets --region "$AWS_REGION" \
  --query 'SecretList[?contains(Name, `vespa/`)].{Name:Name,ARN:ARN}' \
  --output json 2>/dev/null || echo "[]")

CERT_ARN=$(echo "$SECRETS" | python3 -c "
import sys, json
for s in json.load(sys.stdin):
    if '/cert' in s['Name']: print(s['ARN']); break
" 2>/dev/null || true)

KEY_ARN=$(echo "$SECRETS" | python3 -c "
import sys, json
for s in json.load(sys.stdin):
    if '/key' in s['Name']: print(s['ARN']); break
" 2>/dev/null || true)

if [ -z "$CERT_ARN" ] || [ -z "$KEY_ARN" ]; then
  echo "❌ Vespa secrets not found in Secrets Manager."
  echo "   Run './setup-secrets.sh' from the repo root first."
  exit 1
fi
echo "   ✅ Cert: $CERT_ARN"
echo "   ✅ Key:  $KEY_ARN"

# 2. Get M2M client secret from Cognito
echo "🔍 Fetching M2M client secret..."
COGNITO_STACK="${COGNITO_STACK_NAME:-vespa-sales-agent-auth}"

USER_POOL_ID=$(grep '^USER_POOL_ID=' .env | cut -d'=' -f2)
M2M_CLIENT_ID=$(grep '^M2M_CLIENT_ID=' .env | cut -d'=' -f2)

if [ -z "$USER_POOL_ID" ] || [ -z "$M2M_CLIENT_ID" ]; then
  # Try fetching from stack
  OUTPUTS=$(aws cloudformation describe-stacks \
    --region "$AWS_REGION" \
    --stack-name "$COGNITO_STACK" \
    --query 'Stacks[0].Outputs' \
    --output json 2>/dev/null || echo "")

  if [ -n "$OUTPUTS" ] && [ "$OUTPUTS" != "null" ]; then
    USER_POOL_ID=$(echo "$OUTPUTS" | python3 -c "
import sys, json
for o in json.load(sys.stdin):
    if o['OutputKey'] == 'UserPoolId': print(o['OutputValue']); break
" 2>/dev/null || true)
    M2M_CLIENT_ID=$(echo "$OUTPUTS" | python3 -c "
import sys, json
for o in json.load(sys.stdin):
    if o['OutputKey'] == 'M2MClientId': print(o['OutputValue']); break
" 2>/dev/null || true)
  fi
fi

M2M_CLIENT_SECRET=""
if [ -n "$USER_POOL_ID" ] && [ -n "$M2M_CLIENT_ID" ]; then
  M2M_CLIENT_SECRET=$(aws cognito-idp describe-user-pool-client \
    --region "$AWS_REGION" \
    --user-pool-id "$USER_POOL_ID" \
    --client-id "$M2M_CLIENT_ID" \
    --query 'UserPoolClient.ClientSecret' \
    --output text 2>/dev/null || true)
  [ -n "$M2M_CLIENT_SECRET" ] && echo "   ✅ M2M secret fetched"
fi

# 3. Append deployment vars to .env (remove old ones first)
grep -v '^VESPA_CERT_SECRET_ARN=' .env | \
  grep -v '^VESPA_KEY_SECRET_ARN=' | \
  grep -v '^M2M_CLIENT_SECRET=' | \
  grep -v '^AGENT_ENDPOINT=' > .env.tmp
mv .env.tmp .env

cat >> .env << EOF

# AWS Deployment (auto-populated by setup-deploy.sh)
VESPA_CERT_SECRET_ARN=${CERT_ARN}
VESPA_KEY_SECRET_ARN=${KEY_ARN}
M2M_CLIENT_SECRET=${M2M_CLIENT_SECRET}
AGENT_ENDPOINT=
EOF

echo ""
echo "✅ Deployment vars added to .env"
echo ""
echo "Next steps:"
echo "  1. make build-and-push"
echo "  2. make deploy"
