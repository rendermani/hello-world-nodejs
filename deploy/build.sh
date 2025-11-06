#!/bin/bash
#
# Build and Push Docker Image
#
# This script builds the Docker image and pushes it to the registry.
#
# Usage: ./build.sh [app-name] [image-tag]
#

set -e

APP_NAME="${1:-hello-world}"
IMAGE_TAG="${2:-latest}"
REGISTRY="${REGISTRY:-registry.cloudya.net}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

echo "============================================"
echo "Building ${APP_NAME}:${IMAGE_TAG}"
echo "============================================"
echo ""

# Check Docker is available
if ! command -v docker &> /dev/null; then
  echo "❌ Error: docker not found"
  exit 1
fi

# Build image
echo "Building Docker image..."
cd "${APP_ROOT}"

docker build \
  -t "${REGISTRY}/${APP_NAME}:${IMAGE_TAG}" \
  -t "${REGISTRY}/${APP_NAME}:latest" \
  .

echo "✅ Image built successfully"
echo ""

# Push to registry
read -p "Push to registry ${REGISTRY}? (y/N) " -n 1 -r
echo ""

if [[ $REPLY =~ ^[Yy]$ ]]; then
  echo "Pushing image to registry..."
  
  docker push "${REGISTRY}/${APP_NAME}:${IMAGE_TAG}"
  
  if [[ "${IMAGE_TAG}" != "latest" ]]; then
    docker push "${REGISTRY}/${APP_NAME}:latest"
  fi
  
  echo "✅ Image pushed successfully"
  echo ""
  echo "Image available at:"
  echo "  ${REGISTRY}/${APP_NAME}:${IMAGE_TAG}"
  echo "  ${REGISTRY}/${APP_NAME}:latest"
else
  echo "Skipped registry push"
fi

echo ""
echo "Next steps:"
echo "  ./deploy/deploy.sh ${APP_NAME} ${IMAGE_TAG}"
echo ""
