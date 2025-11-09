#!/bin/bash
# ==============================================================================
# YourOrganization Docs - Credential Sync from 1Password to Vault
# ==============================================================================
# Syncs LLM API tokens and Grafana credentials from 1Password to HashiCorp Vault
# Uses AppRole authentication (NOT admin token) for secure Vault access
#
# Usage:
#   ./scripts/sync-credentials.sh           # Perform sync
#   ./scripts/sync-credentials.sh --dry-run # Preview without writing
#
# Prerequisites:
#   - 1Password CLI installed and authenticated (op signin)
#   - HashiCorp Vault CLI installed
#   - Config file: scripts/credential-sync-config.json
#   - AppRole credentials in 1Password (YourOrganization vault)
#
# Architecture:
#   1Password CLI → AppRole credentials → Vault token → Sync credentials
# ==============================================================================

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/credential-sync-config.json"
DRY_RUN=false

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        *)
            echo -e "${RED}Unknown option: $1${NC}"
            echo "Usage: $0 [--dry-run]"
            exit 1
            ;;
    esac
done

# Check dependencies
echo -e "${BLUE}Checking dependencies...${NC}"
command -v op >/dev/null 2>&1 || { echo -e "${RED}Error: 1Password CLI (op) not found${NC}"; exit 1; }
command -v vault >/dev/null 2>&1 || { echo -e "${RED}Error: Vault CLI not found${NC}"; exit 1; }
command -v jq >/dev/null 2>&1 || { echo -e "${RED}Error: jq not found${NC}"; exit 1; }

# Check config file
if [[ ! -f "$CONFIG_FILE" ]]; then
    echo -e "${RED}Error: Config file not found: $CONFIG_FILE${NC}"
    exit 1
fi

# ==============================================================================
# PHASE 1: 1Password Authentication
# ==============================================================================

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Phase 1: 1Password Authentication${NC}"
echo -e "${BLUE}========================================${NC}"

# Unset OP_CONNECT variables to force CLI mode (as per infrastructure pattern)
unset OP_CONNECT_HOST OP_CONNECT_TOKEN

# Verify 1Password CLI authentication
echo -n "Checking 1Password authentication ... "
if op account list --format json >/dev/null 2>&1; then
    echo -e "${GREEN}✓${NC}"
else
    echo -e "${RED}✗${NC}"
    echo -e "${RED}Error: Not authenticated to 1Password${NC}"
    echo "Run: eval \$(op signin)"
    exit 1
fi

# ==============================================================================
# PHASE 2: Vault AppRole Authentication
# ==============================================================================

echo -e "\n${BLUE}========================================${NC}"
echo -e "${BLUE}Phase 2: Vault AppRole Authentication${NC}"
echo -e "${BLUE}========================================${NC}"

# Read config
VAULT_ADDR=$(jq -r '.vault.address // "https://vault.example.com"' "$CONFIG_FILE")
OP_VAULT=$(jq -r '.onepassword.vault // "YourOrganization"' "$CONFIG_FILE")
APPROLE_ITEM=$(jq -r '.vault.approle.item // "YourOrganization Vault AppRole - ansible-provisioner"' "$CONFIG_FILE")

echo "Vault: $VAULT_ADDR"
echo "1Password Vault: $OP_VAULT"
echo "AppRole Item: $APPROLE_ITEM"

# Fetch AppRole credentials from 1Password
echo -n "Fetching AppRole credentials from 1Password ... "
APPROLE_JSON=$(op item get "$APPROLE_ITEM" --vault "$OP_VAULT" --format json 2>/dev/null)
if [[ $? -ne 0 ]]; then
    echo -e "${RED}✗${NC}"
    echo -e "${RED}Error: Failed to fetch AppRole credentials${NC}"
    echo "Item: $APPROLE_ITEM"
    echo "Vault: $OP_VAULT"
    exit 1
fi
echo -e "${GREEN}✓${NC}"

# Parse role_id and secret_id
ROLE_ID=$(echo "$APPROLE_JSON" | jq -r '.fields[] | select(.label == "role_id" or .label == "Role ID" or .label == "roleId") | .value' | head -1)
SECRET_ID=$(echo "$APPROLE_JSON" | jq -r '.fields[] | select(.label == "secret_id" or .label == "Secret ID" or .label == "secretId") | .value' | head -1)

if [[ -z "$ROLE_ID" ]] || [[ -z "$SECRET_ID" ]]; then
    echo -e "${RED}Error: Failed to parse AppRole credentials${NC}"
    echo "role_id found: ${ROLE_ID:+yes}"
    echo "secret_id found: ${SECRET_ID:+yes}"
    exit 1
fi

# Authenticate to Vault using AppRole
echo -n "Authenticating to Vault with AppRole ... "
VAULT_TOKEN_JSON=$(curl -s --fail \
    -X POST \
    "$VAULT_ADDR/v1/auth/approle/login" \
    -d "{\"role_id\":\"$ROLE_ID\",\"secret_id\":\"$SECRET_ID\"}" \
    2>/dev/null)

if [[ $? -ne 0 ]]; then
    echo -e "${RED}✗${NC}"
    echo -e "${RED}Error: Failed to authenticate to Vault${NC}"
    exit 1
fi

VAULT_TOKEN=$(echo "$VAULT_TOKEN_JSON" | jq -r '.auth.client_token // empty')
if [[ -z "$VAULT_TOKEN" ]]; then
    echo -e "${RED}✗${NC}"
    echo -e "${RED}Error: No token received from Vault${NC}"
    exit 1
fi

echo -e "${GREEN}✓${NC}"
export VAULT_ADDR
export VAULT_TOKEN

# Verify Vault token works
echo -n "Verifying Vault token ... "
if vault token lookup >/dev/null 2>&1; then
    echo -e "${GREEN}✓${NC}"
else
    echo -e "${RED}✗${NC}"
    echo -e "${RED}Error: Vault token is invalid${NC}"
    exit 1
fi

# ==============================================================================
# PHASE 3: Sync Credentials
# ==============================================================================

echo -e "\n${BLUE}========================================${NC}"
echo -e "${BLUE}Phase 3: Sync Credentials${NC}"
echo -e "${BLUE}========================================${NC}"
if [[ "$DRY_RUN" == "true" ]]; then
    echo -e "${YELLOW}DRY RUN MODE - No changes will be made${NC}"
fi
echo ""

# Track statistics
TOTAL=0
SUCCESS=0
FAILED=0
SKIPPED=0
FAILED_ITEMS=()

# Read credentials from config
# Use process substitution to avoid subshell (preserves counter variables)
while read -r cred; do
    TOTAL=$((TOTAL + 1))

    # Extract configuration
    OP_ITEM=$(echo "$cred" | jq -r '.onepassword_item')
    VAULT_PATH=$(echo "$cred" | jq -r '.vault_path')
    CRED_DRY_RUN=$(echo "$cred" | jq -r '.dry_run // false')
    DESCRIPTION=$(echo "$cred" | jq -r '.description // "No description"')

    echo -e "${YELLOW}Processing: $DESCRIPTION${NC}"
    echo "  1Password: $OP_VAULT / $OP_ITEM"
    echo "  Vault: $VAULT_PATH"

    # Build vault data from 1Password fields
    VAULT_DATA="{"
    FIRST=true
    FETCH_FAILED=false

    # Get field mappings
    FIELDS=$(echo "$cred" | jq -r '.fields | to_entries[] | "\(.key)=\(.value)"')

    while IFS='=' read -r VAULT_KEY OP_FIELD; do
        echo -n "  Fetching field: $VAULT_KEY ... "

        # Use op read for cleaner access
        VALUE=$(op read "op://$OP_VAULT/$OP_ITEM/$OP_FIELD" 2>/dev/null || echo "")

        if [[ -n "$VALUE" ]]; then
            echo -e "${GREEN}✓${NC}"

            # Build JSON data (escape quotes in value, without trailing newline)
            VALUE_ESCAPED=$(printf '%s' "$VALUE" | jq -Rs '.')
            if [[ "$FIRST" == "true" ]]; then
                VAULT_DATA="$VAULT_DATA\"$VAULT_KEY\":$VALUE_ESCAPED"
                FIRST=false
            else
                VAULT_DATA="$VAULT_DATA,\"$VAULT_KEY\":$VALUE_ESCAPED"
            fi
        else
            echo -e "${RED}✗ (field not found)${NC}"
            FETCH_FAILED=true
            break
        fi
    done <<< "$FIELDS"

    if [[ "$FETCH_FAILED" == "true" ]]; then
        FAILED=$((FAILED + 1))
        FAILED_ITEMS+=("$DESCRIPTION")
        echo ""
        continue
    fi

    VAULT_DATA="$VAULT_DATA}"

    # Write to Vault
    if [[ "$DRY_RUN" == "true" ]] || [[ "$CRED_DRY_RUN" == "true" ]]; then
        echo -e "  ${YELLOW}DRY RUN - Would write to Vault:${NC}"
        echo "$VAULT_DATA" | jq '.'
        SKIPPED=$((SKIPPED + 1))
    else
        echo -n "  Writing to Vault ... "
        if echo "$VAULT_DATA" | vault kv put "$VAULT_PATH" - >/dev/null 2>&1; then
            echo -e "${GREEN}✓${NC}"
            SUCCESS=$((SUCCESS + 1))
        else
            echo -e "${RED}✗ (Vault write failed)${NC}"
            FAILED=$((FAILED + 1))
            FAILED_ITEMS+=("$DESCRIPTION")
        fi
    fi

    echo ""
done < <(jq -c '.credentials[]' "$CONFIG_FILE")

# ==============================================================================
# Summary
# ==============================================================================

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Sync Complete${NC}"
echo -e "${BLUE}========================================${NC}"
echo "Total: $TOTAL credentials"
echo -e "${GREEN}Success: $SUCCESS${NC}"
echo -e "${RED}Failed: $FAILED${NC}"
echo -e "${YELLOW}Skipped (dry-run): $SKIPPED${NC}"

if [[ ${#FAILED_ITEMS[@]} -gt 0 ]]; then
    echo ""
    echo -e "${RED}Failed items:${NC}"
    for item in "${FAILED_ITEMS[@]}"; do
        echo "  - $item"
    done
fi

echo ""

if [[ $FAILED -gt 0 ]]; then
    exit 1
fi

echo -e "${GREEN}All credentials synced successfully!${NC}"
