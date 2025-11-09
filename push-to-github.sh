#!/bin/bash
# Push hello-world-nodejs repository to GitHub
# Requires: GITHUB_TOKEN_RENDERMANI environment variable with valid GitHub PAT

set -e

echo "==================================================================="
echo "🚀 Push hello-world-nodejs to GitHub"
echo "==================================================================="

# Check if token is set
if [ -z "$GITHUB_TOKEN_RENDERMANI" ]; then
  echo "❌ ERROR: GITHUB_TOKEN_RENDERMANI environment variable not set"
  echo ""
  echo "Generate a GitHub PAT with 'repo' scope at:"
  echo "https://github.com/settings/tokens/new"
  echo ""
  echo "Then run:"
  echo "  export GITHUB_TOKEN_RENDERMANI='ghp_YOUR_TOKEN_HERE'"
  echo "  $0"
  exit 1
fi

# Verify token is valid
echo "🔍 Verifying GitHub token..."
GITHUB_USER=$(curl -s -H "Authorization: token ${GITHUB_TOKEN_RENDERMANI}" \
  https://api.github.com/user | jq -r '.login // empty')

if [ -z "$GITHUB_USER" ]; then
  echo "❌ ERROR: Invalid GitHub token (API returned 'Bad credentials')"
  echo ""
  echo "Generate a new GitHub PAT with 'repo' scope at:"
  echo "https://github.com/settings/tokens/new"
  exit 1
fi

echo "✅ Token valid for user: $GITHUB_USER"
echo ""

# Configure remote with token
echo "🔧 Configuring remote..."
cd /tmp/hello-world-nodejs
git remote set-url origin "https://x-access-token:${GITHUB_TOKEN_RENDERMANI}@github.com/rendermani/hello-world-nodejs.git"

# Show what will be pushed
echo "📦 Repository status:"
echo "  Location: /tmp/hello-world-nodejs"
echo "  Branch: $(git branch --show-current)"
echo "  Commit: $(git log -1 --oneline)"
echo "  Files: $(git ls-files | wc -l) files"
echo ""

# Push to GitHub
echo "⬆️  Pushing to GitHub..."
GIT_TERMINAL_PROMPT=0 git push -u origin main

if [ $? -eq 0 ]; then
  echo ""
  echo "==================================================================="
  echo "✅ SUCCESS: Repository pushed to GitHub"
  echo "==================================================================="
  echo ""
  echo "🔗 Repository: https://github.com/rendermani/hello-world-nodejs"
  echo "📋 Next steps:"
  echo "  1. Configure GitHub Actions secrets:"
  echo "     https://github.com/rendermani/hello-world-nodejs/settings/secrets/actions"
  echo ""
  echo "     Add two secrets:"
  echo "     - NOMAD_ADDR: https://nomad.cloudya.net"
  echo "     - NOMAD_TOKEN: 797c57a3-ba17-7c6b-74d2-20a5c838f1a3"
  echo ""
  echo "  2. Trigger deployment:"
  echo "     - Push to main branch will auto-deploy"
  echo "     - Or manually trigger at: https://github.com/rendermani/hello-world-nodejs/actions"
  echo ""
  echo "  3. Verify deployment:"
  echo "     - Nomad: nomad job status hello-world-nodejs"
  echo "     - Endpoint: curl https://hello.cloudya.net"
  echo "     - Jaeger: https://jaeger.cloudya.net (service: hello-world)"
  echo "==================================================================="
else
  echo "❌ ERROR: Push failed"
  exit 1
fi
