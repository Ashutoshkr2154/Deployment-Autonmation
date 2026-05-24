#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"
source "$SCRIPT_DIR/networking-outputs.env"

echo "========================================="
echo " Step 3: Creating Security Groups"
echo "========================================="

# ALB Security Group - allows HTTP/HTTPS from internet
echo "Creating ALB security group..."
ALB_SG=$(aws ec2 create-security-group \
    --group-name "${PROJECT_NAME}-alb-sg" \
    --description "Security group for ALB" \
    --vpc-id "$VPC_ID" \
    --region "$AWS_REGION" \
    --query 'GroupId' --output text)

aws ec2 authorize-security-group-ingress --group-id "$ALB_SG" --protocol tcp --port 80 --cidr 0.0.0.0/0 --region "$AWS_REGION"
aws ec2 authorize-security-group-ingress --group-id "$ALB_SG" --protocol tcp --port 443 --cidr 0.0.0.0/0 --region "$AWS_REGION"
aws ec2 create-tags --resources "$ALB_SG" --tags Key=Name,Value="${PROJECT_NAME}-alb-sg" Key=Project,Value="${PROJECT_NAME}" --region "$AWS_REGION"
echo "  ALB SG: $ALB_SG"

# ECS Tasks Security Group - allows traffic from ALB only
echo "Creating ECS tasks security group..."
ECS_SG=$(aws ec2 create-security-group \
    --group-name "${PROJECT_NAME}-ecs-sg" \
    --description "Security group for ECS Fargate tasks" \
    --vpc-id "$VPC_ID" \
    --region "$AWS_REGION" \
    --query 'GroupId' --output text)

aws ec2 authorize-security-group-ingress --group-id "$ECS_SG" --protocol tcp --port 8000 --source-group "$ALB_SG" --region "$AWS_REGION"
aws ec2 authorize-security-group-ingress --group-id "$ECS_SG" --protocol tcp --port 3000 --source-group "$ALB_SG" --region "$AWS_REGION"
aws ec2 create-tags --resources "$ECS_SG" --tags Key=Name,Value="${PROJECT_NAME}-ecs-sg" Key=Project,Value="${PROJECT_NAME}" --region "$AWS_REGION"
echo "  ECS SG: $ECS_SG"

# Redis Security Group - allows traffic from ECS tasks only
echo "Creating Redis security group..."
REDIS_SG=$(aws ec2 create-security-group \
    --group-name "${PROJECT_NAME}-redis-sg" \
    --description "Security group for ElastiCache Redis" \
    --vpc-id "$VPC_ID" \
    --region "$AWS_REGION" \
    --query 'GroupId' --output text)

aws ec2 authorize-security-group-ingress --group-id "$REDIS_SG" --protocol tcp --port 6379 --source-group "$ECS_SG" --region "$AWS_REGION"
aws ec2 create-tags --resources "$REDIS_SG" --tags Key=Name,Value="${PROJECT_NAME}-redis-sg" Key=Project,Value="${PROJECT_NAME}" --region "$AWS_REGION"
echo "  Redis SG: $REDIS_SG"

# Save outputs
cat > "$SCRIPT_DIR/security-groups-outputs.env" <<EOF
ALB_SG=$ALB_SG
ECS_SG=$ECS_SG
REDIS_SG=$REDIS_SG
EOF

echo ""
echo "Security group outputs saved."
echo "Step 3 complete."
