#!/bin/bash
set -e

echo "🔐 Setting up Vespa credentials in AWS Secrets Manager"
echo ""

# Find all Vespa certificate directories
echo "📁 Looking for Vespa credentials..."
CERT_DIRS=$(find ~/.vespa -type d -name "*.default" 2>/dev/null)

if [ -z "$CERT_DIRS" ]; then
  echo "❌ No Vespa credentials found in ~/.vespa/"
  echo ""
  echo "Please ensure you have:"
  echo "  1. Deployed your Vespa application"
  echo "  2. Run 'vespa auth cert app' to generate certificates"
  echo ""
  echo "Expected location: ~/.vespa/your-tenant.your-app.default/"
  exit 1
fi

# Count how many certificate directories exist
CERT_COUNT=$(echo "$CERT_DIRS" | wc -l | tr -d ' ')

if [ "$CERT_COUNT" -eq 1 ]; then
  # Only one set of credentials found, use it automatically
  CERT_DIR="$CERT_DIRS"
  VESPA_CERT_PATH="$CERT_DIR/data-plane-public-cert.pem"
  VESPA_KEY_PATH="$CERT_DIR/data-plane-private-key.pem"
  echo "✅ Found certificate: $VESPA_CERT_PATH"
  echo "✅ Found private key: $VESPA_KEY_PATH"
else
  # Multiple credentials found, let user choose
  IFS=$'\n' read -d '' -r -a DIR_ARRAY <<< "$CERT_DIRS" || true

  echo "Found multiple Vespa applications:"
  echo ""

  # Display options
  for i in "${!DIR_ARRAY[@]}"; do
    APP_NAME=$(basename "${DIR_ARRAY[$i]}" | sed 's/.default$//')
    echo "  $((i+1)). $APP_NAME"
  done
  echo ""

  # Prompt for selection
  while true; do
    read -p "Select which application to use (1-$CERT_COUNT): " selection
    if [[ "$selection" =~ ^[0-9]+$ ]] && [ "$selection" -ge 1 ] && [ "$selection" -le "$CERT_COUNT" ]; then
      break
    fi
    echo "Invalid selection. Please enter a number between 1 and $CERT_COUNT"
  done

  # Use selected directory
  CERT_DIR="${DIR_ARRAY[$((selection-1))]}"
  VESPA_CERT_PATH="$CERT_DIR/data-plane-public-cert.pem"
  VESPA_KEY_PATH="$CERT_DIR/data-plane-private-key.pem"
  echo ""
  echo "✅ Using certificate: $VESPA_CERT_PATH"
  echo "✅ Using private key: $VESPA_KEY_PATH"
fi

# Verify files exist
if [ ! -f "$VESPA_CERT_PATH" ] || [ ! -f "$VESPA_KEY_PATH" ]; then
  echo "❌ Certificate files not found in selected directory"
  echo "Please run 'vespa auth cert app' to generate certificates"
  exit 1
fi

# Extract app name from certificate directory for secret naming
APP_NAME=$(basename "$CERT_DIR" | sed 's/.default$//')
TENANT_NAME=$(echo "$APP_NAME" | cut -d'.' -f1)
APP_SHORT_NAME=$(echo "$APP_NAME" | cut -d'.' -f2)

# Use app-specific secret names
SECRET_CERT_NAME="vespa/${APP_SHORT_NAME}/cert"
SECRET_KEY_NAME="vespa/${APP_SHORT_NAME}/key"

echo ""
echo "📝 Will use secret names:"
echo "   Certificate: $SECRET_CERT_NAME"
echo "   Private Key: $SECRET_KEY_NAME"
echo ""

# Check if secrets already exist
echo "🔍 Checking if secrets already exist..."
CERT_EXISTS=$(aws secretsmanager describe-secret --secret-id "$SECRET_CERT_NAME" 2>/dev/null || echo "")
KEY_EXISTS=$(aws secretsmanager describe-secret --secret-id "$SECRET_KEY_NAME" 2>/dev/null || echo "")

# Helper: create or update a secret
upsert_secret() {
  local SECRET_NAME="$1"
  local SECRET_FILE="$2"
  local DESCRIPTION="$3"
  local EXISTS="$4"

  if [ -n "$EXISTS" ]; then
    echo "⚠️  Secret '$SECRET_NAME' already exists"
    read -p "Do you want to update it? (y/n) " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
      aws secretsmanager update-secret \
        --secret-id "$SECRET_NAME" \
        --secret-string "file://$SECRET_FILE"
      echo "✅ Updated $SECRET_NAME"
    else
      echo "⏭️  Skipping update"
    fi
  else
    aws secretsmanager create-secret \
      --name "$SECRET_NAME" \
      --description "$DESCRIPTION" \
      --secret-string "file://$SECRET_FILE"
    echo "✅ Created $SECRET_NAME"
  fi
}

upsert_secret "$SECRET_CERT_NAME" "$VESPA_CERT_PATH" "Vespa Cloud mTLS certificate for $APP_NAME" "$CERT_EXISTS"
upsert_secret "$SECRET_KEY_NAME" "$VESPA_KEY_PATH" "Vespa Cloud mTLS private key for $APP_NAME" "$KEY_EXISTS"

echo ""
echo "✅ Vespa credentials stored in AWS Secrets Manager!"
echo ""
echo "📋 Secret names created:"
echo "   $SECRET_CERT_NAME"
echo "   $SECRET_KEY_NAME"
echo ""
