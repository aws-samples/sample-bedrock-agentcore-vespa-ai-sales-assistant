#!/usr/bin/env bash
set -euo pipefail

# ─── Configuration ───────────────────────────────────────────────────────────
STACK_NAME="vespa-sales-frontend"
COGNITO_STACK="${COGNITO_STACK_NAME:-vespa-sales-agent-auth}"

# Load region from .env
if [ ! -f .env ]; then
  echo "❌ .env file not found. Run ./setup-env.sh first."
  exit 1
fi
AWS_REGION=$(grep '^VITE_AWS_REGION=' .env | cut -d'=' -f2)
if [ -z "$AWS_REGION" ]; then
  echo "❌ VITE_AWS_REGION not set in .env"
  exit 1
fi

AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
COGNITO_CLIENT_ID=$(grep '^VITE_CLIENT_ID=' .env | cut -d'=' -f2)

# ─── Helpers ─────────────────────────────────────────────────────────────────
get_cf_output() {
  aws cloudformation describe-stacks \
    --region "$AWS_REGION" \
    --stack-name "$STACK_NAME" \
    --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue" \
    --output text 2>/dev/null
}

# ─── Deploy infrastructure ──────────────────────────────────────────────────
deploy_infra() {
  echo "🚀 Deploying frontend infrastructure (S3 + CloudFront)..."
  echo "   Region:  $AWS_REGION"
  echo "   Account: $AWS_ACCOUNT_ID"
  echo ""

  aws cloudformation deploy \
    --region "$AWS_REGION" \
    --template-file frontend-infra.yaml \
    --stack-name "$STACK_NAME" \
    --no-fail-on-empty-changeset

  echo ""
  echo "✅ Infrastructure deployed."
}

# ─── Build frontend ─────────────────────────────────────────────────────────
build_frontend() {
  echo "🔧 Building frontend..."

  # Install deps if needed
  if [ ! -d node_modules ]; then
    npm install
  fi

  npm run build
  echo ""
  echo "✅ Build complete."
}

# ─── Upload to S3 ───────────────────────────────────────────────────────────
upload_to_s3() {
  BUCKET_NAME=$(get_cf_output "S3BucketName")
  DISTRIBUTION_ID=$(get_cf_output "CloudFrontDistributionId")

  echo "📤 Uploading to S3..."
  echo "   Bucket: $BUCKET_NAME"
  echo ""

  aws s3 sync dist/ "s3://$BUCKET_NAME" \
    --region "$AWS_REGION" \
    --delete

  echo ""
  echo "🔄 Invalidating CloudFront cache..."
  aws cloudfront create-invalidation \
    --distribution-id "$DISTRIBUTION_ID" \
    --paths "/*" \
    --query 'Invalidation.Id' \
    --output text

  echo ""
  echo "✅ Upload complete."
}

# ─── Update Cognito callback URLs ───────────────────────────────────────────
update_cognito_callbacks() {
  if [ -z "$COGNITO_CLIENT_ID" ]; then
    echo "⚠️  Skipping Cognito callback update (CLIENT_ID not found in .env)."
    return
  fi

  # Get User Pool ID from Cognito stack
  USER_POOL_ID=$(aws cloudformation describe-stacks \
    --region "$AWS_REGION" \
    --stack-name "$COGNITO_STACK" \
    --query 'Stacks[0].Outputs[?OutputKey==`UserPoolId`].OutputValue' \
    --output text 2>/dev/null || echo "")

  if [ -z "$USER_POOL_ID" ] || [ "$USER_POOL_ID" = "None" ]; then
    echo "⚠️  Skipping Cognito callback update (Cognito stack not found)."
    return
  fi

  CLOUDFRONT_URL=$(get_cf_output "CloudFrontURL")

  echo "🔐 Updating Cognito callback URLs..."
  echo "   Adding: $CLOUDFRONT_URL"

  # Get current client config
  CURRENT_CONFIG=$(aws cognito-idp describe-user-pool-client \
    --region "$AWS_REGION" \
    --user-pool-id "$USER_POOL_ID" \
    --client-id "$COGNITO_CLIENT_ID" \
    --query 'UserPoolClient' \
    --output json)

  # Add CloudFront URLs if not already present
  NEW_CALLBACKS=$(echo "$CURRENT_CONFIG" | python3 -c "
import sys, json
config = json.load(sys.stdin)
urls = config.get('CallbackURLs', [])
cf = '${CLOUDFRONT_URL}/callback'
if cf not in urls: urls.append(cf)
print(json.dumps(urls))
")
  NEW_LOGOUTS=$(echo "$CURRENT_CONFIG" | python3 -c "
import sys, json
config = json.load(sys.stdin)
urls = config.get('LogoutURLs', [])
cf = '${CLOUDFRONT_URL}'
if cf not in urls: urls.append(cf)
print(json.dumps(urls))
")

  ALLOWED_FLOWS=$(echo "$CURRENT_CONFIG" | python3 -c "
import sys, json; print(' '.join(json.load(sys.stdin).get('AllowedOAuthFlows', [])))
")
  ALLOWED_SCOPES=$(echo "$CURRENT_CONFIG" | python3 -c "
import sys, json; print(' '.join(json.load(sys.stdin).get('AllowedOAuthScopes', [])))
")

  aws cognito-idp update-user-pool-client \
    --region "$AWS_REGION" \
    --user-pool-id "$USER_POOL_ID" \
    --client-id "$COGNITO_CLIENT_ID" \
    --callback-urls "$NEW_CALLBACKS" \
    --logout-urls "$NEW_LOGOUTS" \
    --allowed-o-auth-flows-user-pool-client \
    --allowed-o-auth-flows $ALLOWED_FLOWS \
    --allowed-o-auth-scopes $ALLOWED_SCOPES \
    --no-cli-pager > /dev/null

  echo "✅ Cognito callback URLs updated."
}

# ─── Show status ─────────────────────────────────────────────────────────────
show_status() {
  CLOUDFRONT_URL=$(get_cf_output "CloudFrontURL" 2>/dev/null || echo "")

  if [ -z "$CLOUDFRONT_URL" ]; then
    echo "❌ Stack '$STACK_NAME' not found. Run './deploy-frontend.sh deploy' first."
    exit 1
  fi

  DISTRIBUTION_ID=$(get_cf_output "CloudFrontDistributionId")
  BUCKET_NAME=$(get_cf_output "S3BucketName")

  echo ""
  echo "📊 Frontend Deployment Status"
  echo "   URL:             $CLOUDFRONT_URL"
  echo "   Distribution ID: $DISTRIBUTION_ID"
  echo "   S3 Bucket:       $BUCKET_NAME"
  echo "   Region:          $AWS_REGION"
  echo ""
}

# ─── Destroy ─────────────────────────────────────────────────────────────────
destroy() {
  echo "🗑️  Destroying frontend infrastructure..."

  BUCKET_NAME=$(get_cf_output "S3BucketName" 2>/dev/null || echo "")
  if [ -n "$BUCKET_NAME" ]; then
    echo "   Emptying bucket: $BUCKET_NAME"
    aws s3 rm "s3://$BUCKET_NAME" --recursive --region "$AWS_REGION" 2>/dev/null || true
  fi

  aws cloudformation delete-stack \
    --region "$AWS_REGION" \
    --stack-name "$STACK_NAME"

  echo "   Waiting for stack deletion..."
  aws cloudformation wait stack-delete-complete \
    --region "$AWS_REGION" \
    --stack-name "$STACK_NAME"

  echo ""
  echo "✅ Frontend infrastructure destroyed."
}

# ─── Main ────────────────────────────────────────────────────────────────────
ACTION="${1:-deploy}"

case "$ACTION" in
  deploy)
    deploy_infra
    build_frontend
    upload_to_s3
    show_status
    echo "🎉 Frontend is live at the URL above."
    ;;
  update)
    build_frontend
    upload_to_s3
    show_status
    ;;
  destroy)
    destroy
    ;;
  status)
    show_status
    ;;
  *)
    echo "Usage: ./deploy-frontend.sh [deploy|update|destroy|status]"
    echo ""
    echo "  deploy   - Build, create infra (S3+CloudFront), upload, update Cognito"
    echo "  update   - Rebuild and upload (no infra changes)"
    echo "  destroy  - Tear down all frontend infra"
    echo "  status   - Show CloudFront URL and stack info"
    ;;
esac
