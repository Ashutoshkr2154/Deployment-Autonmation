#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"
source "$SCRIPT_DIR/networking-outputs.env"
source "$SCRIPT_DIR/security-groups-outputs.env"

echo "========================================="
echo " Step 4: Creating ElastiCache (Redis)"
echo "========================================="

# Create ElastiCache Subnet Group
echo "Creating ElastiCache subnet group..."
aws elasticache create-cache-subnet-group \
    --cache-subnet-group-name "${PROJECT_NAME}-redis-subnet" \
    --cache-subnet-group-description "Subnet group for ${PROJECT_NAME} Redis" \
    --subnet-ids "$PRIVATE_SUBNET_1" "$PRIVATE_SUBNET_2" \
    --region "$AWS_REGION"

# Create Redis Cluster
echo "Creating Redis cluster (this may take several minutes)..."
aws elasticache create-cache-cluster \
    --cache-cluster-id "$REDIS_CLUSTER_ID" \
    --cache-node-type "$REDIS_NODE_TYPE" \
    --engine redis \
    --engine-version "7.1" \
    --num-cache-nodes "$REDIS_NUM_CACHE_NODES" \
    --cache-subnet-group-name "${PROJECT_NAME}-redis-subnet" \
    --security-group-ids "$REDIS_SG" \
    --region "$AWS_REGION" \
    --tags Key=Name,Value="${PROJECT_NAME}-redis" Key=Project,Value="${PROJECT_NAME}"

echo "  Waiting for Redis cluster to become available..."
aws elasticache wait cache-cluster-available --cache-cluster-id "$REDIS_CLUSTER_ID" --region "$AWS_REGION"

# Get Redis endpoint
REDIS_ENDPOINT=$(aws elasticache describe-cache-clusters \
    --cache-cluster-id "$REDIS_CLUSTER_ID" \
    --show-cache-node-info \
    --region "$AWS_REGION" \
    --query 'CacheClusters[0].CacheNodes[0].Endpoint.Address' --output text)

REDIS_PORT=$(aws elasticache describe-cache-clusters \
    --cache-cluster-id "$REDIS_CLUSTER_ID" \
    --show-cache-node-info \
    --region "$AWS_REGION" \
    --query 'CacheClusters[0].CacheNodes[0].Endpoint.Port' --output text)

cat > "$SCRIPT_DIR/elasticache-outputs.env" <<EOF
REDIS_ENDPOINT=$REDIS_ENDPOINT
REDIS_PORT=$REDIS_PORT
REDIS_URL=redis://${REDIS_ENDPOINT}:${REDIS_PORT}
EOF

echo ""
echo "Redis endpoint: $REDIS_ENDPOINT:$REDIS_PORT"
echo "Step 4 complete."
