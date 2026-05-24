#!/bin/bash
# ============================================================
# AWS Infrastructure Configuration
# Update these values before running the setup scripts
# ============================================================

export AWS_REGION="ap-south-1"
export PROJECT_NAME="chatgpt-clone"
export ENVIRONMENT="production"

# ECR Repository names
export BACKEND_ECR_REPO="${PROJECT_NAME}-backend"
export FRONTEND_ECR_REPO="${PROJECT_NAME}-frontend"
export GRAFANA_ECR_REPO="${PROJECT_NAME}-grafana"

# ECS Configuration
export ECS_CLUSTER_NAME="${PROJECT_NAME}-cluster"
export BACKEND_SERVICE_NAME="${PROJECT_NAME}-backend-service"
export FRONTEND_SERVICE_NAME="${PROJECT_NAME}-frontend-service"
export BACKEND_TASK_FAMILY="${PROJECT_NAME}-backend-task"
export FRONTEND_TASK_FAMILY="${PROJECT_NAME}-frontend-task"

# Fargate resource allocation
export BACKEND_CPU="512"
export BACKEND_MEMORY="1024"
export FRONTEND_CPU="256"
export FRONTEND_MEMORY="512"

# ElastiCache Configuration
export REDIS_CLUSTER_ID="${PROJECT_NAME}-redis"
export REDIS_NODE_TYPE="cache.t3.micro"
export REDIS_NUM_CACHE_NODES="1"

# ALB Configuration
export ALB_NAME="${PROJECT_NAME}-alb"
export BACKEND_TG_NAME="${PROJECT_NAME}-backend-tg"
export FRONTEND_TG_NAME="${PROJECT_NAME}-frontend-tg"

# Networking
export VPC_CIDR="10.0.0.0/16"
export PUBLIC_SUBNET_1_CIDR="10.0.1.0/24"
export PUBLIC_SUBNET_2_CIDR="10.0.2.0/24"
export PRIVATE_SUBNET_1_CIDR="10.0.3.0/24"
export PRIVATE_SUBNET_2_CIDR="10.0.4.0/24"

# Grafana Configuration
export GRAFANA_ADMIN_USER="${GRAFANA_ADMIN_USER:-admin}"
export GRAFANA_ADMIN_PASSWORD="${GRAFANA_ADMIN_PASSWORD:-admin}"

# Application environment variables (set these with your actual values)
export OPENAI_API_KEY="${OPENAI_API_KEY:-sk-your-key}"
export MONGODB_URI="${MONGODB_URI:-mongodb+srv://user:pass@cluster.mongodb.net/chatapp}"
export MONGODB_DB_NAME="chatapp"
