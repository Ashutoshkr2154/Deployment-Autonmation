#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"
source "$SCRIPT_DIR/networking-outputs.env" 2>/dev/null || true
source "$SCRIPT_DIR/security-groups-outputs.env" 2>/dev/null || true
source "$SCRIPT_DIR/alb-outputs.env" 2>/dev/null || true
source "$SCRIPT_DIR/elasticache-outputs.env" 2>/dev/null || true
source "$SCRIPT_DIR/grafana-outputs.env" 2>/dev/null || true

echo "========================================="
echo " CLEANUP: Removing all AWS resources"
echo " (This is destructive - Ctrl+C to abort)"
echo "========================================="
echo ""
read -p "Are you sure you want to delete ALL resources? (yes/no): " CONFIRM
if [ "$CONFIRM" != "yes" ]; then
    echo "Aborted."
    exit 0
fi

echo "Deleting ECS services..."
GRAFANA_SERVICE_NAME="${GRAFANA_SERVICE_NAME:-${PROJECT_NAME}-grafana-service}"
aws ecs update-service --cluster "$ECS_CLUSTER_NAME" --service "$BACKEND_SERVICE_NAME" --desired-count 0 --region "$AWS_REGION" 2>/dev/null || true
aws ecs update-service --cluster "$ECS_CLUSTER_NAME" --service "$FRONTEND_SERVICE_NAME" --desired-count 0 --region "$AWS_REGION" 2>/dev/null || true
aws ecs update-service --cluster "$ECS_CLUSTER_NAME" --service "$GRAFANA_SERVICE_NAME" --desired-count 0 --region "$AWS_REGION" 2>/dev/null || true
sleep 10
aws ecs delete-service --cluster "$ECS_CLUSTER_NAME" --service "$BACKEND_SERVICE_NAME" --force --region "$AWS_REGION" 2>/dev/null || true
aws ecs delete-service --cluster "$ECS_CLUSTER_NAME" --service "$FRONTEND_SERVICE_NAME" --force --region "$AWS_REGION" 2>/dev/null || true
aws ecs delete-service --cluster "$ECS_CLUSTER_NAME" --service "$GRAFANA_SERVICE_NAME" --force --region "$AWS_REGION" 2>/dev/null || true

echo "Deleting ECS cluster..."
aws ecs delete-cluster --cluster "$ECS_CLUSTER_NAME" --region "$AWS_REGION" 2>/dev/null || true

echo "Deleting ALB resources..."
if [ -n "${LISTENER_ARN:-}" ]; then
    aws elbv2 delete-listener --listener-arn "$LISTENER_ARN" --region "$AWS_REGION" 2>/dev/null || true
fi
if [ -n "${ALB_ARN:-}" ]; then
    aws elbv2 delete-load-balancer --load-balancer-arn "$ALB_ARN" --region "$AWS_REGION" 2>/dev/null || true
fi
sleep 10
if [ -n "${BACKEND_TG_ARN:-}" ]; then
    aws elbv2 delete-target-group --target-group-arn "$BACKEND_TG_ARN" --region "$AWS_REGION" 2>/dev/null || true
fi
if [ -n "${FRONTEND_TG_ARN:-}" ]; then
    aws elbv2 delete-target-group --target-group-arn "$FRONTEND_TG_ARN" --region "$AWS_REGION" 2>/dev/null || true
fi
if [ -n "${GRAFANA_TG_ARN:-}" ]; then
    aws elbv2 delete-target-group --target-group-arn "$GRAFANA_TG_ARN" --region "$AWS_REGION" 2>/dev/null || true
fi

echo "Deleting ElastiCache..."
aws elasticache delete-cache-cluster --cache-cluster-id "$REDIS_CLUSTER_ID" --region "$AWS_REGION" 2>/dev/null || true
echo "  Waiting for Redis to be deleted..."
sleep 60
aws elasticache delete-cache-subnet-group --cache-subnet-group-name "${PROJECT_NAME}-redis-subnet" --region "$AWS_REGION" 2>/dev/null || true

echo "Deleting NAT Gateway..."
if [ -n "${NAT_GW:-}" ]; then
    aws ec2 delete-nat-gateway --nat-gateway-id "$NAT_GW" --region "$AWS_REGION" 2>/dev/null || true
    sleep 60
fi
if [ -n "${EIP_ALLOC:-}" ]; then
    aws ec2 release-address --allocation-id "$EIP_ALLOC" --region "$AWS_REGION" 2>/dev/null || true
fi

echo "Deleting security groups..."
for SG in "${GRAFANA_SG:-}" "${REDIS_SG:-}" "${ECS_SG:-}" "${ALB_SG:-}"; do
    [ -n "$SG" ] && aws ec2 delete-security-group --group-id "$SG" --region "$AWS_REGION" 2>/dev/null || true
done

echo "Deleting subnets and routing..."
for SUBNET in "${PUBLIC_SUBNET_1:-}" "${PUBLIC_SUBNET_2:-}" "${PRIVATE_SUBNET_1:-}" "${PRIVATE_SUBNET_2:-}"; do
    [ -n "$SUBNET" ] && aws ec2 delete-subnet --subnet-id "$SUBNET" --region "$AWS_REGION" 2>/dev/null || true
done
for RT in "${PUBLIC_RT:-}" "${PRIVATE_RT:-}"; do
    if [ -n "$RT" ]; then
        ASSOCS=$(aws ec2 describe-route-tables --route-table-ids "$RT" --region "$AWS_REGION" \
            --query 'RouteTables[0].Associations[?!Main].RouteTableAssociationId' --output text 2>/dev/null || echo "")
        for ASSOC in $ASSOCS; do
            aws ec2 disassociate-route-table --association-id "$ASSOC" --region "$AWS_REGION" 2>/dev/null || true
        done
        aws ec2 delete-route-table --route-table-id "$RT" --region "$AWS_REGION" 2>/dev/null || true
    fi
done

if [ -n "${IGW_ID:-}" ] && [ -n "${VPC_ID:-}" ]; then
    aws ec2 detach-internet-gateway --internet-gateway-id "$IGW_ID" --vpc-id "$VPC_ID" --region "$AWS_REGION" 2>/dev/null || true
    aws ec2 delete-internet-gateway --internet-gateway-id "$IGW_ID" --region "$AWS_REGION" 2>/dev/null || true
fi

if [ -n "${VPC_ID:-}" ]; then
    echo "Deleting VPC..."
    aws ec2 delete-vpc --vpc-id "$VPC_ID" --region "$AWS_REGION" 2>/dev/null || true
fi

echo "Deleting ECR repositories..."
aws ecr delete-repository --repository-name "$BACKEND_ECR_REPO" --force --region "$AWS_REGION" 2>/dev/null || true
aws ecr delete-repository --repository-name "$FRONTEND_ECR_REPO" --force --region "$AWS_REGION" 2>/dev/null || true
aws ecr delete-repository --repository-name "$GRAFANA_ECR_REPO" --force --region "$AWS_REGION" 2>/dev/null || true

echo "Deleting IAM roles..."
EXEC_ROLE_NAME="${PROJECT_NAME}-ecs-execution-role"
aws iam detach-role-policy --role-name "$EXEC_ROLE_NAME" --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy 2>/dev/null || true
aws iam delete-role --role-name "$EXEC_ROLE_NAME" 2>/dev/null || true

TASK_ROLE_NAME="${PROJECT_NAME}-backend-task-role"
aws iam delete-role-policy --role-name "$TASK_ROLE_NAME" --policy-name "CloudWatchMetricsWrite" 2>/dev/null || true
aws iam delete-role --role-name "$TASK_ROLE_NAME" 2>/dev/null || true

GRAFANA_TASK_ROLE="${PROJECT_NAME}-grafana-task-role"
aws iam delete-role-policy --role-name "$GRAFANA_TASK_ROLE" --policy-name "CloudWatchReadAccess" 2>/dev/null || true
aws iam delete-role --role-name "$GRAFANA_TASK_ROLE" 2>/dev/null || true

echo "Deleting log groups..."
aws logs delete-log-group --log-group-name "/ecs/${PROJECT_NAME}/backend" --region "$AWS_REGION" 2>/dev/null || true
aws logs delete-log-group --log-group-name "/ecs/${PROJECT_NAME}/frontend" --region "$AWS_REGION" 2>/dev/null || true
aws logs delete-log-group --log-group-name "/ecs/${PROJECT_NAME}/grafana" --region "$AWS_REGION" 2>/dev/null || true

echo ""
echo "Cleanup complete. All resources deleted."
