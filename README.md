# AI Chat Assistant (ChatGPT Clone)

A full-stack ChatGPT-like application with file upload support, deployed on AWS ECS Fargate with automated CI/CD, comprehensive logging, CloudWatch monitoring, and a Grafana dashboard.

## Architecture

```
┌─────────────┐     ┌──────────────────────────────────────────┐
│   GitHub     │────>│  GitHub Actions CI/CD                    │
│   (Push)     │     │  - Build Docker images                   │
└─────────────┘     │  - Push to ECR                           │
                    │  - Deploy to ECS                         │
                    └──────────────┬───────────────────────────┘
                                   │
                    ┌──────────────▼───────────────────────────┐
                    │           AWS Cloud                       │
                    │                                           │
                    │  ┌─────────────────────────────────┐     │
                    │  │  Application Load Balancer       │     │
                    │  │  /api/*     → Backend (8000)     │     │
                    │  │  /grafana*  → Grafana (3001)     │     │
                    │  │  /*         → Frontend (3000)    │     │
                    │  └──────────┬──────────────────────┘     │
                    │             │                             │
                    │  ┌──────────▼──────────────────────┐     │
                    │  │  ECS Fargate Cluster             │     │
                    │  │  (Container Insights enabled)    │     │
                    │  │  ┌────────┐ ┌────────┐ ┌──────┐ │     │
                    │  │  │Backend │ │Frontend│ │Grafana│ │     │
                    │  │  │FastAPI │ │Next.js │ │ OSS  │ │     │
                    │  │  └───┬────┘ └────────┘ └──┬───┘ │     │
                    │  └──────┼────────────────────┼─────┘     │
                    │         │                    │            │
                    │  ┌──────▼─────┐  ┌───────────▼────────┐  │
                    │  │ElastiCache │  │  CloudWatch         │  │
                    │  │  (Redis)   │  │  - Logs (JSON)      │  │
                    │  └────────────┘  │  - Custom Metrics   │  │
                    │                  │  - Container Insights│  │
                    │  ┌────────────┐  └────────────────────┘  │
                    │  │MongoDB     │                           │
                    │  │Atlas (Ext) │                           │
                    │  └────────────┘                           │
                    └──────────────────────────────────────────┘
```

## Tech Stack

| Layer          | Technology                          |
|----------------|-------------------------------------|
| Frontend       | Next.js 15, TypeScript, Tailwind CSS |
| Backend        | Python, FastAPI                     |
| AI             | OpenAI GPT-4o API                   |
| Database       | MongoDB Atlas                       |
| Cache          | AWS ElastiCache (Redis)             |
| Monitoring     | CloudWatch + Grafana OSS            |
| Container      | Docker, AWS ECR                     |
| Deployment     | AWS ECS Fargate, ALB                |
| CI/CD          | GitHub Actions                      |

## Features

- ChatGPT-like conversational interface
- File upload & analysis (PDF, Word, Excel, images, text)
- File preview directly in chat (images rendered inline, documents show icon)
- File download capability
- Conversation history stored in MongoDB
- Redis caching for performance
- Markdown rendering with syntax highlighting
- Responsive dark-themed UI
- **Structured JSON logging** (all requests, responses, errors, business events)
- **CloudWatch Logs** (container stdout via ECS awslogs driver)
- **CloudWatch Custom Metrics** (request count, latency, error rates, OpenAI usage, DB latency, file uploads, cache hit rates)
- **ECS Container Insights** (CPU, memory, running task count)
- **Grafana Dashboard** with panels for all application + server metrics

## Logging & Monitoring

### What Gets Logged

Every log entry is structured JSON for easy querying in CloudWatch Logs Insights:

| Category | Events Logged |
|----------|---------------|
| HTTP | Every request start/completion with method, path, status, duration, client IP |
| Chat | Message sends, conversation CRUD, OpenAI call details |
| OpenAI | API call duration, model used, token consumption (prompt + completion), errors |
| Files | Upload count/size/type, preview/download events |
| Database | Every MongoDB operation with latency |
| Cache | Redis hits, misses, failures |
| System | App startup/shutdown, connection status |

### CloudWatch Custom Metrics (Namespace: `ChatGPTClone`)

| Metric | Unit | Dimensions |
|--------|------|------------|
| `RequestCount` | Count | Environment, Method, Path |
| `RequestLatency` | Milliseconds | Environment, Method, Path |
| `4xxErrors` / `5xxErrors` | Count | Environment, Method, Path |
| `OpenAI_CallCount` | Count | Environment, Model |
| `OpenAI_Latency` | Milliseconds | Environment, Model |
| `OpenAI_PromptTokens` / `OpenAI_CompletionTokens` | Count | Environment, Model |
| `OpenAI_Errors` | Count | Environment, Model |
| `FileUpload_Count` | Count | Environment |
| `FileUpload_TotalBytes` | Bytes | Environment |
| `FileUpload_ByType` | Count | Environment, ContentType |
| `Conversation_Events` | Count | Environment, Event |
| `Cache_Hits` / `Cache_Misses` | Count | Environment |
| `DB_Latency` | Milliseconds | Environment, Operation |

### Grafana Dashboard

The pre-built dashboard (`grafana/dashboards/chatgpt-clone.json`) includes:

- **Overview row**: Total requests, avg latency, 5xx errors, conversations created, files uploaded, cache hit rate
- **Request metrics**: Request rate over time, latency percentiles (p50/p90/p99), error rate (4xx vs 5xx), latency by endpoint
- **OpenAI metrics**: API latency (avg/p95/max), token usage over time, call count vs errors
- **Database metrics**: MongoDB latency by operation type
- **File upload metrics**: Upload count and volume over time
- **ECS server metrics**: CPU/memory utilization per service, running task count, ALB request count
- **ElastiCache metrics**: Redis CPU, memory usage, connection count
- **Log panels**: Recent error logs, slow requests (>2s) via CloudWatch Logs Insights

### Useful CloudWatch Logs Insights Queries

```
# Find all errors in the last hour
fields @timestamp, message, error_detail, path
| filter level = "ERROR"
| sort @timestamp desc

# Slow requests
fields @timestamp, method, path, status_code, duration_ms
| filter duration_ms > 2000
| sort duration_ms desc

# OpenAI usage summary
fields @timestamp, openai_model, openai_tokens, openai_duration_ms
| filter logger = "openai"
| stats sum(openai_tokens) as total_tokens, avg(openai_duration_ms) as avg_latency by bin(1h)

# File upload summary
fields @timestamp, file_count, total_file_size, file_names
| filter message = "Files uploaded"
| stats sum(file_count) as uploads, sum(total_file_size) as bytes by bin(1h)
```

## Prerequisites

- **Node.js** 20+
- **Python** 3.12+
- **Docker** & Docker Compose
- **AWS CLI** v2 configured with appropriate permissions
- **Git**
- An **OpenAI API key**
- A **MongoDB Atlas** connection URI

## Quick Start (Local Development)

### 1. Clone and configure

```bash
git clone <your-repo-url>
cd eurondeploymentautomation
```

### 2. Backend setup

```bash
cd backend
cp .env.example .env
# Edit .env with your actual values:
#   OPENAI_API_KEY=sk-...
#   MONGODB_URI=mongodb+srv://...
#   REDIS_URL=redis://localhost:6379

python -m venv venv
source venv/bin/activate  # On Windows: venv\Scripts\activate
pip install -r requirements.txt
uvicorn app.main:app --reload --port 8000
```

### 3. Frontend setup

```bash
cd frontend
cp .env.example .env.local
# Edit .env.local:
#   NEXT_PUBLIC_API_URL=http://localhost:8000

npm install
npm run dev
```

### 4. Or use Docker Compose

```bash
# Create backend/.env first with your secrets
docker-compose up --build
```

- Application: `http://localhost:3000`
- Grafana: `http://localhost:3001` (admin/admin)

## AWS Deployment (Step-by-Step)

### Prerequisites

```bash
# Verify AWS CLI is configured
aws sts get-caller-identity

# Required IAM permissions:
# - ECR (create/push repositories)
# - ECS (create clusters, services, task definitions)
# - EC2 (VPC, subnets, security groups, NAT gateway, EIP)
# - ElastiCache (create clusters)
# - ELB (create load balancers, target groups, listeners)
# - IAM (create roles, attach policies)
# - CloudWatch Logs (create log groups)
# - CloudWatch Metrics (put metric data)
```

### Step 1: Configure

Edit `infrastructure/config.sh` with your desired settings:

```bash
export OPENAI_API_KEY="sk-your-actual-key"
export MONGODB_URI="mongodb+srv://user:pass@cluster.mongodb.net/chatapp"
export GRAFANA_ADMIN_PASSWORD="your-secure-password"
```

### Step 2: Run setup scripts individually (recommended)

```bash
cd infrastructure

# 1. Create ECR repositories
bash 01-create-ecr.sh

# 2. Create VPC, subnets, internet/NAT gateways, route tables
bash 02-create-networking.sh

# 3. Create security groups (ALB, ECS, Redis)
bash 03-create-security-groups.sh

# 4. Create ElastiCache Redis cluster
bash 04-create-elasticache.sh

# 5. Create ALB with target groups and routing rules
bash 05-create-alb.sh

# 6. Create ECS cluster (Container Insights), task definitions, services
bash 06-create-ecs.sh

# 7. Build Docker images and push to ECR
bash 07-push-images.sh

# 8. Force new deployment to pick up latest images
bash 08-update-services.sh

# 10. Deploy Grafana with CloudWatch datasource
bash 10-create-grafana.sh
```

### Or run everything at once

```bash
bash infrastructure/setup-all.sh
```

### Step 3: Configure GitHub Actions

Add these secrets to your GitHub repository (Settings > Secrets and variables > Actions):

| Secret               | Value                                    |
|----------------------|------------------------------------------|
| `AWS_ACCESS_KEY_ID`  | Your AWS access key                      |
| `AWS_SECRET_ACCESS_KEY` | Your AWS secret key                   |
| `ALB_URL`            | `http://<your-alb-dns-name>` (from step 5 output) |

### Step 4: Push and deploy

```bash
git init
git add .
git commit -m "Initial commit"
git remote add origin https://github.com/<your-username>/<your-repo>.git
git branch -M main
git push -u origin main
```

Every push to `main` triggers the CI/CD pipeline which builds all three images (backend, frontend, Grafana), pushes to ECR, and deploys to ECS.

## Cleanup

To remove all AWS resources:

```bash
bash infrastructure/09-cleanup.sh
```

## Project Structure

```
eurondeploymentautomation/
├── backend/
│   ├── app/
│   │   ├── models/            # Pydantic models
│   │   ├── routers/           # API routes (chat, files)
│   │   ├── services/          # OpenAI integration
│   │   ├── utils/             # File processing (PDF, Word, Excel)
│   │   ├── cache.py           # Redis caching layer
│   │   ├── config.py          # Environment configuration
│   │   ├── database.py        # MongoDB connection
│   │   ├── logging_config.py  # Structured JSON logging setup
│   │   ├── metrics.py         # CloudWatch custom metrics publisher
│   │   ├── middleware.py      # Request/response logging middleware
│   │   └── main.py            # FastAPI application
│   ├── Dockerfile
│   └── requirements.txt
├── frontend/
│   ├── src/
│   │   ├── app/               # Next.js app router
│   │   ├── components/        # React components
│   │   ├── lib/               # API client
│   │   └── types/             # TypeScript types
│   ├── Dockerfile
│   └── package.json
├── grafana/
│   ├── dashboards/
│   │   └── chatgpt-clone.json # Pre-built monitoring dashboard
│   ├── provisioning/
│   │   ├── datasources/       # CloudWatch datasource config
│   │   └── dashboards/        # Dashboard auto-provisioning
│   └── Dockerfile
├── infrastructure/
│   ├── 01-create-ecr.sh
│   ├── 02-create-networking.sh
│   ├── 03-create-security-groups.sh
│   ├── 04-create-elasticache.sh
│   ├── 05-create-alb.sh
│   ├── 06-create-ecs.sh        # Includes Container Insights + task roles
│   ├── 07-push-images.sh
│   ├── 08-update-services.sh
│   ├── 09-cleanup.sh
│   ├── 10-create-grafana.sh    # Grafana ECS service + IAM
│   ├── setup-all.sh
│   └── config.sh
├── .github/
│   └── workflows/
│       └── deploy.yml          # CI/CD for backend + frontend + grafana
├── docker-compose.yml
└── README.md
```

## API Endpoints

| Method | Endpoint                              | Description            |
|--------|---------------------------------------|------------------------|
| GET    | `/api/health`                         | Health check           |
| GET    | `/api/chat/conversations`             | List all conversations |
| GET    | `/api/chat/conversations/:id`         | Get conversation       |
| DELETE | `/api/chat/conversations/:id`         | Delete conversation    |
| POST   | `/api/chat/send`                      | Send message + files   |
| GET    | `/api/files/:filename`                | View/preview file      |
| GET    | `/api/files/:filename/download`       | Download file          |
