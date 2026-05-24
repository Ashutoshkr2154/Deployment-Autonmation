#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"

echo "========================================="
echo " Step 8: Force New Deployment on ECS"
echo "========================================="

echo "Updating backend service..."
aws ecs update-service \
    --cluster "$ECS_CLUSTER_NAME" \
    --service "$BACKEND_SERVICE_NAME" \
    --force-new-deployment \
    --region "$AWS_REGION" > /dev/null
echo "  Backend service update triggered."

echo "Updating frontend service..."
aws ecs update-service \
    --cluster "$ECS_CLUSTER_NAME" \
    --service "$FRONTEND_SERVICE_NAME" \
    --force-new-deployment \
    --region "$AWS_REGION" > /dev/null
echo "  Frontend service update triggered."

echo ""
echo "Deployments triggered. Services will roll out new tasks."
echo "Monitor with: aws ecs describe-services --cluster $ECS_CLUSTER_NAME --services $BACKEND_SERVICE_NAME $FRONTEND_SERVICE_NAME --query 'services[].deployments'"
echo "Step 8 complete."
