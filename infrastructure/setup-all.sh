#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "============================================"
echo " Full Infrastructure Setup"
echo " ChatGPT Clone - AWS ECS Fargate Deployment"
echo "============================================"
echo ""

bash "$SCRIPT_DIR/01-create-ecr.sh"
echo ""

bash "$SCRIPT_DIR/02-create-networking.sh"
echo ""

bash "$SCRIPT_DIR/03-create-security-groups.sh"
echo ""

bash "$SCRIPT_DIR/04-create-elasticache.sh"
echo ""

bash "$SCRIPT_DIR/05-create-alb.sh"
echo ""

bash "$SCRIPT_DIR/06-create-ecs.sh"
echo ""

bash "$SCRIPT_DIR/07-push-images.sh"
echo ""

bash "$SCRIPT_DIR/08-update-services.sh"
echo ""

bash "$SCRIPT_DIR/10-create-grafana.sh"
echo ""

source "$SCRIPT_DIR/alb-outputs.env"
echo "============================================"
echo " SETUP COMPLETE!"
echo "============================================"
echo ""
echo " Application URL:  http://$ALB_DNS"
echo " Grafana Dashboard: http://$ALB_DNS/grafana"
echo "   Default login: admin / admin"
echo ""
echo " It may take 2-5 minutes for services to become healthy."
echo " Monitor with:"
echo "   aws ecs describe-services --cluster $ECS_CLUSTER_NAME --services $BACKEND_SERVICE_NAME $FRONTEND_SERVICE_NAME"
echo ""
