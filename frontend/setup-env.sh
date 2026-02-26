#!/bin/bash
set -e

echo "🔧 Setting up frontend .env"
echo ""

if [ -f .env ]; then
  read -p "⚠️  .env already exists. Overwrite? (y/n) " -n 1 -r
  echo
  [[ ! $REPLY =~ ^[Yy]$ ]] && echo "Skipped." && exit 0
fi

AWS_REGION="${AWS_REGION:-us-east-1}"
STACK_NAME="${COGNITO_STACK_NAME:-vespa-sales-agent-auth}"

echo "🔍 Fetching Cognito outputs from stack '$STACK_NAME'..."

OUTPUTS=$(aws cloudformation describe-stacks \
  --region "$AWS_REGION" \
  --stack-name "$STACK_NAME" \
  --query 'Stacks[0].Outputs' \
  --output json 2>/dev/null || echo "")

if [ -z "$OUTPUTS" ] || [ "$OUTPUTS" = "null" ]; then
  echo "❌ Could not fetch stack '$STACK_NAME'."
  echo "   Deploy Cognito first:  cd ../infrastructure && make deploy"
  exit 1
fi

COGNITO_DOMAIN=$(echo "$OUTPUTS" | python3 -c "
import sys, json
for o in json.load(sys.stdin):
    if o['OutputKey'] == 'CognitoDomain': print(o['OutputValue']); break
")

CLIENT_ID=$(echo "$OUTPUTS" | python3 -c "
import sys, json
for o in json.load(sys.stdin):
    if o['OutputKey'] == 'WebClientId': print(o['OutputValue']); break
")

echo "   Cognito Domain: $COGNITO_DOMAIN"
echo "   Web Client ID:  $CLIENT_ID"

# Check if backend has a deployed endpoint
DEPLOYED_URL=""
if [ -f ../backend/.env ]; then
  DEPLOYED_URL=$(grep '^AGENT_ENDPOINT=' ../backend/.env 2>/dev/null | cut -d'=' -f2)
fi

DEPLOYED_LINE=""
if [ -n "$DEPLOYED_URL" ]; then
  DEPLOYED_LINE="VITE_DEPLOYED_BACKEND_URL=${DEPLOYED_URL}"
  echo "   Deployed URL: $DEPLOYED_URL"
fi

cat > .env << EOF
VITE_COGNITO_DOMAIN=${COGNITO_DOMAIN}
VITE_CLIENT_ID=${CLIENT_ID}
VITE_AWS_REGION=${AWS_REGION}
VITE_LOCAL_BACKEND_URL=http://localhost:8083/invocations
${DEPLOYED_LINE}
EOF

echo ""
echo "✅ Created frontend/.env"
