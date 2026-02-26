.PHONY: help preflight quick-start deploy-all deploy-frontend \
       cognito cognito-user backend-env frontend-env \
       secrets deploy-env build-and-push deploy-backend \
       dev logs clean

AWS_REGION ?= us-east-1

# Auto-detect container runtime
CONTAINER_CMD := $(shell command -v docker 2>/dev/null || command -v podman 2>/dev/null || command -v nerdctl 2>/dev/null)

help:
	@echo ""
	@echo "Vespa Sales Agent — Deployment Targets"
	@echo "======================================="
	@echo ""
	@echo "  Local development:"
	@echo "    make preflight       Check all prerequisites"
	@echo "    make quick-start     Preflight + Cognito + env setup + local dev guide"
	@echo ""
	@echo "  AWS deployment:"
	@echo "    make deploy-all      Deploy everything to AWS (one command)"
	@echo "    make clean           Delete all AWS resources"
	@echo ""
	@echo "  Individual steps (for debugging):"
	@echo "    make cognito         Deploy Cognito auth stack"
	@echo "    make cognito-user    Create a Cognito user (interactive)"
	@echo "    make secrets         Store Vespa certs in Secrets Manager"
	@echo "    make deploy-backend  Build, push, and deploy backend to AgentCore"
	@echo "    make deploy-frontend Build and deploy frontend to S3 + CloudFront"
	@echo ""
	@echo "  Runtime:"
	@echo "    make dev             Start backend locally (port 8083)"
	@echo "    make logs            Show AgentCore Runtime logs"
	@echo ""

# ──────────────────────────────────────────────
# Preflight: verify all prerequisites
# ──────────────────────────────────────────────
preflight:
	@echo "🔍 Checking prerequisites..."
	@echo ""
	@PASS=true; \
	\
	printf "   AWS CLI.............. "; \
	if command -v aws >/dev/null 2>&1; then \
		echo "✅ $$(aws --version 2>&1 | head -1)"; \
	else \
		echo "❌ not found (brew install awscli)"; PASS=false; \
	fi; \
	\
	printf "   AWS credentials...... "; \
	if aws sts get-caller-identity >/dev/null 2>&1; then \
		ACCT=$$(aws sts get-caller-identity --query Account --output text); \
		echo "✅ account $$ACCT"; \
	else \
		echo "❌ not configured (run: aws configure)"; PASS=false; \
	fi; \
	\
	printf "   Container runtime.... "; \
	if [ -n "$(CONTAINER_CMD)" ]; then \
		if $(CONTAINER_CMD) info >/dev/null 2>&1; then \
			echo "✅ $(CONTAINER_CMD) (running)"; \
		else \
			echo "⚠️  $(CONTAINER_CMD) found but not running (start it: colima start / systemctl start docker)"; PASS=false; \
		fi; \
	else \
		echo "❌ not found (install docker, colima, or podman)"; PASS=false; \
	fi; \
	\
	printf "   Vespa CLI............ "; \
	if command -v vespa >/dev/null 2>&1; then \
		echo "✅ $$(vespa version 2>&1 | head -1)"; \
	else \
		echo "❌ not found (brew install vespa-cli)"; PASS=false; \
	fi; \
	\
	printf "   Vespa endpoint....... "; \
	VESPA_EP=$$(vespa status --format plain 2>/dev/null | grep -oE 'https://[^ ]+' || true); \
	if [ -n "$$VESPA_EP" ]; then \
		echo "✅ $$VESPA_EP"; \
	else \
		echo "⚠️  not reachable (deploy Vespa first — see Part 1)"; \
	fi; \
	\
	printf "   Vespa certs.......... "; \
	CERT_COUNT=$$(find ~/.vespa -type d -name "*.default" 2>/dev/null | wc -l | tr -d ' '); \
	if [ "$$CERT_COUNT" -gt 0 ]; then \
		echo "✅ $$CERT_COUNT app(s) in ~/.vespa/"; \
	else \
		echo "❌ no certs found (run: vespa auth cert)"; PASS=false; \
	fi; \
	\
	printf "   Node.js.............. "; \
	if command -v node >/dev/null 2>&1; then \
		echo "✅ $$(node --version)"; \
	else \
		echo "❌ not found (brew install node)"; PASS=false; \
	fi; \
	\
	printf "   Python............... "; \
	if command -v python3 >/dev/null 2>&1; then \
		echo "✅ $$(python3 --version)"; \
	else \
		echo "❌ not found (brew install python@3.12)"; PASS=false; \
	fi; \
	\
	echo ""; \
	if [ "$$PASS" = "true" ]; then \
		echo "✅ All prerequisites met. Ready to deploy!"; \
	else \
		echo "❌ Some prerequisites are missing. Fix the issues above and re-run."; \
		exit 1; \
	fi

# ──────────────────────────────────────────────
# Quick Start: local development
# ──────────────────────────────────────────────
quick-start:
	@echo ""
	@echo "🚀 Quick Start — Local Development Setup"
	@echo "========================================="
	@echo ""
	@echo "Step 1/4: Checking prerequisites..."
	@echo ""
	@$(MAKE) preflight
	@echo ""
	@echo "──────────────────────────────────────────────"
	@echo "Step 2/4: Checking AWS credentials for Docker..."
	@echo ""
	@if [ -z "$$AWS_ACCESS_KEY_ID" ] || [ -z "$$AWS_SECRET_ACCESS_KEY" ]; then \
		echo "❌ AWS credentials are not exported as environment variables."; \
		echo ""; \
		echo "   The backend container needs AWS credentials passed via env vars."; \
		echo "   Run this first, then re-run 'make quick-start':"; \
		echo ""; \
		echo "     eval \$$(aws configure export-credentials --format env)"; \
		echo ""; \
		exit 1; \
	else \
		echo "   ✅ AWS_ACCESS_KEY_ID is set"; \
		echo "   ✅ AWS_SECRET_ACCESS_KEY is set"; \
		if [ -n "$$AWS_SESSION_TOKEN" ]; then \
			echo "   ✅ AWS_SESSION_TOKEN is set"; \
		fi; \
	fi
	@echo ""
	@echo "──────────────────────────────────────────────"
	@echo "Step 3/4: Deploying Cognito + configuring environments..."
	@echo ""
	@$(MAKE) cognito
	@$(MAKE) backend-env
	@$(MAKE) frontend-env
	@echo ""
	@echo "──────────────────────────────────────────────"
	@echo "Step 4/4: Creating Cognito user..."
	@echo ""
	@$(MAKE) cognito-user
	@echo ""
	@echo ""
	@echo "╔══════════════════════════════════════════════════════════════╗"
	@echo "║                  ✅ Setup Complete!                        ║"
	@echo "╠══════════════════════════════════════════════════════════════╣"
	@echo "║                                                            ║"
	@echo "║  You need TWO terminal windows to run the app:             ║"
	@echo "║                                                            ║"
	@echo "║  TERMINAL 1 — Backend (stays running):                     ║"
	@echo "║    make dev                                                ║"
	@echo "║                                                            ║"
	@echo "║    ⏳ Wait until you see 'Uvicorn running on 0.0.0.0:8083' ║"
	@echo "║                                                            ║"
	@echo "║  TERMINAL 2 — Frontend (open a NEW terminal):              ║"
	@echo "║    cd frontend && npm install && npm run dev               ║"
	@echo "║                                                            ║"
	@echo "║  Then open http://localhost:3000 and sign in with the      ║"
	@echo "║  credentials you just created.                             ║"
	@echo "║                                                            ║"
	@echo "╚══════════════════════════════════════════════════════════════╝"
	@echo ""

# ──────────────────────────────────────────────
# Full AWS Deployment (one command)
# ──────────────────────────────────────────────
deploy-all: preflight
	@echo ""
	@echo "🚀 Full AWS Deployment"
	@echo "======================"
	@echo ""
	@echo "Step 1/6: Deploying Cognito authentication..."
	@echo ""
	@$(MAKE) cognito
	@echo ""
	@echo "──────────────────────────────────────────────"
	@echo "Step 2/6: Configuring environments..."
	@echo ""
	@$(MAKE) backend-env
	@$(MAKE) frontend-env
	@echo ""
	@echo "──────────────────────────────────────────────"
	@echo "Step 3/6: Storing Vespa secrets..."
	@echo ""
	@$(MAKE) secrets
	@echo ""
	@echo "──────────────────────────────────────────────"
	@echo "Step 4/6: Preparing backend deployment..."
	@echo ""
	@$(MAKE) deploy-env
	@echo ""
	@echo "──────────────────────────────────────────────"
	@echo "Step 5/6: Building and deploying backend..."
	@echo ""
	@$(MAKE) build-and-push
	@$(MAKE) deploy-backend
	@echo ""
	@echo "──────────────────────────────────────────────"
	@echo "Step 6/6: Building and deploying frontend..."
	@echo ""
	@$(MAKE) deploy-frontend
	@echo ""
	@echo "──────────────────────────────────────────────"
	@echo "Updating Cognito with CloudFront URL..."
	@echo ""
	@CLOUDFRONT_URL=$$(aws cloudformation describe-stacks \
		--region $(AWS_REGION) \
		--stack-name vespa-sales-frontend \
		--query 'Stacks[0].Outputs[?OutputKey==`CloudFrontURL`].OutputValue' \
		--output text 2>/dev/null || echo "") && \
	$(MAKE) -C infrastructure deploy AWS_REGION=$(AWS_REGION) FRONTEND_URL=$$CLOUDFRONT_URL
	@echo ""
	@echo "──────────────────────────────────────────────"
	@echo "Creating Cognito user..."
	@echo ""
	@$(MAKE) cognito-user
	@echo ""
	@CLOUDFRONT_URL=$$(aws cloudformation describe-stacks \
		--region $(AWS_REGION) \
		--stack-name vespa-sales-frontend \
		--query 'Stacks[0].Outputs[?OutputKey==`CloudFrontURL`].OutputValue' \
		--output text 2>/dev/null || echo ""); \
	echo ""; \
	echo "╔══════════════════════════════════════════════════════════════╗"; \
	echo "║              🎉 Deployment Complete!                       ║"; \
	echo "╠══════════════════════════════════════════════════════════════╣"; \
	echo "║                                                            ║"; \
	echo "║  Your app is live at:                                      ║"; \
	echo "║  $$CLOUDFRONT_URL"; \
	echo "║                                                            ║"; \
	echo "║  Sign in with the credentials you just created.            ║"; \
	echo "║                                                            ║"; \
	echo "║  Note: CloudFront may take 2-3 minutes to propagate.       ║"; \
	echo "║                                                            ║"; \
	echo "║  Cleanup: make clean                                       ║"; \
	echo "║                                                            ║"; \
	echo "╚══════════════════════════════════════════════════════════════╝"; \
	echo ""

# ──────────────────────────────────────────────
# Individual steps
# ──────────────────────────────────────────────
cognito:
	@echo "📦 Deploying Cognito..."
	@$(MAKE) -C infrastructure deploy AWS_REGION=$(AWS_REGION)

cognito-user:
	@cd infrastructure && ./create-user.sh

backend-env:
	@echo "📦 Configuring backend environment..."
	@cd backend && ./setup-env.sh

frontend-env:
	@echo "📦 Configuring frontend environment..."
	@cd frontend && ./setup-env.sh

secrets:
	@echo "📦 Storing Vespa secrets..."
	@./setup-secrets.sh

deploy-env:
	@echo "📦 Preparing deployment environment..."
	@cd backend && ./setup-deploy.sh

build-and-push:
	@echo "📦 Building and pushing Docker image..."
	@$(MAKE) -C backend build-and-push

deploy-backend:
	@echo "📦 Deploying backend to AgentCore Runtime..."
	@$(MAKE) -C backend deploy

deploy-frontend:
	@echo "📦 Deploying frontend to S3 + CloudFront..."
	@cd frontend && ./deploy-frontend.sh deploy

# ──────────────────────────────────────────────
# Runtime helpers
# ──────────────────────────────────────────────
dev:
	@$(MAKE) -C backend dev

logs:
	@$(MAKE) -C backend logs

# ──────────────────────────────────────────────
# Cleanup
# ──────────────────────────────────────────────
clean:
	@echo "🗑️  Cleaning up all AWS resources..."
	@echo ""
	@echo "Deleting frontend stack (S3 + CloudFront)..."
	-@cd frontend && ./deploy-frontend.sh destroy 2>/dev/null || true
	@echo "Deleting AgentCore Runtime stack..."
	-@aws cloudformation delete-stack --stack-name vespa-sales-agent --region $(AWS_REGION)
	-@aws cloudformation wait stack-delete-complete --stack-name vespa-sales-agent --region $(AWS_REGION)
	@echo "Deleting Secrets Manager secrets..."
	-@aws secretsmanager delete-secret --secret-id vespa/ecommercebot/cert --force-delete-without-recovery --region $(AWS_REGION) 2>/dev/null || true
	-@aws secretsmanager delete-secret --secret-id vespa/ecommercebot/key --force-delete-without-recovery --region $(AWS_REGION) 2>/dev/null || true
	@echo "Deleting ECR repository..."
	-@aws ecr delete-repository --repository-name vespa-sales-agent --force --region $(AWS_REGION) 2>/dev/null || true
	@echo "Deleting Cognito stack..."
	@$(MAKE) -C infrastructure delete AWS_REGION=$(AWS_REGION)
	@echo ""
	@echo "✅ All AWS resources deleted."
