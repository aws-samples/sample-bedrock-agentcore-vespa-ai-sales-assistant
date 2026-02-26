.PHONY: help dev stop build-and-push deploy outputs test-m2m logs

ECR_REPO_NAME := vespa-sales-agent
STACK_NAME ?= vespa-sales-agent

AWS_ACCOUNT_ID = $(shell aws sts get-caller-identity --query Account --output text)
AWS_REGION = $(shell grep '^AWS_REGION=' .env 2>/dev/null | cut -d'=' -f2)

# Auto-detect container runtime (docker, podman, nerdctl)
CONTAINER_CMD := $(shell command -v docker 2>/dev/null || command -v podman 2>/dev/null || command -v nerdctl 2>/dev/null)
COMPOSE_CMD := $(shell command -v docker-compose 2>/dev/null || echo "$(CONTAINER_CMD) compose")

help:
	@echo "Available commands:"
	@echo ""
	@echo "  make dev             Start the agent locally (port 8083)"
	@echo "  make stop            Stop the container"
	@echo "  make build-and-push  Build and push image to ECR"
	@echo "  make deploy          Deploy to AgentCore Runtime"
	@echo "  make outputs         Show CloudFormation stack outputs"
	@echo "  make test-m2m        Test M2M authentication with deployed agent"
	@echo "  make logs            Show logs from the last 15 minutes"
	@echo ""
	@echo "Container runtime: $(or $(CONTAINER_CMD),not found — install docker, colima, or podman)"
	@echo ""

dev:
	@if [ ! -f .env ]; then \
		echo "❌ .env file not found. Run ./setup-env.sh to create it."; \
		exit 1; \
	fi
	@if [ -z "$(CONTAINER_CMD)" ]; then \
		echo "❌ No container runtime found (docker, podman, or nerdctl)."; \
		echo ""; \
		echo "Install one of:"; \
		echo "  macOS:  brew install colima docker docker-compose && colima start"; \
		echo "  Linux:  sudo apt-get install docker.io docker-compose-plugin"; \
		echo "  Alt:    https://podman.io/"; \
		exit 1; \
	fi
	@echo "🚀 Starting Vespa sales agent (using $(CONTAINER_CMD))..."
	$(COMPOSE_CMD) up --build

stop:
	@echo "🛑 Stopping Vespa sales agent..."
	$(COMPOSE_CMD) down

build-and-push:
	@TAG=$$(date +%Y%m%d-%H%M%S) && \
		IMAGE=$(AWS_ACCOUNT_ID).dkr.ecr.$(AWS_REGION).amazonaws.com/$(ECR_REPO_NAME):$$TAG && \
		echo "🔧 Building and pushing to ECR..." && \
		aws ecr describe-repositories --region $(AWS_REGION) --repository-names $(ECR_REPO_NAME) > /dev/null 2>&1 || \
			aws ecr create-repository --region $(AWS_REGION) --repository-name $(ECR_REPO_NAME) > /dev/null && \
		aws ecr get-login-password --region $(AWS_REGION) | $(CONTAINER_CMD) login --username AWS --password-stdin \
			$(AWS_ACCOUNT_ID).dkr.ecr.$(AWS_REGION).amazonaws.com && \
		$(CONTAINER_CMD) build --platform linux/arm64 -t $$IMAGE . && \
		$(CONTAINER_CMD) push $$IMAGE && \
		echo "$$IMAGE" > .orchestrator-image && \
		echo "✅ Image pushed: $$IMAGE"

deploy:
	@if [ ! -f .orchestrator-image ]; then \
		echo "❌ No image found. Run 'make build-and-push' first."; \
		exit 1; \
	fi
	@set -a && . ./.env && set +a && \
		IMAGE=$$(cat .orchestrator-image) && \
		echo "🚀 Deploying to AgentCore Runtime..." && \
		aws cloudformation deploy \
			--region $(AWS_REGION) \
			--template-file template.yaml \
			--stack-name $(STACK_NAME) \
			--capabilities CAPABILITY_IAM \
			--parameter-overrides \
				ContainerImageUri=$$IMAGE \
				UserPoolId=$$USER_POOL_ID \
				WebClientId=$$WEB_CLIENT_ID \
				M2MClientId=$$M2M_CLIENT_ID \
				VespaUrl=$$VESPA_URL \
				VespaCertSecretArn=$$VESPA_CERT_SECRET_ARN \
				VespaKeySecretArn=$$VESPA_KEY_SECRET_ARN \
				AgentModelId=$$AGENT_MODEL_ID \
			--no-fail-on-empty-changeset && \
		echo "✅ Deployed successfully!" && \
		echo "" && \
		RUNTIME_ARN=$$(aws cloudformation describe-stacks --region $(AWS_REGION) --stack-name $(STACK_NAME) \
			--query 'Stacks[0].Outputs[?OutputKey==`RuntimeArn`].OutputValue' --output text) && \
		ENCODED_ARN=$$(echo "$$RUNTIME_ARN" | sed 's/:/%3A/g' | sed 's/\//%2F/g') && \
		ENDPOINT="https://bedrock-agentcore.$(AWS_REGION).amazonaws.com/runtimes/$$ENCODED_ARN/invocations?qualifier=DEFAULT" && \
		echo "   Endpoint: $$ENDPOINT" && \
		sed -i.bak '/^AGENT_ENDPOINT=/d' .env && rm -f .env.bak && \
		echo "AGENT_ENDPOINT=$$ENDPOINT" >> .env && \
		echo "✅ AGENT_ENDPOINT written to backend/.env" && \
		if [ -f ../frontend/.env ]; then \
			sed -i.bak '/^VITE_DEPLOYED_BACKEND_URL=/d' ../frontend/.env && rm -f ../frontend/.env.bak && \
			echo "VITE_DEPLOYED_BACKEND_URL=$$ENDPOINT" >> ../frontend/.env && \
			echo "✅ VITE_DEPLOYED_BACKEND_URL written to frontend/.env"; \
		fi

outputs:
	@echo "Stack outputs:"
	@aws cloudformation describe-stacks --region $(AWS_REGION) --stack-name $(STACK_NAME) \
		--query 'Stacks[0].Outputs[*].[OutputKey,OutputValue]' --output table
	@echo ""
	@RUNTIME_ARN=$$(aws cloudformation describe-stacks --region $(AWS_REGION) --stack-name $(STACK_NAME) \
		--query 'Stacks[0].Outputs[?OutputKey==`RuntimeArn`].OutputValue' --output text) && \
		ENCODED_ARN=$$(echo "$$RUNTIME_ARN" | sed 's/:/%3A/g' | sed 's/\//%2F/g') && \
		echo "Endpoint: https://bedrock-agentcore.$(AWS_REGION).amazonaws.com/runtimes/$$ENCODED_ARN/invocations?qualifier=DEFAULT"

test-m2m:
	@set -a && . ./.env && set +a && \
		if [ -z "$$M2M_CLIENT_SECRET" ] || [ -z "$$AGENT_ENDPOINT" ]; then \
			echo "❌ M2M_CLIENT_SECRET and AGENT_ENDPOINT must be set in .env"; \
			exit 1; \
		fi && \
		TOKEN_URL="https://$$COGNITO_DOMAIN.auth.$(AWS_REGION).amazoncognito.com/oauth2/token" && \
		BASIC_AUTH=$$(printf '%s' "$$M2M_CLIENT_ID:$$M2M_CLIENT_SECRET" | base64 | tr -d '\n') && \
		TOKEN=$$(curl -s -X POST "$$TOKEN_URL" \
			-H "Authorization: Basic $$BASIC_AUTH" \
			-H "Content-Type: application/x-www-form-urlencoded" \
			-d "grant_type=client_credentials&scope=agent-platform-id/service" | jq -r '.access_token') && \
		echo "📤 Sending request to agent..." && \
		curl -s -X POST "$$AGENT_ENDPOINT" \
			-H "Content-Type: application/json" \
			-H "Authorization: Bearer $$TOKEN" \
			-H "X-Amzn-Bedrock-AgentCore-Runtime-Session-Id: test-m2m-$$$$" \
			-d '{"prompt": "Show me screwdrivers under $$30"}' && \
		echo "" && echo "✅ M2M test complete"

logs:
	@LOG_GROUP=$$(aws logs describe-log-groups \
		--region $(AWS_REGION) \
		--log-group-name-prefix "/aws/bedrock-agentcore/runtimes/vespa_sales" \
		--query 'logGroups[0].logGroupName' \
		--output text) && \
	START_TIME=$$(date +%s | awk '{print ($$1 - 900) * 1000}') && \
	aws logs filter-log-events \
		--region $(AWS_REGION) \
		--log-group-name "$$LOG_GROUP" \
		--start-time "$$START_TIME" \
		--query 'events[*].[timestamp,message]' \
		--output text | sort -n
