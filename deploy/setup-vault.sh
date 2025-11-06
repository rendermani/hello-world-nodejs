#!/bin/bash
#
# Setup Vault AppRole for Application
#
# This script calls the infrastructure Ansible playbook to create
# a Vault AppRole with the required policies for the application.
#
# Usage: ./setup-vault.sh [app-name]
#

set -e

APP_NAME="${1:-hello-world}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INFRA_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

echo "============================================"
echo "Setting up Vault AppRole for ${APP_NAME}"
echo "============================================"
echo ""

# Check if we're in the infrastructure repository
if [[ ! -f "${INFRA_ROOT}/ansible/ansible.cfg" ]]; then
  echo "❌ Error: Must be run from infrastructure repository"
  echo "   Expected ansible.cfg at: ${INFRA_ROOT}/ansible/ansible.cfg"
  exit 1
fi

# Check if playbook exists
PLAYBOOK="${INFRA_ROOT}/ansible/playbooks/production/vault/create-app-approle.yml"
if [[ ! -f "${PLAYBOOK}" ]]; then
  echo "❌ Error: Playbook not found: ${PLAYBOOK}"
  echo "   Please ensure the infrastructure repository is up to date"
  exit 1
fi

# Run Ansible playbook
echo "Running Ansible playbook..."
cd "${INFRA_ROOT}/ansible"

ansible-playbook -i inventories/production/hosts.yml \
  "${PLAYBOOK}" \
  -e "app_name=${APP_NAME}"

echo ""
echo "✅ Vault AppRole created successfully!"
echo ""
echo "Credentials are stored in 1Password:"
echo "  Item: Cloudya Vault AppRole - ${APP_NAME}"
echo "  Vault: Cloudya"
echo ""
echo "The following Vault policy was created:"
echo "  apps/${APP_NAME}-policy"
echo ""
echo "Next steps:"
echo "  1. Retrieve role_id and secret_id from 1Password"
echo "  2. Add to Vault: vault kv put secret/apps/${APP_NAME}/approle role_id=XXX secret_id=YYY"
echo "  3. Deploy application: ./deploy/deploy.sh"
echo ""
