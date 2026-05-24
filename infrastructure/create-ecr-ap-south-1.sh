#!/bin/bash
# Create ECR repositories in ap-south-1 using AWS CLI
# Run once before deploying (or use: bash create-ecr-ap-south-1.sh)

set -euo pipefail

AWS_REGION="ap-south-1"
REPOS=("chatgpt-clone-backend" "chatgpt-clone-frontend" "chatgpt-clone-grafana")

echo "Creating ECR repositories in ${AWS_REGION}..."
for repo in "${REPOS[@]}"; do
  if aws ecr describe-repositories --repository-names "$repo" --region "$AWS_REGION" 2>/dev/null; then
    echo "  $repo already exists. Skipping."
  else
    aws ecr create-repository \
      --repository-name "$repo" \
      --region "$AWS_REGION" \
      --image-scanning-configuration scanOnPush=true \
      --image-tag-mutability MUTABLE
    echo "  $repo created."
  fi
done

echo ""
echo "Done. Repositories:"
for repo in "${REPOS[@]}"; do
  echo "  $repo"
done
