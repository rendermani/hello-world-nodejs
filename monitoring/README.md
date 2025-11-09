# Hello World - Monitoring Configuration

App-owned monitoring configs deployed to infrastructure via GitOps.

## Files

- **prometheus-rules.yml**: Alert definitions (when alerts fire)
- **alertmanager-receivers.yml**: Notification config (where alerts go)

## Setup Workflow

### 1. Initialize 1Password Items (One-Time)
```bash
# Create empty 1Password items for monitoring credentials
./scripts/init-infra.sh monitoring
```

This creates:
- **Hello World - Monitoring**: AlertManager credentials
- **Hello World - Grafana Service Account**: Grafana API token (populated by infrastructure)

The script is idempotent - safe to run multiple times without overwriting existing credentials.

### 2. Populate Credentials Manually

Fill in monitoring credentials in 1Password:
```bash
# Edit monitoring credentials
op item edit "Hello World - Monitoring" --vault YourOrganization

# Required fields:
# - Telegram Bot Token (create via @BotFather)
# - Telegram Chat ID (Default) (get from bot)
# - Telegram Chat ID (Critical) (get from bot)
# - SMTP Password (from email provider)
# - PagerDuty Service Key (optional)
```

### 3. Sync to Vault
```bash
# Dry run first
npm run sync:credentials:dry-run

# Actual sync
npm run sync:credentials
```

### 4. Deploy via Infrastructure
Infrastructure automation will:
- Create Grafana service account
- Store service account token in Vault
- Merge app alert rules with infrastructure Prometheus
- Inject secrets into AlertManager config
- Deploy monitoring configuration

## Quick Reference

### Alert Severity
- `critical`: Immediate action, 30min repeat
- `warning`: Degraded perf, 3-6h repeat
- `info`: FYI only, 24h repeat

### Secrets (in Vault)

**Monitoring Credentials** (app-managed):
```
secret/apps/hello-world/monitoring/alertmanager/
  ├── telegram_bot_token
  ├── telegram_chat_id_default
  ├── telegram_chat_id_critical
  ├── smtp_password
  └── pagerduty_service_key
```

**Grafana Service Account** (infrastructure-created):
```
secret/apps/hello-world/grafana/
  ├── service_account_token
  ├── folder_uid
  └── folder_name
```

### Testing
```bash
# Validate alert rules
promtool check rules monitoring/prometheus-rules.yml

# Validate AlertManager config
amtool check-config monitoring/alertmanager-receivers.yml

# Test credential sync
npm run sync:credentials:dry-run
```

## Telegram Bot Setup

1. Create bot with @BotFather:
   ```
   /newbot
   Bot Name: Hello World Alerts
   Username: cloudya_docs_alerts_bot
   ```

2. Get bot token (save to 1Password: "Telegram Bot Token")

3. Get chat ID:
   ```bash
   # Start conversation with bot, then:
   curl https://api.telegram.org/bot<TOKEN>/getUpdates
   ```

4. Save chat IDs to 1Password:
   - Default channel: "Telegram Chat ID (Default)"
   - Critical channel: "Telegram Chat ID (Critical)"

## Maintenance

### Update Alert Rules
1. Edit `monitoring/prometheus-rules.yml`
2. Commit and push
3. Infrastructure automation deploys changes

### Update Notification Routing
1. Edit `monitoring/alertmanager-receivers.yml`
2. Commit and push
3. Infrastructure automation deploys changes

### Update Secrets
1. Edit in 1Password
2. Run: `npm run sync:credentials`
3. Infrastructure picks up changes on next deployment

See individual files for detailed documentation.
