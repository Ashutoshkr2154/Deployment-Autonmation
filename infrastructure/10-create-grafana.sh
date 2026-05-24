#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"
source "$SCRIPT_DIR/networking-outputs.env"
source "$SCRIPT_DIR/security-groups-outputs.env"
source "$SCRIPT_DIR/alb-outputs.env"
source "$SCRIPT_DIR/ecs-outputs.env"

echo "========================================="
echo " Step 10: Deploying Grafana"
echo "========================================="

AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

GRAFANA_ECR_REPO="${PROJECT_NAME}-grafana"
GRAFANA_IMAGE="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/${GRAFANA_ECR_REPO}:latest"
GRAFANA_SERVICE_NAME="${PROJECT_NAME}-grafana-service"
GRAFANA_TASK_FAMILY="${PROJECT_NAME}-grafana-task"

# Create ECR repo for Grafana
echo "Creating Grafana ECR repository..."
if aws ecr describe-repositories --repository-names "$GRAFANA_ECR_REPO" --region "$AWS_REGION" 2>/dev/null; then
    echo "  Already exists."
else
    aws ecr create-repository --repository-name "$GRAFANA_ECR_REPO" --region "$AWS_REGION" \
        --image-scanning-configuration scanOnPush=true > /dev/null
fi

# Build and push Grafana image
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ECR_URI="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"

echo "Logging into ECR..."
aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$ECR_URI"

echo "Building Grafana image..."
docker build -t "${GRAFANA_ECR_REPO}:latest" "$PROJECT_ROOT/grafana"
docker tag "${GRAFANA_ECR_REPO}:latest" "${GRAFANA_IMAGE}"
docker push "${GRAFANA_IMAGE}"

# Create Grafana security group
echo "Creating Grafana security group..."
GRAFANA_SG=$(aws ec2 create-security-group \
    --group-name "${PROJECT_NAME}-grafana-sg" \
    --description "Security group for Grafana" \
    --vpc-id "$VPC_ID" \
    --region "$AWS_REGION" \
    --query 'GroupId' --output text)

aws ec2 authorize-security-group-ingress --group-id "$GRAFANA_SG" --protocol tcp --port 3001 --source-group "$ALB_SG" --region "$AWS_REGION"
aws ec2 create-tags --resources "$GRAFANA_SG" --tags Key=Name,Value="${PROJECT_NAME}-grafana-sg" Key=Project,Value="${PROJECT_NAME}" --region "$AWS_REGION"

# Create Grafana Target Group
echo "Creating Grafana target group..."
GRAFANA_TG_ARN=$(aws elbv2 create-target-group \
    --name "${PROJECT_NAME}-grafana-tg" \
    --protocol HTTP \
    --port 3001 \
    --vpc-id "$VPC_ID" \
    --target-type ip \
    --health-check-path "/api/health" \
    --health-check-interval-seconds 30 \
    --region "$AWS_REGION" \
    --query 'TargetGroups[0].TargetGroupArn' --output text)

# Add /grafana path to ALB listener
echo "Adding /grafana routing rule..."
aws elbv2 create-rule \
    --listener-arn "$LISTENER_ARN" \
    --priority 5 \
    --conditions Field=path-pattern,Values='/grafana*' \
    --actions Type=forward,TargetGroupArn="$GRAFANA_TG_ARN" \
    --region "$AWS_REGION" > /dev/null

# Create IAM task role for Grafana to read CloudWatch
GRAFANA_TASK_ROLE="${PROJECT_NAME}-grafana-task-role"
TRUST_POLICY='{
    "Version": "2012-10-17",
    "Statement": [{
        "Effect": "Allow",
        "Principal": {"Service": "ecs-tasks.amazonaws.com"},
        "Action": "sts:AssumeRole"
    }]
}'

echo "Creating Grafana task role..."
if aws iam get-role --role-name "$GRAFANA_TASK_ROLE" 2>/dev/null; then
    echo "  Role already exists."
else
    aws iam create-role --role-name "$GRAFANA_TASK_ROLE" \
        --assume-role-policy-document "$TRUST_POLICY" > /dev/null

    aws iam put-role-policy --role-name "$GRAFANA_TASK_ROLE" \
        --policy-name "CloudWatchReadAccess" \
        --policy-document '{
            "Version": "2012-10-17",
            "Statement": [
                {
                    "Effect": "Allow",
                    "Action": [
                        "cloudwatch:DescribeAlarmsForMetric",
                        "cloudwatch:DescribeAlarmHistory",
                        "cloudwatch:DescribeAlarms",
                        "cloudwatch:ListMetrics",
                        "cloudwatch:GetMetricData",
                        "cloudwatch:GetMetricStatistics",
                        "cloudwatch:GetInsightRuleReport",
                        "logs:DescribeLogGroups",
                        "logs:GetLogGroupFields",
                        "logs:StartQuery",
                        "logs:StopQuery",
                        "logs:GetQueryResults",
                        "logs:GetLogEvents",
                        "logs:FilterLogEvents",
                        "ec2:DescribeTags",
                        "ec2:DescribeInstances",
                        "ec2:DescribeRegions",
                        "tag:GetResources",
                        "ecs:ListClusters",
                        "ecs:ListServices",
                        "ecs:DescribeServices"
                    ],
                    "Resource": "*"
                }
            ]
        }'
fi
GRAFANA_TASK_ROLE_ARN="arn:aws:iam::${AWS_ACCOUNT_ID}:role/${GRAFANA_TASK_ROLE}"

# Create log group
aws logs create-log-group --log-group-name "/ecs/${PROJECT_NAME}/grafana" --region "$AWS_REGION" 2>/dev/null || true

# Register Grafana task definition
echo "Registering Grafana task definition..."
GRAFANA_TASK_DEF=$(cat <<TASKEOF
{
    "family": "${GRAFANA_TASK_FAMILY}",
    "networkMode": "awsvpc",
    "requiresCompatibilities": ["FARGATE"],
    "cpu": "256",
    "memory": "512",
    "executionRoleArn": "${EXEC_ROLE_ARN}",
    "taskRoleArn": "${GRAFANA_TASK_ROLE_ARN}",
    "containerDefinitions": [{
        "name": "grafana",
        "image": "${GRAFANA_IMAGE}",
        "essential": true,
        "portMappings": [{
            "containerPort": 3001,
            "protocol": "tcp"
        }],
        "environment": [
            {"name": "GF_SERVER_HTTP_PORT", "value": "3001"},
            {"name": "GF_SERVER_ROOT_URL", "value": "http://${ALB_DNS}/grafana"},
            {"name": "GF_SERVER_SERVE_FROM_SUB_PATH", "value": "true"},
            {"name": "GF_SECURITY_ADMIN_USER", "value": "${GRAFANA_ADMIN_USER:-admin}"},
            {"name": "GF_SECURITY_ADMIN_PASSWORD", "value": "${GRAFANA_ADMIN_PASSWORD:-admin}"},
            {"name": "AWS_REGION", "value": "${AWS_REGION}"}
        ],
        "logConfiguration": {
            "logDriver": "awslogs",
            "options": {
                "awslogs-group": "/ecs/${PROJECT_NAME}/grafana",
                "awslogs-region": "${AWS_REGION}",
                "awslogs-stream-prefix": "grafana"
            }
        }
    }]
}
TASKEOF
)

aws ecs register-task-definition \
    --cli-input-json "$GRAFANA_TASK_DEF" \
    --region "$AWS_REGION" > /dev/null

# Create Grafana service
echo "Creating Grafana ECS service..."
aws ecs create-service \
    --cluster "$ECS_CLUSTER_NAME" \
    --service-name "$GRAFANA_SERVICE_NAME" \
    --task-definition "$GRAFANA_TASK_FAMILY" \
    --desired-count 1 \
    --launch-type FARGATE \
    --network-configuration "awsvpcConfiguration={subnets=[$PRIVATE_SUBNET_1,$PRIVATE_SUBNET_2],securityGroups=[$GRAFANA_SG],assignPublicIp=DISABLED}" \
    --load-balancers "targetGroupArn=$GRAFANA_TG_ARN,containerName=grafana,containerPort=3001" \
    --region "$AWS_REGION" > /dev/null

cat > "$SCRIPT_DIR/grafana-outputs.env" <<EOF
GRAFANA_ECR_REPO=$GRAFANA_ECR_REPO
GRAFANA_IMAGE=$GRAFANA_IMAGE
GRAFANA_SERVICE_NAME=$GRAFANA_SERVICE_NAME
GRAFANA_SG=$GRAFANA_SG
GRAFANA_TG_ARN=$GRAFANA_TG_ARN
GRAFANA_TASK_ROLE_ARN=$GRAFANA_TASK_ROLE_ARN
EOF

echo ""
echo "Grafana deployed!"
echo "  Dashboard URL: http://${ALB_DNS}/grafana"
echo "  Default login: admin / admin"
echo "Step 10 complete."
