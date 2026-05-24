#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"
source "$SCRIPT_DIR/networking-outputs.env"
source "$SCRIPT_DIR/security-groups-outputs.env"
source "$SCRIPT_DIR/alb-outputs.env"
source "$SCRIPT_DIR/elasticache-outputs.env"

echo "========================================="
echo " Step 6: Creating ECS Cluster & Services"
echo "========================================="

AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
BACKEND_IMAGE="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/${BACKEND_ECR_REPO}:latest"
FRONTEND_IMAGE="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/${FRONTEND_ECR_REPO}:latest"

# Create ECS Cluster with Container Insights enabled
echo "Creating ECS cluster with Container Insights..."
aws ecs create-cluster \
    --cluster-name "$ECS_CLUSTER_NAME" \
    --capacity-providers FARGATE \
    --default-capacity-provider-strategy capacityProvider=FARGATE,weight=1 \
    --settings name=containerInsights,value=enabled \
    --region "$AWS_REGION" \
    --tags key=Name,value="${PROJECT_NAME}-cluster" key=Project,value="${PROJECT_NAME}" > /dev/null
echo "  Cluster: $ECS_CLUSTER_NAME (Container Insights enabled)"

# Create IAM Role for ECS Task Execution
echo "Creating ECS task execution role..."
TRUST_POLICY='{
    "Version": "2012-10-17",
    "Statement": [{
        "Effect": "Allow",
        "Principal": {"Service": "ecs-tasks.amazonaws.com"},
        "Action": "sts:AssumeRole"
    }]
}'

EXEC_ROLE_NAME="${PROJECT_NAME}-ecs-execution-role"
if aws iam get-role --role-name "$EXEC_ROLE_NAME" 2>/dev/null; then
    echo "  Execution role already exists."
else
    aws iam create-role \
        --role-name "$EXEC_ROLE_NAME" \
        --assume-role-policy-document "$TRUST_POLICY" > /dev/null
    aws iam attach-role-policy \
        --role-name "$EXEC_ROLE_NAME" \
        --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy
    echo "  Created execution role: $EXEC_ROLE_NAME"
fi
EXEC_ROLE_ARN="arn:aws:iam::${AWS_ACCOUNT_ID}:role/${EXEC_ROLE_NAME}"

# Create IAM Task Role for backend (CloudWatch metrics + logs write)
echo "Creating backend task role..."
TASK_ROLE_NAME="${PROJECT_NAME}-backend-task-role"
if aws iam get-role --role-name "$TASK_ROLE_NAME" 2>/dev/null; then
    echo "  Backend task role already exists."
else
    aws iam create-role \
        --role-name "$TASK_ROLE_NAME" \
        --assume-role-policy-document "$TRUST_POLICY" > /dev/null
    aws iam put-role-policy --role-name "$TASK_ROLE_NAME" \
        --policy-name "CloudWatchMetricsWrite" \
        --policy-document '{
            "Version": "2012-10-17",
            "Statement": [{
                "Effect": "Allow",
                "Action": [
                    "cloudwatch:PutMetricData",
                    "logs:CreateLogStream",
                    "logs:PutLogEvents",
                    "logs:DescribeLogStreams"
                ],
                "Resource": "*"
            }]
        }'
    echo "  Created backend task role: $TASK_ROLE_NAME"
fi
TASK_ROLE_ARN="arn:aws:iam::${AWS_ACCOUNT_ID}:role/${TASK_ROLE_NAME}"

# Create CloudWatch Log Groups
echo "Creating log groups..."
aws logs create-log-group --log-group-name "/ecs/${PROJECT_NAME}/backend" --region "$AWS_REGION" 2>/dev/null || true
aws logs create-log-group --log-group-name "/ecs/${PROJECT_NAME}/frontend" --region "$AWS_REGION" 2>/dev/null || true

# Register Backend Task Definition
echo "Registering backend task definition..."
BACKEND_TASK_DEF=$(cat <<TASKEOF
{
    "family": "${BACKEND_TASK_FAMILY}",
    "networkMode": "awsvpc",
    "requiresCompatibilities": ["FARGATE"],
    "cpu": "${BACKEND_CPU}",
    "memory": "${BACKEND_MEMORY}",
    "executionRoleArn": "${EXEC_ROLE_ARN}",
    "taskRoleArn": "${TASK_ROLE_ARN}",
    "containerDefinitions": [{
        "name": "backend",
        "image": "${BACKEND_IMAGE}",
        "essential": true,
        "portMappings": [{
            "containerPort": 8000,
            "protocol": "tcp"
        }],
        "environment": [
            {"name": "OPENAI_API_KEY", "value": "${OPENAI_API_KEY}"},
            {"name": "MONGODB_URI", "value": "${MONGODB_URI}"},
            {"name": "MONGODB_DB_NAME", "value": "${MONGODB_DB_NAME}"},
            {"name": "REDIS_URL", "value": "${REDIS_URL}"},
            {"name": "ALLOWED_ORIGINS", "value": "http://${ALB_DNS}"},
            {"name": "UPLOAD_DIR", "value": "uploads"},
            {"name": "AWS_REGION", "value": "${AWS_REGION}"},
            {"name": "ENVIRONMENT", "value": "${ENVIRONMENT}"},
            {"name": "LOG_LEVEL", "value": "INFO"}
        ],
        "logConfiguration": {
            "logDriver": "awslogs",
            "options": {
                "awslogs-group": "/ecs/${PROJECT_NAME}/backend",
                "awslogs-region": "${AWS_REGION}",
                "awslogs-stream-prefix": "backend"
            }
        }
    }]
}
TASKEOF
)

aws ecs register-task-definition \
    --cli-input-json "$BACKEND_TASK_DEF" \
    --region "$AWS_REGION" > /dev/null
echo "  Backend task definition registered."

# Register Frontend Task Definition
echo "Registering frontend task definition..."
FRONTEND_TASK_DEF=$(cat <<TASKEOF
{
    "family": "${FRONTEND_TASK_FAMILY}",
    "networkMode": "awsvpc",
    "requiresCompatibilities": ["FARGATE"],
    "cpu": "${FRONTEND_CPU}",
    "memory": "${FRONTEND_MEMORY}",
    "executionRoleArn": "${EXEC_ROLE_ARN}",
    "containerDefinitions": [{
        "name": "frontend",
        "image": "${FRONTEND_IMAGE}",
        "essential": true,
        "portMappings": [{
            "containerPort": 3000,
            "protocol": "tcp"
        }],
        "environment": [
            {"name": "NEXT_PUBLIC_API_URL", "value": "http://${ALB_DNS}"}
        ],
        "logConfiguration": {
            "logDriver": "awslogs",
            "options": {
                "awslogs-group": "/ecs/${PROJECT_NAME}/frontend",
                "awslogs-region": "${AWS_REGION}",
                "awslogs-stream-prefix": "frontend"
            }
        }
    }]
}
TASKEOF
)

aws ecs register-task-definition \
    --cli-input-json "$FRONTEND_TASK_DEF" \
    --region "$AWS_REGION" > /dev/null
echo "  Frontend task definition registered."

# Create Backend Service
echo "Creating backend ECS service..."
aws ecs create-service \
    --cluster "$ECS_CLUSTER_NAME" \
    --service-name "$BACKEND_SERVICE_NAME" \
    --task-definition "$BACKEND_TASK_FAMILY" \
    --desired-count 1 \
    --launch-type FARGATE \
    --network-configuration "awsvpcConfiguration={subnets=[$PRIVATE_SUBNET_1,$PRIVATE_SUBNET_2],securityGroups=[$ECS_SG],assignPublicIp=DISABLED}" \
    --load-balancers "targetGroupArn=$BACKEND_TG_ARN,containerName=backend,containerPort=8000" \
    --region "$AWS_REGION" > /dev/null
echo "  Backend service created."

# Create Frontend Service
echo "Creating frontend ECS service..."
aws ecs create-service \
    --cluster "$ECS_CLUSTER_NAME" \
    --service-name "$FRONTEND_SERVICE_NAME" \
    --task-definition "$FRONTEND_TASK_FAMILY" \
    --desired-count 1 \
    --launch-type FARGATE \
    --network-configuration "awsvpcConfiguration={subnets=[$PRIVATE_SUBNET_1,$PRIVATE_SUBNET_2],securityGroups=[$ECS_SG],assignPublicIp=DISABLED}" \
    --load-balancers "targetGroupArn=$FRONTEND_TG_ARN,containerName=frontend,containerPort=3000" \
    --region "$AWS_REGION" > /dev/null
echo "  Frontend service created."

cat > "$SCRIPT_DIR/ecs-outputs.env" <<EOF
ECS_CLUSTER_NAME=$ECS_CLUSTER_NAME
BACKEND_SERVICE_NAME=$BACKEND_SERVICE_NAME
FRONTEND_SERVICE_NAME=$FRONTEND_SERVICE_NAME
EXEC_ROLE_ARN=$EXEC_ROLE_ARN
TASK_ROLE_ARN=$TASK_ROLE_ARN
BACKEND_IMAGE=$BACKEND_IMAGE
FRONTEND_IMAGE=$FRONTEND_IMAGE
EOF

echo ""
echo "ECS Services are starting. It may take a few minutes for tasks to reach a healthy state."
echo "Access the application at: http://$ALB_DNS"
echo "Step 6 complete."
