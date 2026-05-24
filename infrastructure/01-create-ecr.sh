#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"

echo "========================================="
echo " Step 1: Creating ECR Repositories"
echo "========================================="

create_ecr_repo() {
    local repo_name=$1
    echo "Creating ECR repository: $repo_name"

    if aws ecr describe-repositories --repository-names "$repo_name" --region "$AWS_REGION" 2>/dev/null; then
        echo "  Repository '$repo_name' already exists. Skipping."
    else
        aws ecr create-repository \
            --repository-name "$repo_name" \
            --region "$AWS_REGION" \
            --image-scanning-configuration scanOnPush=true \
            --image-tag-mutability MUTABLE
        echo "  Repository '$repo_name' created successfully."
    fi

    # Set lifecycle policy to keep only the last 10 images
    aws ecr put-lifecycle-policy \
        --repository-name "$repo_name" \
        --region "$AWS_REGION" \
        --lifecycle-policy-text '{
            "rules": [{
                "rulePriority": 1,
                "description": "Keep only last 10 images",
                "selection": {
                    "tagStatus": "any",
                    "countType": "imageCountMoreThan",
                    "countNumber": 10
                },
                "action": { "type": "expire" }
            }]
        }'
    echo "  Lifecycle policy set for '$repo_name'."
}

create_ecr_repo "$BACKEND_ECR_REPO"
create_ecr_repo "$FRONTEND_ECR_REPO"
create_ecr_repo "$GRAFANA_ECR_REPO"

# Output ECR URIs
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
echo ""
echo "ECR Repository URIs:"
echo "  Backend:  ${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/${BACKEND_ECR_REPO}"
echo "  Frontend: ${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/${FRONTEND_ECR_REPO}"
echo "  Grafana:  ${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/${GRAFANA_ECR_REPO}"
echo ""
echo "Step 1 complete."
