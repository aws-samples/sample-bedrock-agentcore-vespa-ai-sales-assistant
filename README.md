# 🛍️ Vespa AI Sales Assistant — Built on Amazon Bedrock AgentCore

An AI-powered sales assistant that combines **Vespa AI's hybrid search** (semantic + keyword) with **Amazon Bedrock AgentCore** to help customers discover products through natural conversation.

Built with **Strands Agents SDK**, **Amazon Bedrock** (Claude), **FastAPI**, **Vespa Cloud**, and **DuckDuckGo web search**.

> **Important:** This is a sample application intended for educational purposes only. It is not intended for production use. Security hardening (Amazon Bedrock Guardrails, AWS WAF, Amazon Cognito MFA, AWS KMS customer-managed keys, AWS CloudTrail audit logging) should be implemented before any production deployment. See the [Security](#security-considerations) section for details.

## Overview

This sample deploys a full-stack conversational shopping assistant that lets users search a product catalog using natural language. A Strands agent running on Amazon Bedrock AgentCore orchestrates two tools: a Vespa hybrid retriever that combines BM25 keyword matching with semantic vector search, and a DuckDuckGo web search for general queries. The agent interprets user intent, expands search terms with synonyms, executes the appropriate tools, and streams results back to a React chat UI in real-time via NDJSON events.

You deploy the entire stack — Amazon Cognito authentication, the containerized agent on Amazon Bedrock AgentCore Runtime, and a React frontend on Amazon S3 + Amazon CloudFront — with a single `make deploy-all` command using AWS CloudFormation.

## Features

- 🔍 **Hybrid product search** using Vespa (BM25 + semantic embeddings)
- 🌐 **Web search** for general information via DuckDuckGo
- 🤖 **Real-time streaming** with NDJSON events and tool visualization
- 🔐 **OAuth 2.0 authentication** via Amazon Cognito
- 📦 **Full-stack AWS deployment** with AWS CloudFormation, Amazon Bedrock AgentCore Runtime, Amazon S3, and Amazon CloudFront

## About Vespa.ai

[Vespa.ai](https://vespa.ai/) is a unified real-time retrieval and ranking platform designed for low-latency computation over large datasets. It powers search, recommendation, and AI applications at scale, serving billions of queries per day across some of the world's largest platforms. Vespa combines traditional keyword search (BM25) with modern vector/semantic search in a single query, enabling true hybrid retrieval without managing separate systems. Its native integration with LLMs, embedding models, real-time indexing, and real-time ranking leveraging ML-powered ranking makes it ideal for building AI-driven applications. Vespa Cloud on AWS offers a fully managed deployment option with built-in high availability, auto-scaling, and mTLS security, letting developers focus on application logic rather than infrastructure. In this demo, Vespa serves as the product search backend — executing hybrid queries that blend lexical matching with semantic understanding to deliver highly relevant product results to the conversational agent.

## Architecture

![Vespa Bedrock Integration Architecture](vespa-sales-agent.png)

All AWS services (Amazon CloudFront, Amazon S3, Amazon Cognito, Amazon Bedrock AgentCore, Amazon Bedrock) are deployed via AWS CloudFormation. The agent streams NDJSON events (`text`, `tool_start`, `tool`, `result`) in real-time to the React chat UI.

## Example Queries

| Query Type | Tool Used | Example |
|---|---|---|
| Product shopping | `vespa_retriever` | "Show me screwdrivers under $30" |
| General info | `web_search` | "What's the weather in Seattle?" |
| Combined | Both | "Find me a laptop and tell me about the latest reviews" |

## Prerequisites

- **AWS account** with Amazon Bedrock access in us-east-1
- **AWS CLI** — `brew install awscli` (macOS) · [install guide](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) (Linux/WSL)
- **Container runtime** — [Colima](https://github.com/abiosoft/colima) (`brew install colima docker docker-compose && colima start`) or Docker Engine or [Podman](https://podman.io/)
- **Node.js 18+** — `brew install node` (macOS) · [downloads](https://nodejs.org/en/download/package-manager/) (Linux/WSL)
- **Python 3.10+** — `brew install python@3.12` (macOS) · `sudo apt-get install python3.12` (Linux/WSL)
- **Vespa CLI** — `brew install vespa-cli` (macOS) · `curl -fsSL https://repo.vespa.ai/vespa-cli/install.sh | bash` (Linux/WSL)
- **Bash shell** — Included on Linux/macOS. On Windows, use [WSL2](https://docs.microsoft.com/en-us/windows/wsl/install)

## Deployment

### Part 1: Deploy Vespa Application (~30 minutes)

1. **Create a Vespa Cloud tenant** at [console.vespa-cloud.com](https://console.vespa-cloud.com/)

2. **Configure Vespa CLI**
   ```bash
   export VESPA_TENANT="your-tenant"
   export VESPA_APP_NAME="ecommercebot"

   vespa config set target cloud
   vespa config set application $VESPA_TENANT.$VESPA_APP_NAME
   vespa auth login
   ```

3. **Clone, deploy, and feed data**
   ```bash
   # From the vespa-sales-agent root directory
   vespa clone examples/agentic-streamlit-chatbot/advanced_app $VESPA_APP_NAME
   cd $VESPA_APP_NAME

   cd data && unzstd *.zst && cd ..

   cd app && vespa auth cert && cd ..
   vespa deploy --wait 600 ./app
   vespa feed data/*.json
   ```

4. **Verify**
   ```bash
   vespa query "select id, title, price from product where default contains 'laptop'"
   ```

### Part 2: Deploy to AWS (~15 minutes)

Make sure your AWS CLI is configured and authenticated:

```bash
aws configure        # Set region to us-east-1
aws sts get-caller-identity   # Verify credentials work
```

Then one command deploys everything — Amazon Cognito authentication, backend (Amazon Bedrock AgentCore Runtime), and frontend (Amazon S3 + Amazon CloudFront):

```bash
make deploy-all
```

This runs through 6 steps automatically:
1. Preflight checks (AWS CLI, credentials, Vespa, Node.js, Python, container runtime)
2. Deploys Amazon Cognito User Pool + OAuth clients
3. Configures backend and frontend environments
4. Stores Vespa mTLS certificates in AWS Secrets Manager
5. Builds Docker image → pushes to Amazon ECR → deploys Amazon Bedrock AgentCore Runtime
6. Builds React app → deploys to Amazon S3 + Amazon CloudFront → updates Amazon Cognito callback URLs

At the end, you'll be prompted to create a login user (email + password), and the script prints your Amazon CloudFront URL.

> **Note**: Amazon CloudFront may take 2–3 minutes to propagate after deployment.

### Local Development (optional)

To run locally instead of deploying to AWS:

```bash
# 1. Export AWS credentials (the backend container needs these)
eval $(aws configure export-credentials --format env)

# 2. Run quick-start
make quick-start

# 3. Start backend (Terminal 1)
make dev

# 4. Start frontend (Terminal 2)
cd frontend && npm install && npm run dev
```

Open http://localhost:3000 and sign in.

<details>
<summary>Step-by-step deployment (for debugging)</summary>

Each step of `make deploy-all` can be run individually:

```bash
# Cognito
make cognito
make cognito-user

# Backend + frontend environments
make backend-env
make frontend-env

# Vespa secrets
make secrets

# Backend deployment
make deploy-env
make build-and-push
make deploy-backend

# Frontend deployment
make deploy-frontend
```

Run `make help` to see all available targets.

</details>

## Cleanup

```bash
make clean
```

This deletes all AWS resources: frontend (Amazon S3 + Amazon CloudFront), backend (Amazon Bedrock AgentCore Runtime + Amazon ECR), AWS Secrets Manager secrets, and Amazon Cognito.

To also remove the Vespa application, go to [console.vespa-cloud.com](https://console.vespa-cloud.com/) or run `vespa destroy`.

## Services Used

| Service | Purpose |
|---|---|
| Vespa Cloud | Hybrid search (BM25 + semantic) |
| Amazon Cognito | OAuth 2.0 authentication |
| Amazon Bedrock AgentCore Runtime | Managed container hosting for the agent |
| AWS Secrets Manager | Vespa mTLS certificate + key |
| Amazon ECR | Docker image storage |
| Amazon S3 + Amazon CloudFront | Frontend hosting |
| Amazon Bedrock | Claude model (on-demand per-token pricing) |

## Project Structure

```
vespa-sales-agent/
├── Makefile                      # Orchestrator (deploy-all, quick-start, clean)
├── setup-secrets.sh              # Store Vespa certs in AWS Secrets Manager
├── infrastructure/
│   ├── cognito.yaml              # Amazon Cognito User Pool (AWS CloudFormation)
│   ├── create-user.sh            # Interactive user creation
│   └── Makefile
├── backend/
│   ├── app.py                    # FastAPI + Strands Agent
│   ├── template.yaml             # Amazon Bedrock AgentCore Runtime (AWS CloudFormation)
│   ├── Dockerfile
│   ├── docker-compose.yml        # Local dev (port 8083)
│   ├── setup-env.sh              # Auto-generates .env
│   ├── setup-deploy.sh           # Populates deployment vars
│   ├── Makefile
│   ├── streaming/
│   │   └── event_parser.py       # NDJSON streaming events
│   ├── tools/
│   │   ├── vespa_tools.py        # vespa_retriever @tool
│   │   ├── search_tools.py       # web_search @tool
│   │   └── aws/
│   │       └── vespa_client.py   # Vespa Cloud client (mTLS)
│   └── utils/
│       └── auth.py               # JWT decoding
└── frontend/
    ├── frontend-infra.yaml       # Amazon S3 + Amazon CloudFront (AWS CloudFormation)
    ├── deploy-frontend.sh        # Build, deploy, update Amazon Cognito callbacks
    ├── setup-env.sh              # Auto-generates .env
    ├── src/
    │   ├── App.jsx               # Main chat interface
    │   ├── components/
    │   │   ├── ChatMessage.jsx
    │   │   ├── ChatInput.jsx
    │   │   ├── ToolTag.jsx
    │   │   └── InterruptApproval.jsx
    │   └── hooks/
    │       ├── useAuth.js        # Amazon Cognito OAuth 2.0
    │       └── useStreaming.js   # NDJSON stream parser
    └── index.html
```


## How It Works

1. **User asks a question** — e.g. "Show me screwdrivers under $30"
2. **Strands Agent processes the request** — analyzes intent using Claude on Amazon Bedrock, expands search keywords with synonyms
3. **Tools execute** — `vespa_retriever` runs a hybrid query against Vespa Cloud (BM25 + semantic), `web_search` queries DuckDuckGo
4. **Streaming response** — NDJSON events (`text`, `tool_start`, `tool`, `result`) stream to the React UI in real-time

## Vespa Product Categories

The catalog includes products across 9 categories: Tools & Home Improvement, Industrial & Scientific, Musical Instruments, Office Products, Patio Lawn & Garden, Pet Supplies, Sports & Outdoors, Toys & Games, and Kindle Store.

## Troubleshooting

<details>
<summary>Vespa certificate errors</summary>

If you see `certificate unknown` in Docker logs, the agent may be using the wrong cert (happens with multiple Vespa apps in `~/.vespa/`):

```bash
cd ecommercebot/app
vespa auth cert -f
vespa deploy --add-cert
cd ../../backend
make stop && make dev
```

</details>

<details>
<summary>AWS credentials expired (local dev)</summary>

Stop the container, re-export credentials, and restart:

```bash
make stop
eval $(aws configure export-credentials --format env)
make dev
```

</details>

<details>
<summary>AgentCore deployment fails</summary>

```bash
# Check CloudFormation events
aws cloudformation describe-stack-events --stack-name vespa-sales-agent \
  --query 'StackEvents[?ResourceStatus==`CREATE_FAILED`]'

# Verify credentials
aws sts get-caller-identity
```

</details>

<details>
<summary>Container runtime not running</summary>

```bash
# macOS (Colima)
colima start && docker ps

# Linux
sudo systemctl start docker && docker ps
```

</details>

<details>
<summary>Colima Docker build fails after restart</summary>

If `make build-and-push` or `make dev` fails after restarting Colima (e.g. stale containers, network errors), delete and recreate the Colima VM:

```bash
colima stop
colima delete
colima start
docker ps   # verify it's clean
```

Then retry the build.

</details>

## Technologies

- **[Vespa AI](https://docs.vespa.ai/)** — Hybrid search (BM25 + semantic vectors) with custom ranking
- **[Amazon Bedrock AgentCore](https://docs.aws.amazon.com/bedrock/latest/userguide/agentcore.html)** — Managed container hosting for agents
- **[Strands Agents SDK](https://strandsagents.com/)** — Agent orchestration with tool calling and streaming
- **[FastAPI](https://fastapi.tiangolo.com/)** — Async Python web framework
- **[React](https://react.dev/) + [Vite](https://vite.dev/) + [Tailwind CSS](https://tailwindcss.com/)** — Chat UI with real-time streaming
- **[AWS CloudFormation](https://aws.amazon.com/cloudformation/)** — Infrastructure as code
- **[Amazon Cognito](https://aws.amazon.com/cognito/)** — OAuth 2.0 authentication
- **[Amazon CloudFront](https://aws.amazon.com/cloudfront/) + [Amazon S3](https://aws.amazon.com/s3/)** — Frontend hosting

## Security Considerations

This sample application implements baseline security controls suitable for demonstration purposes:

- **Authentication**: Amazon Cognito OAuth 2.0 with JWT validation at the Amazon Bedrock AgentCore level
- **Encryption in transit**: TLS 1.2+ enforced on Amazon CloudFront (MinimumProtocolVersion: TLSv1.2_2021), Amazon Bedrock AgentCore HTTPS endpoints, and Vespa Cloud mTLS
- **Encryption at rest**: Amazon S3 server-side encryption (AES256), AWS Secrets Manager (AWS KMS-managed)
- **Access control**: AWS IAM least privilege policies, Amazon S3 Block Public Access, Origin Access Control
- **Input validation**: Prompt length limits, search query validation, restricted file permissions for certificates

**For production deployments, additionally implement:**
- Amazon Bedrock Guardrails for content filtering, PII detection, and prompt injection protection
- AWS WAF on Amazon CloudFront for DDoS protection and request filtering
- Amazon Cognito MFA for stronger authentication
- AWS KMS customer-managed keys for encryption
- AWS CloudTrail for API-level audit logging
- Amazon CloudWatch Logs with retention policies
- VPC deployment with private subnets for the agent runtime
- Remove `http://localhost` callback URLs from Amazon Cognito configuration

## License

This project is licensed under the MIT License. See the [LICENSE](LICENSE) file for details.
