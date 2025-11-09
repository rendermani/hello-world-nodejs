#!/bin/bash
# ==============================================================================
# Infrastructure Initialization Script
# ==============================================================================
# Multi-purpose script to initialize infrastructure-related 1Password items
#
# Usage:
#   ./scripts/init-infra.sh <command>
#
# Commands:
#   monitoring    Initialize monitoring credentials (AlertManager, Grafana)
#   all           Initialize all infrastructure components
#
# Prerequisites:
#   - 1Password CLI installed and authenticated (op signin)
#
# Features:
#   - Idempotent: Safe to run multiple times
#   - Preserves existing credentials
#   - Only creates missing fields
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
OP_VAULT="YourOrganization"

# ==============================================================================
# Helper Functions
# ==============================================================================

print_header() {
    echo ""
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}========================================${NC}"
}

print_success() {
    echo -e "${GREEN}✓${NC} $1"
}

print_error() {
    echo -e "${RED}✗${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}⚠️${NC}  $1"
}

print_info() {
    echo -e "${BLUE}ℹ${NC}  $1"
}

# Check if a 1Password item exists
item_exists() {
    local item_name="$1"
    op item get "$item_name" --vault "$OP_VAULT" >/dev/null 2>&1
}

# Check if a field exists in an item and is not empty
field_has_value() {
    local item_name="$1"
    local field_label="$2"
    local value
    value=$(op item get "$item_name" --vault "$OP_VAULT" --fields "$field_label" 2>/dev/null || echo "")
    [[ -n "$value" ]]
}

# Create or update a field in a 1Password item
# Only updates if field is empty or doesn't exist (idempotent)
ensure_field() {
    local item_name="$1"
    local field_label="$2"
    local field_type="$3"  # password, text, etc.

    if field_has_value "$item_name" "$field_label"; then
        print_info "Field '$field_label' already has a value (skipping)"
        return 0
    fi

    # Field is empty or doesn't exist, add it
    op item edit "$item_name" --vault "$OP_VAULT" "$field_label[$field_type]=" >/dev/null 2>&1
    print_success "Field '$field_label' created (empty)"
}

# ==============================================================================
# Monitoring Infrastructure Initialization
# ==============================================================================

init_monitoring() {
    print_header "Initialize Monitoring Infrastructure"
    print_info "Creates 1Password items for monitoring credentials"
    print_info "Idempotent: Safe to run multiple times"
    echo ""

    # -------------------------------------------------------------------------
    # Monitoring Credentials Item
    # -------------------------------------------------------------------------

    echo -e "${BLUE}Hello World - Monitoring${NC}"

    if item_exists "Hello World - Monitoring"; then
        print_info "Item already exists, ensuring all fields are present..."

        ensure_field "Hello World - Monitoring" "Telegram Bot Token" "password"
        ensure_field "Hello World - Monitoring" "Telegram Chat ID (Default)" "text"
        ensure_field "Hello World - Monitoring" "Telegram Chat ID (Critical)" "text"
        ensure_field "Hello World - Monitoring" "SMTP Password" "password"
        ensure_field "Hello World - Monitoring" "PagerDuty Service Key" "password"

    else
        print_info "Creating new item..."
        op item create \
            --category="Password" \
            --title="Hello World - Monitoring" \
            --vault="$OP_VAULT" \
            "Telegram Bot Token[password]=" \
            "Telegram Chat ID (Default)[text]=" \
            "Telegram Chat ID (Critical)[text]=" \
            "SMTP Password[password]=" \
            "PagerDuty Service Key[password]=" \
            >/dev/null 2>&1
        print_success "Item created with empty fields"
    fi

    # -------------------------------------------------------------------------
    # Grafana Service Account Item
    # -------------------------------------------------------------------------

    echo ""
    echo -e "${BLUE}Hello World - Grafana Service Account${NC}"

    if item_exists "Hello World - Grafana Service Account"; then
        print_info "Item already exists, ensuring all fields are present..."

        ensure_field "Hello World - Grafana Service Account" "Service Account Token" "password"
        ensure_field "Hello World - Grafana Service Account" "Folder UID" "text"
        ensure_field "Hello World - Grafana Service Account" "Folder Name" "text"

    else
        print_info "Creating new item..."
        op item create \
            --category="API Credential" \
            --title="Hello World - Grafana Service Account" \
            --vault="$OP_VAULT" \
            "Service Account Token[password]=" \
            "Folder UID[text]=" \
            "Folder Name[text]=" \
            >/dev/null 2>&1
        print_success "Item created with empty fields"
    fi

    # -------------------------------------------------------------------------
    # Summary
    # -------------------------------------------------------------------------

    echo ""
    print_header "Monitoring Initialization Complete"
    echo ""
    print_success "1Password items ready:"
    echo "   • Hello World - Monitoring"
    echo "   • Hello World - Grafana Service Account"
    echo ""
    print_info "Next Steps:"
    echo "   1. Fill in credentials in 1Password (empty fields only)"
    echo "   2. Run: npm run sync:credentials:dry-run"
    echo "   3. Run: npm run sync:credentials"
    echo ""
}

# ==============================================================================
# Initialize All Infrastructure Components
# ==============================================================================

init_all() {
    print_header "Initialize All Infrastructure Components"
    echo ""

    init_monitoring

    # Future components can be added here:
    # init_database
    # init_secrets
    # etc.

    echo ""
    print_header "All Infrastructure Initialization Complete"
    echo ""
}

# ==============================================================================
# Main Script Logic
# ==============================================================================

show_usage() {
    echo "Usage: $0 <command>"
    echo ""
    echo "Commands:"
    echo "  monitoring    Initialize monitoring credentials (AlertManager, Grafana)"
    echo "  all           Initialize all infrastructure components"
    echo ""
    echo "Example:"
    echo "  $0 monitoring"
    echo ""
}

# Check 1Password authentication
check_auth() {
    # Unset OP_CONNECT variables to force CLI mode
    unset OP_CONNECT_HOST OP_CONNECT_TOKEN

    if ! op account list --format json >/dev/null 2>&1; then
        print_error "Not authenticated to 1Password"
        echo "Run: eval \$(op signin)"
        exit 1
    fi
}

# Main entry point
main() {
    if [[ $# -eq 0 ]]; then
        show_usage
        exit 1
    fi

    local command="$1"

    print_header "Hello World - Infrastructure Initialization"
    echo ""

    # Check authentication first
    echo -n "Checking 1Password authentication ... "
    if check_auth; then
        print_success "Authenticated"
    fi

    # Execute command
    case "$command" in
        monitoring)
            init_monitoring
            ;;
        all)
            init_all
            ;;
        -h|--help|help)
            show_usage
            exit 0
            ;;
        *)
            print_error "Unknown command: $command"
            echo ""
            show_usage
            exit 1
            ;;
    esac
}

# Run main function
main "$@"
