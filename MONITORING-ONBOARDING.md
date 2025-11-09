# Monitoring Onboarding - Hello World Template

**Date Added**: 2025-11-09
**Status**: Template Ready
**Source**: Adapted from cloudya-docs monitoring implementation

## What Was Added

This template now includes a complete monitoring onboarding system following GitOps and IaC principles, adapted from the cloudya-docs implementation.

### Directory Structure

```
hello-world-nodejs/
├── monitoring/
│   ├── prometheus-rules.yml          # Alert definitions (10 alerts)
│   ├── alertmanager-receivers.yml    # Notification routing config
│   └── README.md                       # Quick reference guide
├── scripts/
│   ├── init-infra.sh                  # Initialize 1Password items (idempotent)
│   ├── sync-credentials.sh            # Sync 1Password → Vault
│   └── credential-sync-config.json    # Credential sync mappings
└── MONITORING-ONBOARDING.md           # This file
```

## Files Created

### 1. Monitoring Configuration (monitoring/)

#### prometheus-rules.yml
**10 Production-Ready Alerts** across 3 groups:
- **API Alerts (3)**: HighAPIErrorRate, CriticalAPIErrorRate, SlowAPIResponse
- **Database Alerts (3)**: DatabaseDown, HighDatabaseConnections, DatabaseDiskSpaceLow
- **Infrastructure Alerts (5)**: ServiceDown, HighMemoryUsage, HighCPUUsage, DiskSpaceLow, CertificateExpiringSoon

**Note**: Removed RAG and LLM-specific alerts from original cloudya-docs implementation.

#### alertmanager-receivers.yml
**2 Receiver Configurations**:
- `hello-world-default`: Team notifications (Telegram + Email)
- `hello-world-critical`: Oncall notifications (separate Telegram channel + Email)

**Features**:
- Severity-based routing (critical → oncall, warning/info → team)
- Component-based routing (database always critical)
- HTML email templates
- Secret injection via Vault

#### README.md
Quick reference for:
- Setup workflow (4 steps)
- Telegram bot configuration
- Vault secret paths
- Testing commands

### 2. Scripts (scripts/)

#### init-infra.sh
**Purpose**: Initialize empty 1Password items for manual credential entry
**Features**:
- ✅ Idempotent (safe to run multiple times)
- ✅ Never overwrites existing credentials
- ✅ Extensible subcommand architecture

**Creates 2 1Password Items**:
1. `Hello World - Monitoring`: AlertManager credentials
   - Telegram Bot Token (password)
   - Telegram Chat ID (Default) (text)
   - Telegram Chat ID (Critical) (text)
   - SMTP Password (password)
   - PagerDuty Service Key (password)

2. `Hello World - Grafana Service Account`: CI/CD dashboard access
   - Service Account Token (password) - infrastructure creates this
   - Folder UID (text)
   - Folder Name (text)

**Usage**:
```bash
./scripts/init-infra.sh monitoring
```

#### sync-credentials.sh
**Purpose**: Sync credentials from 1Password to Vault
**Authentication**: Uses AppRole from 1Password
**Dry Run Support**: Test before actual sync

**Usage**:
```bash
# Dry run (preview changes)
./scripts/sync-credentials.sh --dry-run

# Actual sync
./scripts/sync-credentials.sh
```

#### credential-sync-config.json
**Purpose**: Map 1Password items to Vault paths
**Configuration**:
- Vault address: `https://vault.example.com`
- AppRole item: `Vault AppRole - ansible-provisioner`
- 1Password vault: `YourOrganization`

**Credentials Synced**:
1. Monitoring → `secret/apps/hello-world/monitoring/alertmanager`
2. Grafana → `secret/apps/hello-world/grafana`

## Setup Workflow

### Step 1: Customize Configuration

Replace placeholders in all files:
- `hello-world` → Your actual app name
- `example.com` → Your actual domain
- `YourOrganization` → Your 1Password vault name
- `https://vault.example.com` → Your Vault address

Files to update:
- `monitoring/prometheus-rules.yml`
- `monitoring/alertmanager-receivers.yml`
- `scripts/init-infra.sh`
- `scripts/credential-sync-config.json`

### Step 2: Initialize 1Password Items

```bash
# Authenticate to 1Password CLI
eval $(op signin)

# Create empty 1Password items
./scripts/init-infra.sh monitoring
```

### Step 3: Fill Credentials

**Telegram Bot Setup**:
1. Create bot via @BotFather: `/newbot`
2. Get bot token: `123456789:ABC...`
3. Get chat IDs:
   ```bash
   curl https://api.telegram.org/bot<TOKEN>/getUpdates
   ```
4. Add bot to channels

**Fill 1Password Items**:
```bash
# Edit monitoring credentials
op item edit "Hello World - Monitoring" --vault YourOrganization

# Required fields:
# - Telegram Bot Token
# - Telegram Chat ID (Default)
# - Telegram Chat ID (Critical)
# - SMTP Password
# - PagerDuty Service Key (optional)
```

### Step 4: Sync to Vault

```bash
# Dry run first
./scripts/sync-credentials.sh --dry-run

# Actual sync
./scripts/sync-credentials.sh
```

### Step 5: Deploy via Git

```bash
git add monitoring/ scripts/
git commit -m "Add monitoring onboarding configuration"
git push
```

Infrastructure automation will:
1. Merge alert rules with Prometheus
2. Inject secrets into AlertManager config
3. Create Grafana service account
4. Deploy monitoring stack

## Customization

### Add Custom Alert

Edit `monitoring/prometheus-rules.yml`:

```yaml
- alert: YourCustomAlert
  expr: your_metric > threshold
  for: 5m
  labels:
    app: hello-world
    component: your-component
    severity: warning  # or critical, info
  annotations:
    summary: "Brief description"
    description: "Detailed description with {{ $value }}"
```

### Update Notification Routing

Edit `monitoring/alertmanager-receivers.yml`:

```yaml
routes:
  - match:
      component: your-component
    receiver: hello-world-critical
    repeat_interval: 1h
```

### Rotate Credentials

```bash
# 1. Update in 1Password
op item edit "Hello World - Monitoring" --vault YourOrganization

# 2. Sync to Vault
./scripts/sync-credentials.sh

# 3. Infrastructure picks up on next deployment
```

## Differences from Cloudya-Docs

**Removed**:
- ✂️ LLM-specific alerts (LLMAPIFailureRate)
- ✂️ RAG-specific alerts (RAGVectorDBDown, HighRAGLatency)
- ✂️ LLM token credential sync (removed from credential-sync-config.json)
- ✂️ LLM-specific 1Password items

**Kept**:
- ✅ All API, Database, and Infrastructure alerts
- ✅ AlertManager routing and receivers
- ✅ Idempotent initialization script
- ✅ 1Password → Vault sync workflow
- ✅ Grafana service account automation

**Changes**:
- App name: `cloudya-docs` → `hello-world`
- Organization: `Cloudya` → `YourOrganization`
- Domains: `cloudya.net` → `example.com`
- Total alerts: 17 → 10 (removed 7 RAG/LLM alerts)

## Architecture

```mermaid
graph LR
    A[1Password Items] -->|sync-credentials.sh| B[Vault Secrets]
    C[prometheus-rules.yml] -->|Git Push| D[Infrastructure]
    E[alertmanager-receivers.yml] -->|Git Push| D
    B -->|Secret Injection| F[AlertManager Config]
    C -->|Merge| G[Prometheus Config]
    E -->|Merge| F
    G -->|Monitor| H[Application]
    H -->|Metrics| G
    G -->|Alerts| F
    F -->|Notify| I[Telegram/Email]

    style A fill:#4CAF50
    style B fill:#FF9800
    style I fill:#2196F3
```

## Vault Paths

All secrets stored in Vault:

```
secret/apps/hello-world/
├── monitoring/
│   └── alertmanager/
│       ├── telegram_bot_token
│       ├── telegram_chat_id_default
│       ├── telegram_chat_id_critical
│       ├── smtp_password
│       └── pagerduty_service_key
└── grafana/
    ├── service_account_token  # Infrastructure creates this
    ├── folder_uid
    └── folder_name
```

## Next Steps

1. **Customize placeholders** in all configuration files
2. **Set up 1Password CLI** and authenticate
3. **Run initialization** script to create items
4. **Fill credentials** in 1Password
5. **Sync to Vault** using sync script
6. **Commit and push** to trigger deployment
7. **Verify** alerts in Prometheus/AlertManager
8. **Test notifications** in Telegram/Email

## Testing

### Validate Configuration Files

```bash
# Validate Prometheus rules (requires promtool)
promtool check rules monitoring/prometheus-rules.yml

# Validate AlertManager config (requires amtool)
amtool check-config monitoring/alertmanager-receivers.yml
```

### Test Credential Sync

```bash
# Dry run to preview changes
./scripts/sync-credentials.sh --dry-run

# Check Vault secrets (requires vault CLI and permissions)
vault kv get secret/apps/hello-world/monitoring/alertmanager
vault kv get secret/apps/hello-world/grafana
```

## Troubleshooting

### Init Script Fails

```bash
# Check 1Password authentication
op account list

# Re-authenticate if needed
eval $(op signin)
```

### Credential Sync Fails

```bash
# Check AppRole credentials exist in 1Password
op item get "Vault AppRole - ansible-provisioner" --vault YourOrganization

# Verify Vault connectivity
vault status
```

### Alerts Not Firing

```bash
# Validate PromQL syntax
promtool check rules monitoring/prometheus-rules.yml

# Check metrics exist in Prometheus
# Visit: https://prometheus.example.com
```

## Related Documentation

- Original implementation: `/Users/mlautenschlager/cloudya/docs-website/docs/Operations/Monitoring-Onboarding-Guide.md`
- Status tracking: `/Users/mlautenschlager/cloudya/docs-website/status/MONITORING-ONBOARDING-IMPLEMENTATION.md`

## Support

For questions or issues:
1. Review `monitoring/README.md` for quick reference
2. Check Prometheus/AlertManager UIs for debugging
3. Consult infrastructure team for Vault/deployment issues

---

**Template Version**: 1.0.0
**Last Updated**: 2025-11-09
**Source**: Cloudya Docs monitoring implementation (LLM components removed)
