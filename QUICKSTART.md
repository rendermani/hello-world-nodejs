# Quick Start Guide

## Current Status

🔴 **BLOCKED**: Repository ready but not yet pushed to GitHub due to invalid token.

## Repository Information

- **Location**: `/tmp/hello-world-nodejs/`
- **Remote**: `git@github.com:rendermani/hello-world-nodejs.git`
- **Commit**: `7d25266` - "Initial commit: Hello World Node.js with OpenTelemetry"
- **Files**: 84 files ready to push

## What's Ready

✅ Complete Node.js application with OpenTelemetry instrumentation
✅ Dockerfile with multi-stage build
✅ Nomad job definition (`nomad.hcl`)
✅ Unified GitHub Actions workflow (`.github/workflows/deploy.yml`)
✅ Vault integration (JWT workload identity)
✅ Private GHCR image authentication
✅ Health checks and readiness probes
✅ Comprehensive documentation

## Next Steps

### Step 1: Push Repository (REQUIRED)

Generate a GitHub Personal Access Token at:
https://github.com/settings/tokens/new

**Required scopes:**
- `repo` (full repository access)

Then run:

```bash
# Set the token
export GITHUB_TOKEN="ghp_YOUR_NEW_TOKEN_HERE"

# Push using helper script
cd /tmp/hello-world-nodejs
./push-to-github.sh
```

**Alternative manual push:**

```bash
cd /tmp/hello-world-nodejs
git remote set-url origin https://x-access-token:${GITHUB_TOKEN_RENDERMANI}@github.com/rendermani/hello-world-nodejs.git
git push -u origin main
```

### Step 2: Configure GitHub Secrets

**Automated (recommended):**

```bash
# Requires: pip3 install pynacl
export GITHUB_TOKEN="ghp_YOUR_TOKEN_HERE"
cd /tmp/hello-world-nodejs
./configure-github-secrets.sh
```

**Manual configuration:**

1. Navigate to: https://github.com/rendermani/hello-world-nodejs/settings/secrets/actions

2. Add two secrets:
   - Name: `NOMAD_ADDR`, Value: `https://nomad.cloudya.net`
   - Name: `NOMAD_TOKEN`, Value: `797c57a3-ba17-7c6b-74d2-20a5c838f1a3`

### Step 3: Trigger Deployment

**Automatic:**
- Push to `main` branch triggers deployment automatically

**Manual:**
1. Navigate to: https://github.com/rendermani/hello-world-nodejs/actions
2. Select "Build and Deploy" workflow
3. Click "Run workflow" → Select `main` branch → Click "Run workflow"

**Expected workflow duration:** 2-3 minutes

### Step 4: Verify Deployment

**Check Nomad job status:**

```bash
export NOMAD_ADDR="https://nomad.cloudya.net"
export NOMAD_TOKEN="797c57a3-ba17-7c6b-74d2-20a5c838f1a3"
export NOMAD_SKIP_VERIFY=1

nomad job status hello-world-nodejs
```

**Test application endpoints:**

```bash
# Main endpoint
curl https://hello.cloudya.net
# Expected: "Hello from Cloudya with OpenTelemetry!"

# Health check
curl https://hello.cloudya.net/health
# Expected: {"status":"healthy"}

# Readiness check
curl https://hello.cloudya.net/ready
# Expected: {"ready":true}

# Prometheus metrics
curl https://hello.cloudya.net/metrics
# Expected: Prometheus format metrics

# Tracing status
curl https://hello.cloudya.net/traces
# Expected: {"tracing":{"enabled":true,...}}

# Vault integration
curl https://hello.cloudya.net/vault
# Expected: {"vault":{"connected":true,...}}
```

**Check traces in Jaeger:**

1. Navigate to: https://jaeger.cloudya.net
2. Service dropdown: Select "hello-world"
3. Click "Find Traces"
4. Should see HTTP requests, Vault operations, and application logic spans

## Architecture Overview

```
┌─────────────────────────────────────┐
│ Developer: git push origin main     │
└─────────────────────────────────────┘
                ↓
┌─────────────────────────────────────┐
│ GitHub Actions: Build & Deploy      │
│  - Build Docker image               │
│  - Push to GHCR (private)           │
│  - Deploy to Nomad                  │
└─────────────────────────────────────┘
                ↓
┌─────────────────────────────────────┐
│ Nomad: hello-world-nodejs Job       │
│  - Vault JWT authentication         │
│  - Pull GHCR credentials from Vault │
│  - Pull private Docker image        │
│  - Start container                  │
└─────────────────────────────────────┘
                ↓
┌─────────────────────────────────────┐
│ Running: https://hello.cloudya.net  │
│  - Consul service registration      │
│  - Traefik routing with TLS         │
│  - Prometheus metrics collection    │
│  - Loki log aggregation             │
│  - Jaeger trace collection          │
└─────────────────────────────────────┘
```

## Vault Configuration

**Policy**: `hello-world-policy`

Grants access to:
- `secret/data/apps/hello-world` (application secrets)
- `secret/data/apps/hello-world/config` (application config)
- `secret/data/registry/ghcr` (GHCR credentials for image pulls)

**JWT Role**: `hello-world`

Authenticates Nomad workload via:
- Bound job ID: `hello-world-nodejs`
- Bound namespace: `default`
- Token TTL: 1 hour

**GHCR Credentials**: `secret/registry/ghcr`

```
username: your-github-username
token: ghp_YOUR_GITHUB_TOKEN_HERE (read:packages only)
```

## Infrastructure as Code

The Cloudya infrastructure repository provides IaC automation for application onboarding:

**Main Playbook**: `ansible/playbooks/production/applications/onboard-application.yml`

Automates:
- Vault policy creation
- JWT role creation
- AppRole creation
- Secret storage
- Token role updates
- 1Password backup

**Usage:**

```bash
cd ansible
ansible-playbook -i inventories/production/hosts.yml \
  playbooks/production/applications/onboard-application.yml \
  -e app_name=myapp \
  -e nomad_job_id=myapp-service \
  -e consul_service_name=myapp-service \
  -e traefik_host=myapp.cloudya.net
```

Reduces onboarding time from 30-45 minutes manual → 30 seconds automated (95% reduction).

## Troubleshooting

**Push fails with "Bad credentials":**

```bash
# Verify token is valid
curl -H "Authorization: token ${GITHUB_TOKEN_RENDERMANI}" https://api.github.com/user

# Should return your GitHub user info, not {"message":"Bad credentials"}
```

**GitHub Actions workflow fails:**

- Check secrets are configured: https://github.com/rendermani/hello-world-nodejs/settings/secrets/actions
- Verify NOMAD_ADDR and NOMAD_TOKEN values
- Check workflow logs: https://github.com/rendermani/hello-world-nodejs/actions

**Nomad job fails to start:**

```bash
# Check job logs
nomad job logs -stderr hello-world-nodejs

# Check allocation status
nomad job status hello-world-nodejs

# Common issues:
# - Vault authentication failure (check JWT role configuration)
# - GHCR pull failure (check Vault secret: secret/registry/ghcr)
# - Port conflicts (check existing allocations)
```

**Application returns 404:**

- Check Traefik router: `curl http://nomad-server:8080/api/http/routers`
- Verify Consul service registered: `curl http://consul:8500/v1/catalog/services`
- Check Nomad job labels in `nomad.hcl` (traefik.enable, traefik.http.routers...)

## Documentation

- **Full README**: `README.md`
- **Architecture**: `ARCHITECTURE.md`
- **Deployment Guide**: `DEPLOYMENT.md`
- **Development Guide**: `DEVELOPMENT.md`
- **OpenTelemetry**: `OTEL_INTEGRATION_SUMMARY.md`
- **Common Pitfalls**: `COMMON_PITFALLS.md`

## Support

For infrastructure issues or questions about the Cloudya platform:

- Infrastructure repository: https://github.com/rendermani/cloudya-infrastructure
- Vault: https://vault.cloudya.net
- Nomad: https://nomad.cloudya.net
- Consul: https://consul.cloudya.net
