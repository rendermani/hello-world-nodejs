#!/bin/bash
#
# Deploy Application to Nomad
#
# This script deploys the application to Nomad using the job definition.
# It supports both tagged releases and latest builds.
#
# Usage: ./deploy.sh [app-name] [image-tag]
#

set -e

APP_NAME="${1:-hello-world}"
IMAGE_TAG="${2:-latest}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "============================================"
echo "Deploying ${APP_NAME}:${IMAGE_TAG}"
echo "============================================"
echo ""

# Check if Nomad is accessible
if ! command -v nomad &> /dev/null; then
  echo "❌ Error: nomad CLI not found"
  echo "   Please install Nomad CLI: https://www.nomadproject.io/downloads"
  exit 1
fi

# Check Nomad connectivity
if ! nomad server members &> /dev/null; then
  echo "❌ Error: Cannot connect to Nomad cluster"
  echo "   Please ensure:"
  echo "   - NOMAD_ADDR is set (e.g., https://nomad.cloudya.net)"
  echo "   - NOMAD_TOKEN is set (if ACLs are enabled)"
  exit 1
fi

# Validate job definition
echo "Validating job definition..."
if ! nomad job validate \
  -var="app_name=${APP_NAME}" \
  -var="image_tag=${IMAGE_TAG}" \
  "${SCRIPT_DIR}/nomad-job.hcl"; then
  echo "❌ Error: Job validation failed"
  exit 1
fi

echo "✅ Job definition is valid"
echo ""

# Plan deployment
echo "Planning deployment..."
nomad job plan \
  -var="app_name=${APP_NAME}" \
  -var="image_tag=${IMAGE_TAG}" \
  "${SCRIPT_DIR}/nomad-job.hcl"

echo ""
read -p "Proceed with deployment? (y/N) " -n 1 -r
echo ""

if [[ ! $REPLY =~ ^[Yy]$ ]]; then
  echo "Deployment cancelled"
  exit 0
fi

# Deploy to Nomad
echo "Deploying to Nomad..."
nomad job run \
  -var="app_name=${APP_NAME}" \
  -var="image_tag=${IMAGE_TAG}" \
  "${SCRIPT_DIR}/nomad-job.hcl"

echo ""
echo "✅ Deployment initiated!"
echo ""
echo "Monitor deployment:"
echo "  nomad job status ${APP_NAME}"
echo "  nomad alloc logs -job ${APP_NAME} -f"
echo ""
echo "Application will be available at:"
echo "  https://${APP_NAME}.cloudya.net"
echo ""
echo "Check health:"
echo "  curl https://${APP_NAME}.cloudya.net/health"
echo "  curl https://${APP_NAME}.cloudya.net/ready"
echo ""
