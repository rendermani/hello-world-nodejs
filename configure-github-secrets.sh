#!/bin/bash
# Configure GitHub Actions secrets for hello-world-nodejs
# Requires: GITHUB_TOKEN_RENDERMANI environment variable with valid GitHub PAT

set -e

REPO_OWNER="rendermani"
REPO_NAME="hello-world-nodejs"
REPO_FULL="${REPO_OWNER}/${REPO_NAME}"

echo "==================================================================="
echo "🔐 Configure GitHub Actions Secrets"
echo "==================================================================="

# Check if token is set
if [ -z "$GITHUB_TOKEN_RENDERMANI" ]; then
  echo "❌ ERROR: GITHUB_TOKEN_RENDERMANI environment variable not set"
  echo ""
  echo "Set the token and try again:"
  echo "  export GITHUB_TOKEN_RENDERMANI='ghp_YOUR_TOKEN_HERE'"
  echo "  $0"
  exit 1
fi

# Verify token is valid
echo "🔍 Verifying GitHub token..."
GITHUB_USER=$(curl -s -H "Authorization: token ${GITHUB_TOKEN_RENDERMANI}" \
  https://api.github.com/user | jq -r '.login // empty')

if [ -z "$GITHUB_USER" ]; then
  echo "❌ ERROR: Invalid GitHub token"
  exit 1
fi

echo "✅ Token valid for user: $GITHUB_USER"
echo ""

# Check if repository exists
echo "🔍 Checking if repository exists..."
REPO_EXISTS=$(curl -s -H "Authorization: token ${GITHUB_TOKEN_RENDERMANI}" \
  "https://api.github.com/repos/${REPO_FULL}" | jq -r '.id // empty')

if [ -z "$REPO_EXISTS" ]; then
  echo "❌ ERROR: Repository ${REPO_FULL} not found"
  echo ""
  echo "Make sure you've pushed the repository first:"
  echo "  cd /tmp/hello-world-nodejs"
  echo "  ./push-to-github.sh"
  exit 1
fi

echo "✅ Repository exists: https://github.com/${REPO_FULL}"
echo ""

# Get repository public key for encrypting secrets
echo "🔑 Getting repository public key..."
PUBLIC_KEY_JSON=$(curl -s -H "Authorization: token ${GITHUB_TOKEN_RENDERMANI}" \
  "https://api.github.com/repos/${REPO_FULL}/actions/secrets/public-key")

PUBLIC_KEY=$(echo "$PUBLIC_KEY_JSON" | jq -r '.key')
KEY_ID=$(echo "$PUBLIC_KEY_JSON" | jq -r '.key_id')

if [ -z "$PUBLIC_KEY" ] || [ "$PUBLIC_KEY" == "null" ]; then
  echo "❌ ERROR: Could not get repository public key"
  exit 1
fi

echo "✅ Got public key (ID: $KEY_ID)"
echo ""

# Function to encrypt and upload secret
upload_secret() {
  local SECRET_NAME=$1
  local SECRET_VALUE=$2

  echo "📤 Uploading secret: $SECRET_NAME"

  # Encrypt secret using Python (requires pynacl)
  ENCRYPTED_VALUE=$(python3 -c "
import base64
from nacl import encoding, public

def encrypt_secret(public_key: str, secret_value: str) -> str:
    public_key_bytes = base64.b64decode(public_key)
    public_key_obj = public.PublicKey(public_key_bytes)
    sealed_box = public.SealedBox(public_key_obj)
    encrypted = sealed_box.encrypt(secret_value.encode('utf-8'))
    return base64.b64encode(encrypted).decode('utf-8')

print(encrypt_secret('$PUBLIC_KEY', '$SECRET_VALUE'))
" 2>/dev/null)

  if [ -z "$ENCRYPTED_VALUE" ]; then
    echo "⚠️  Could not encrypt secret (pynacl not installed?)"
    echo "   Install: pip3 install pynacl"
    echo ""
    echo "   Alternative: Configure secrets manually at:"
    echo "   https://github.com/${REPO_FULL}/settings/secrets/actions"
    return 1
  fi

  # Upload encrypted secret
  RESPONSE=$(curl -s -X PUT \
    -H "Authorization: token ${GITHUB_TOKEN_RENDERMANI}" \
    -H "Accept: application/vnd.github.v3+json" \
    "https://api.github.com/repos/${REPO_FULL}/actions/secrets/${SECRET_NAME}" \
    -d "{\"encrypted_value\":\"${ENCRYPTED_VALUE}\",\"key_id\":\"${KEY_ID}\"}")

  if echo "$RESPONSE" | jq -e '.message' >/dev/null 2>&1; then
    echo "❌ Failed: $(echo "$RESPONSE" | jq -r '.message')"
    return 1
  else
    echo "✅ Secret uploaded successfully"
    return 0
  fi
}

# Upload secrets
echo "📝 Uploading secrets..."
echo ""

# NOMAD_ADDR
upload_secret "NOMAD_ADDR" "https://nomad.cloudya.net" || MANUAL_CONFIG=true

echo ""

# NOMAD_TOKEN
upload_secret "NOMAD_TOKEN" "797c57a3-ba17-7c6b-74d2-20a5c838f1a3" || MANUAL_CONFIG=true

echo ""

if [ "$MANUAL_CONFIG" == "true" ]; then
  echo "==================================================================="
  echo "⚠️  MANUAL CONFIGURATION REQUIRED"
  echo "==================================================================="
  echo ""
  echo "Some secrets could not be uploaded automatically."
  echo "Please configure them manually at:"
  echo ""
  echo "  https://github.com/${REPO_FULL}/settings/secrets/actions"
  echo ""
  echo "Add these secrets:"
  echo ""
  echo "  Name: NOMAD_ADDR"
  echo "  Value: https://nomad.cloudya.net"
  echo ""
  echo "  Name: NOMAD_TOKEN"
  echo "  Value: 797c57a3-ba17-7c6b-74d2-20a5c838f1a3"
  echo ""
  echo "==================================================================="
else
  echo "==================================================================="
  echo "✅ SUCCESS: Secrets configured"
  echo "==================================================================="
  echo ""
  echo "📋 Next steps:"
  echo ""
  echo "  1. Verify secrets at:"
  echo "     https://github.com/${REPO_FULL}/settings/secrets/actions"
  echo ""
  echo "  2. Trigger deployment:"
  echo "     - Push to main branch will auto-deploy"
  echo "     - Or manually: https://github.com/${REPO_FULL}/actions"
  echo ""
  echo "  3. Monitor workflow:"
  echo "     https://github.com/${REPO_FULL}/actions"
  echo ""
  echo "  4. Verify deployment (after ~3 minutes):"
  echo "     curl https://hello.cloudya.net"
  echo ""
  echo "==================================================================="
fi
