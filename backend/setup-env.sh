#!/bin/bash
set -e

echo "🔧 Setting up backend .env"
echo ""

if [ -f .env ]; then
  read -p "⚠️  .env already exists. Overwrite? (y/n) " -n 1 -r
  echo
  [[ ! $REPLY =~ ^[Yy]$ ]] && echo "Skipped." && exit 0
fi

# Region
AWS_REGION="${AWS_REGION:-us-east-1}"
echo "   Region: $AWS_REGION"

# Vespa URL — try env var, then vespa CLI
if [ -z "$VESPA_URL" ]; then
  echo "🔍 Detecting Vespa endpoint..."
  VESPA_URL=$(vespa status --format plain 2>/dev/null | grep -oE 'https://[^ ]+' || true)
fi
if [ -z "$VESPA_URL" ]; then
  read -p "   Enter your Vespa URL: " VESPA_URL
fi
echo "   Vespa URL: $VESPA_URL"

# Vespa certificates — find and let user choose
VESPA_DIR="$HOME/.vespa"
VESPA_APP=""
if [ -d "$VESPA_DIR" ]; then
  # Check config.yaml for active app
  if [ -f "$VESPA_DIR/config.yaml" ]; then
    CONFIG_APP=$(grep '^application:' "$VESPA_DIR/config.yaml" 2>/dev/null | cut -d: -f2 | tr -d ' ')
  fi

  # Collect all cert directories
  CERT_DIRS=()
  for d in "$VESPA_DIR"/*.default; do
    [ -f "$d/data-plane-public-cert.pem" ] && [ -f "$d/data-plane-private-key.pem" ] && CERT_DIRS+=("$(basename "$d")")
  done

  if [ ${#CERT_DIRS[@]} -eq 0 ]; then
    echo "   ⚠️  No Vespa certificates found in ~/.vespa/"
    echo "   Run 'vespa auth cert' in your Vespa app directory to generate them."
  elif [ ${#CERT_DIRS[@]} -eq 1 ]; then
    VESPA_APP="${CERT_DIRS[0]}"
    echo "   Vespa cert: $VESPA_APP"
  else
    # Default to config.yaml app if found
    DEFAULT_IDX=1
    for i in "${!CERT_DIRS[@]}"; do
      [ "${CERT_DIRS[$i]}" = "$CONFIG_APP" ] && DEFAULT_IDX=$((i+1))
    done

    echo ""
    echo "   Found multiple Vespa certificate directories:"
    for i in "${!CERT_DIRS[@]}"; do
      marker=""
      [ "${CERT_DIRS[$i]}" = "$CONFIG_APP" ] && marker=" ← active in config.yaml"
      echo "     $((i+1))) ${CERT_DIRS[$i]}${marker}"
    done
    echo ""
    read -p "   Select certificate [${DEFAULT_IDX}]: " CERT_CHOICE
    CERT_CHOICE=${CERT_CHOICE:-$DEFAULT_IDX}
    VESPA_APP="${CERT_DIRS[$((CERT_CHOICE-1))]}"
    echo "   Vespa cert: $VESPA_APP"
  fi
fi

# Cognito — try fetching from the auth stack (optional for local dev)
COGNITO_STACK="${COGNITO_STACK_NAME:-vespa-sales-agent-auth}"
COGNITO_SECTION=""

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
")
  WEB_CLIENT_ID=$(echo "$OUTPUTS" | python3 -c "
import sys, json
for o in json.load(sys.stdin):
    if o['OutputKey'] == 'WebClientId': print(o['OutputValue']); break
")
  M2M_CLIENT_ID=$(echo "$OUTPUTS" | python3 -c "
import sys, json
for o in json.load(sys.stdin):
    if o['OutputKey'] == 'M2MClientId': print(o['OutputValue']); break
")
  COGNITO_DOMAIN=$(echo "$OUTPUTS" | python3 -c "
import sys, json
for o in json.load(sys.stdin):
    if o['OutputKey'] == 'CognitoDomain': print(o['OutputValue']); break
")
  echo "   ✅ Cognito: $USER_POOL_ID"

  COGNITO_SECTION="
# Cognito Authentication (from $COGNITO_STACK stack)
USER_POOL_ID=${USER_POOL_ID}
WEB_CLIENT_ID=${WEB_CLIENT_ID}
M2M_CLIENT_ID=${M2M_CLIENT_ID}
COGNITO_DOMAIN=${COGNITO_DOMAIN}"
else
  echo "   ⚠️  Cognito stack not found (deploy later: cd ../infrastructure && make deploy)"
  COGNITO_SECTION="
# Cognito Authentication (run: cd ../infrastructure && make deploy)
# USER_POOL_ID=
# WEB_CLIENT_ID=
# M2M_CLIENT_ID=
# COGNITO_DOMAIN="
fi

cat > .env << EOF
AWS_REGION=${AWS_REGION}
VESPA_URL=${VESPA_URL}
VESPA_APP=${VESPA_APP}
AGENT_MODEL_ID=global.anthropic.claude-haiku-4-5-20251001-v1:0
BEDROCK_REGION=${AWS_REGION}
${COGNITO_SECTION}
EOF

echo ""
echo "✅ Created backend/.env"
echo "   Run 'make dev' to start the agent."
