#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"

echo "========================================="
echo " Step 7: Build & Push Docker Images to ECR"
echo "========================================="

AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
ECR_URI="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"

# Login to ECR
echo "Logging into ECR..."
aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$ECR_URI"

PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Build and push backend
echo "Building backend image..."
docker build -t "${BACKEND_ECR_REPO}:latest" "$PROJECT_ROOT/backend"
docker tag "${BACKEND_ECR_REPO}:latest" "${ECR_URI}/${BACKEND_ECR_REPO}:latest"
echo "Pushing backend image..."
docker push "${ECR_URI}/${BACKEND_ECR_REPO}:latest"

# Build and push frontend
echo "Building frontend image..."

# Read ALB DNS if available to set the API URL at build time
ALB_DNS=""
if [ -f "$SCRIPT_DIR/alb-outputs.env" ]; then
    source "$SCRIPT_DIR/alb-outputs.env"
fi
API_URL="${ALB_DNS:+http://$ALB_DNS}"

docker build \
    --build-arg NEXT_PUBLIC_API_URL="${API_URL:-http://localhost:8000}" \
    -t "${FRONTEND_ECR_REPO}:latest" \
    "$PROJECT_ROOT/frontend"
docker tag "${FRONTEND_ECR_REPO}:latest" "${ECR_URI}/${FRONTEND_ECR_REPO}:latest"
echo "Pushing frontend image..."
docker push "${ECR_URI}/${FRONTEND_ECR_REPO}:latest"

echo ""
echo "Images pushed successfully:"
echo "  Backend:  ${ECR_URI}/${BACKEND_ECR_REPO}:latest"
echo "  Frontend: ${ECR_URI}/${FRONTEND_ECR_REPO}:latest"
echo "Step 7 complete."
