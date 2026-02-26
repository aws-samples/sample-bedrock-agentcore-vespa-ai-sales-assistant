.PHONY: deploy outputs delete

STACK_NAME ?= vespa-sales-agent-auth
AWS_REGION ?= us-east-1
FRONTEND_URL ?=

deploy:
	@echo "🔐 Deploying Cognito infrastructure..."
	@aws cloudformation deploy \
		--region $(AWS_REGION) \
		--template-file cognito.yaml \
		--stack-name $(STACK_NAME) \
		--parameter-overrides \
			FrontendUrl=$(FRONTEND_URL) \
		--no-fail-on-empty-changeset && \
	echo "" && \
	echo "✅ Cognito deployed!" && \
	echo "" && \
	$(MAKE) outputs

outputs:
	@aws cloudformation describe-stacks \
		--region $(AWS_REGION) \
		--stack-name $(STACK_NAME) \
		--query 'Stacks[0].Outputs[*].[OutputKey,OutputValue]' \
		--output table

delete:
	@echo "🗑️  Deleting Cognito stack..."
	@aws cloudformation delete-stack --region $(AWS_REGION) --stack-name $(STACK_NAME)
	@aws cloudformation wait stack-delete-complete --region $(AWS_REGION) --stack-name $(STACK_NAME)
	@echo "✅ Deleted."
