#!/bin/bash
set -e

AWS_REGION="${AWS_REGION:-us-east-1}"
STACK_NAME="${COGNITO_STACK_NAME:-vespa-sales-agent-auth}"

echo "👤 Create a Cognito user"
echo ""

# Fetch User Pool ID
USER_POOL_ID=$(aws cloudformation describe-stacks \
  --region "$AWS_REGION" \
  --stack-name "$STACK_NAME" \
  --query 'Stacks[0].Outputs[?OutputKey==`UserPoolId`].OutputValue' \
  --output text 2>/dev/null || echo "")

if [ -z "$USER_POOL_ID" ] || [ "$USER_POOL_ID" = "None" ]; then
  echo "❌ Could not find Cognito stack '$STACK_NAME'."
  echo "   Deploy it first:  make deploy"
  exit 1
fi

echo "   User Pool: $USER_POOL_ID"
echo ""

read -p "Would you like to create or update a Cognito user? (y/n) " -n 1 -r
echo ""
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
  echo "⏭️  Skipped."
  exit 0
fi

echo ""
read -p "Email: " USER_EMAIL
if [ -z "$USER_EMAIL" ]; then
  echo "❌ Email is required."
  exit 1
fi

read -s -p "Password (min 8 chars, upper+lower+number): " USER_PASSWORD
echo ""
if [ -z "$USER_PASSWORD" ]; then
  echo "❌ Password is required."
  exit 1
fi

echo ""
echo "🔐 Creating user..."

# Check if user already exists
if aws cognito-idp admin-get-user \
  --region "$AWS_REGION" \
  --user-pool-id "$USER_POOL_ID" \
  --username "$USER_EMAIL" > /dev/null 2>&1; then
  echo "   User already exists. Updating password..."
else
  aws cognito-idp admin-create-user \
    --region "$AWS_REGION" \
    --user-pool-id "$USER_POOL_ID" \
    --username "$USER_EMAIL" \
    --user-attributes Name=email,Value="$USER_EMAIL" \
    --message-action SUPPRESS \
    > /dev/null
fi

aws cognito-idp admin-set-user-password \
  --region "$AWS_REGION" \
  --user-pool-id "$USER_POOL_ID" \
  --username "$USER_EMAIL" \
  --password "$USER_PASSWORD" \
  --permanent

echo ""
echo "✅ User ready: $USER_EMAIL"
echo "   Use these credentials to sign in to the app."
