#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"
source "$SCRIPT_DIR/networking-outputs.env"
source "$SCRIPT_DIR/security-groups-outputs.env"

echo "========================================="
echo " Step 5: Creating Application Load Balancer"
echo "========================================="

# Create ALB
echo "Creating ALB..."
ALB_ARN=$(aws elbv2 create-load-balancer \
    --name "$ALB_NAME" \
    --subnets "$PUBLIC_SUBNET_1" "$PUBLIC_SUBNET_2" \
    --security-groups "$ALB_SG" \
    --scheme internet-facing \
    --type application \
    --region "$AWS_REGION" \
    --tags Key=Name,Value="${PROJECT_NAME}-alb" Key=Project,Value="${PROJECT_NAME}" \
    --query 'LoadBalancers[0].LoadBalancerArn' --output text)

ALB_DNS=$(aws elbv2 describe-load-balancers \
    --load-balancer-arns "$ALB_ARN" \
    --region "$AWS_REGION" \
    --query 'LoadBalancers[0].DNSName' --output text)

echo "  ALB ARN: $ALB_ARN"
echo "  ALB DNS: $ALB_DNS"

# Create Backend Target Group
echo "Creating backend target group..."
BACKEND_TG_ARN=$(aws elbv2 create-target-group \
    --name "$BACKEND_TG_NAME" \
    --protocol HTTP \
    --port 8000 \
    --vpc-id "$VPC_ID" \
    --target-type ip \
    --health-check-path "/api/health" \
    --health-check-interval-seconds 30 \
    --health-check-timeout-seconds 10 \
    --healthy-threshold-count 2 \
    --unhealthy-threshold-count 3 \
    --region "$AWS_REGION" \
    --query 'TargetGroups[0].TargetGroupArn' --output text)
echo "  Backend TG: $BACKEND_TG_ARN"

# Create Frontend Target Group
echo "Creating frontend target group..."
FRONTEND_TG_ARN=$(aws elbv2 create-target-group \
    --name "$FRONTEND_TG_NAME" \
    --protocol HTTP \
    --port 3000 \
    --vpc-id "$VPC_ID" \
    --target-type ip \
    --health-check-path "/" \
    --health-check-interval-seconds 30 \
    --health-check-timeout-seconds 10 \
    --healthy-threshold-count 2 \
    --unhealthy-threshold-count 3 \
    --region "$AWS_REGION" \
    --query 'TargetGroups[0].TargetGroupArn' --output text)
echo "  Frontend TG: $FRONTEND_TG_ARN"

# Create Listener - default forwards to frontend
echo "Creating HTTP listener..."
LISTENER_ARN=$(aws elbv2 create-listener \
    --load-balancer-arn "$ALB_ARN" \
    --protocol HTTP \
    --port 80 \
    --default-actions Type=forward,TargetGroupArn="$FRONTEND_TG_ARN" \
    --region "$AWS_REGION" \
    --query 'Listeners[0].ListenerArn' --output text)

# Add rule to route /api/* to backend
echo "Adding /api/* routing rule..."
aws elbv2 create-rule \
    --listener-arn "$LISTENER_ARN" \
    --priority 10 \
    --conditions Field=path-pattern,Values='/api/*' \
    --actions Type=forward,TargetGroupArn="$BACKEND_TG_ARN" \
    --region "$AWS_REGION" > /dev/null

cat > "$SCRIPT_DIR/alb-outputs.env" <<EOF
ALB_ARN=$ALB_ARN
ALB_DNS=$ALB_DNS
BACKEND_TG_ARN=$BACKEND_TG_ARN
FRONTEND_TG_ARN=$FRONTEND_TG_ARN
LISTENER_ARN=$LISTENER_ARN
EOF

echo ""
echo "ALB DNS Name: http://$ALB_DNS"
echo "  /api/* -> Backend (port 8000)"
echo "  /*     -> Frontend (port 3000)"
echo "Step 5 complete."
