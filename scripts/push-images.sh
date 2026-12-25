#!/usr/bin/env bash
# first push by hand. run from the project folder: bash scripts/push-images.sh
set -euo pipefail
REGION="${AWS_REGION:-ap-southeast-2}"
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
REGISTRY="$ACCOUNT.dkr.ecr.$REGION.amazonaws.com"

aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "$REGISTRY"

for app in frontend backend; do
  # Fargate is x86, my Mac is not
  docker build --platform linux/amd64 --provenance=false -t "$REGISTRY/yoobee-fion-$app:v1" "app-$app"
  docker push "$REGISTRY/yoobee-fion-$app:v1"
done
