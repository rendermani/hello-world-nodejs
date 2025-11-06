# Common Deployment Pitfalls - Prevention Guide

**Purpose:** Prevent recurring mistakes by documenting lessons learned from production deployments.

**Last Updated:** 2025-10-20
**Source:** Real production debugging sessions (ownCloud, Prometheus, Alertmanager, Traefik)

---

## Table of Contents

1. [Database Connection Issues](#database-connection-issues)
2. [Traefik Routing Problems](#traefik-routing-problems)
3. [HTTPS/TLS Certificate Issues](#httpstls-certificate-issues)
4. [Vault Integration Failures](#vault-integration-failures)
5. [Network Mode Confusion](#network-mode-confusion)
6. [Allocation Failures](#allocation-failures)
7. [Volume Mount Issues](#volume-mount-issues)
8. [Health Check Mistakes](#health-check-mistakes)

---

## Database Connection Issues

### Pitfall 1: Using `localhost` Instead of IP Address

**Problem:** Multi-container jobs with database sidecars fail with "No such file or directory" error.

**Root Cause:** MySQL/PostgreSQL clients treat `localhost` specially - they attempt Unix socket connections instead of TCP/IP. In multi-container environments, each container has its own filesystem, so the socket file isn't accessible across containers.

**❌ WRONG:**
```hcl
task "app" {
  env {
    DB_HOST = "localhost"  # Will fail - tries Unix socket
  }
}
```

**✅ CORRECT:**
```hcl
task "app" {
  env {
    # With host networking - forces TCP connection
    DB_HOST = "127.0.0.1"

    # Or with bridge networking - uses Consul DNS
    # DB_HOST = "mysql.service.consul"
  }
}
```

**Real Example:** ownCloud Version 6 fix (commit: de431c6)
- Issue: "SQLSTATE[HY000] [2002] No such file or directory"
- Fix: Changed from `localhost` to `127.0.0.1`
- Result: Instant success after 8 failed versions

**Prevention:**
- ✅ Always use IP addresses for inter-container database connections
- ✅ Use `127.0.0.1` with `network_mode = "host"`
- ✅ Use `service.service.consul` with bridge networking
- ❌ Never use `localhost` in multi-container jobs

**References:**
- Investigation: `docs/debugging/OWNCLOUD_CRASH_INVESTIGATION.md`
- Fix: `nomad/jobs/storage/owncloud.nomad` (line 268)

---

## Traefik Routing Problems

### Pitfall 2: Missing Certificate Resolver Tag

**Problem:** Service accessible via HTTPS but shows self-signed certificate warning instead of valid Let's Encrypt certificate.

**Root Cause:** Missing `tls.certresolver` tag causes Traefik to use its default self-signed certificate instead of requesting a Let's Encrypt certificate.

**❌ WRONG:**
```hcl
tags = [
  "traefik.enable=true",
  "traefik.http.routers.myapp.rule=Host(`myapp.cloudya.net`)",
  "traefik.http.routers.myapp.entrypoints=websecure",
  "traefik.http.routers.myapp.tls=true",  # Missing certresolver!
]
```

**✅ CORRECT:**
```hcl
tags = [
  "traefik.enable=true",
  "traefik.http.routers.myapp.rule=Host(`myapp.cloudya.net`)",
  "traefik.http.routers.myapp.entrypoints=websecure",
  "traefik.http.routers.myapp.tls.certresolver=le-resolver",  # Critical!
]
```

**Detection:**
```bash
# Check certificate issuer
echo | openssl s_client -connect myapp.cloudya.net:443 -servername myapp.cloudya.net 2>/dev/null | \
  openssl x509 -noout -issuer -subject

# Expected issuer: O = Let's Encrypt, CN = R11
# If shows "TRAEFIK DEFAULT CERT" → Missing certresolver tag
```

**Real Example:** Multiple services initially deployed without proper TLS
- Symptom: Browser shows "Not Secure" despite HTTPS
- Fix: Added `tls.certresolver=le-resolver` to all service tags
- Impact: Immediate Let's Encrypt certificate issuance (30-60s)

**Prevention:**
- ✅ Always include `tls.certresolver=le-resolver` tag
- ✅ Test with staging first (`dev-resolver`) to avoid rate limits
- ✅ Use hello-world template as reference
- ✅ Run `test-traefik-https.yml` before production deployment

**References:**
- Guide: `docs/troubleshooting/TRAEFIK_HTTPS.md`
- Template: `nomad/jobs/examples/hello-world.nomad` (lines 621-624)

---

### Pitfall 3: Router Name Conflicts

**Problem:** Two services compete for the same Traefik router name, causing intermittent 404 errors.

**Root Cause:** Router names must be unique across all services. Using generic names like "web" or "api" causes conflicts.

**❌ WRONG:**
```hcl
# Service A
tags = ["traefik.http.routers.web.rule=Host(`a.cloudya.net`)"]

# Service B (CONFLICT!)
tags = ["traefik.http.routers.web.rule=Host(`b.cloudya.net`)"]
```

**✅ CORRECT:**
```hcl
# Service A
tags = ["traefik.http.routers.myapp-a.rule=Host(`a.cloudya.net`)"]

# Service B
tags = ["traefik.http.routers.myapp-b.rule=Host(`b.cloudya.net`)"]
```

**Detection:**
```bash
# Check for duplicate router names
curl http://localhost:8080/api/http/routers | \
  jq -r '.[].name' | sort | uniq -d

# Any output = conflict detected
```

**Prevention:**
- ✅ Use service name as router name (unique by design)
- ✅ Avoid generic names: web, api, app, service
- ✅ Run pre-deployment validation: `test-traefik-routing.yml`

**References:**
- Guide: `docs/troubleshooting/TRAEFIK_404.md#router-name-conflicts`

---

### Pitfall 4: Port Label Mismatch

**Problem:** Service returns 502 Bad Gateway despite container running.

**Root Cause:** Network port label doesn't match service port reference.

**❌ WRONG:**
```hcl
network {
  port "http" { to = 8080 }
}

service {
  name = "myapp"
  port = "web"  # Should be "http"!
}
```

**✅ CORRECT:**
```hcl
network {
  port "http" { to = 8080 }
}

service {
  name = "myapp"
  port = "http"  # Matches network port label
}
```

**Prevention:**
- ✅ Use consistent naming: `http`, `https`, `admin`, `metrics`
- ✅ Copy port labels exactly from network block to service block
- ✅ Validate with `nomad job validate` before deployment

---

## HTTPS/TLS Certificate Issues

### Pitfall 5: Testing with Production Resolver (Rate Limits)

**Problem:** Multiple test deployments exhaust Let's Encrypt rate limits (50 certificates/week), blocking production deployments.

**Root Cause:** Using `le-resolver` (production) for testing instead of `dev-resolver` (staging).

**❌ WRONG:**
```hcl
# Testing with production resolver
tags = [
  "traefik.http.routers.test.tls.certresolver=le-resolver"  # DANGER!
]
# After 50 tests in a week → RATE LIMITED
```

**✅ CORRECT:**
```hcl
# Testing with staging resolver (unlimited)
tags = [
  "traefik.http.routers.test.tls.certresolver=dev-resolver"
]
# When ready for production, change to le-resolver
```

**Detection:**
```bash
# Check Traefik logs for rate limit errors
journalctl -u traefik --since "1 hour ago" | grep -i "rate limit"

# If rate limited → Must wait 7 days
```

**Let's Encrypt Rate Limits:**
- **Production (`le-resolver`)**: 50 certificates per registered domain per week
- **Staging (`dev-resolver`)**: No effective limits (unlimited testing)

**Prevention:**
- ✅ ALWAYS use `dev-resolver` for testing/development
- ✅ Switch to `le-resolver` ONLY for production deployment
- ✅ Deploy hello-world with staging first to validate infrastructure

**References:**
- Full guide: `docs/troubleshooting/TRAEFIK_HTTPS.md#rate-limits`
- Traefik config: `/etc/traefik/traefik.yml` (certificatesResolvers section)

---

## Vault Integration Failures

### Pitfall 6: Missing Vault Policy

**Problem:** Container fails to start with Vault authentication errors.

**Root Cause:** Nomad job references Vault policy that doesn't exist or has wrong permissions.

**❌ WRONG:**
```hcl
vault {
  policies = ["my-app-policy"]  # Policy doesn't exist!
}
```

**✅ CORRECT:**
```hcl
# 1. Create policy FIRST
# policies/my-app-policy.hcl
path "secret/data/apps/my-app/*" {
  capabilities = ["read", "list"]
}

# 2. Apply policy
# vault policy write my-app-policy policies/my-app-policy.hcl

# 3. Reference in Nomad job
vault {
  policies = ["my-app-policy"]
}
```

**Pre-Deployment Validation:**
```bash
# Verify policy exists
vault policy read my-app-policy

# Test policy allows secret access
vault kv get secret/apps/my-app/config
```

**Prevention:**
- ✅ Create Vault policy BEFORE deploying Nomad job
- ✅ Test policy with `vault kv get` before deployment
- ✅ Use `validate-nomad-job.yml` playbook
- ✅ Follow hello-world template pattern

**References:**
- Guide: `docs/services/vault.md#policies`
- Template: `apps/hello-world/deploy/setup-vault.sh`

---

## Network Mode Confusion

### Pitfall 7: Forgetting `network_mode` in Docker Config

**Problem:** Even with `network { mode = "host" }` in group block, containers use bridge networking.

**Root Cause:** Nomad group-level network block doesn't automatically set Docker `network_mode`. Must be set explicitly in task config.

**❌ WRONG:**
```hcl
group "app" {
  network {
    mode = "host"  # This alone is NOT enough!
  }

  task "app" {
    config {
      image = "myapp:latest"
      # Missing network_mode!
    }
  }
}
```

**✅ CORRECT:**
```hcl
group "app" {
  network {
    mode = "host"
  }

  task "mysql" {
    config {
      image = "mysql:8.0"
      network_mode = "host"  # REQUIRED for Docker driver
    }
  }

  task "app" {
    config {
      image = "myapp:latest"
      network_mode = "host"  # REQUIRED for Docker driver
    }
  }
}
```

**Real Example:** ownCloud Version 5 fix (commit: 09c558b)
- Issue: Containers not sharing network namespace despite `network { mode = "host" }`
- Fix: Added `network_mode = "host"` to ALL Docker task configs
- Lesson: Group-level network block is insufficient for Docker driver

**Prevention:**
- ✅ Always set `network_mode` in Docker config (even with group network block)
- ✅ Set it for EVERY task in multi-task jobs
- ✅ Test with `docker network inspect` to verify shared namespace

**References:**
- Investigation: `docs/debugging/OWNCLOUD_CRASH_INVESTIGATION.md#version-5`
- Fix: `nomad/jobs/storage/owncloud.nomad` (all task configs)

---

## Allocation Failures

### Pitfall 8: Instant Container Crashes (Exit < 100ms)

**Problem:** Nomad shows allocation "running" but containers crash immediately and disappear.

**Root Cause:** Multiple possibilities - database connection, Vault template rendering, missing volumes, entrypoint errors.

**Detection:**
```bash
# Check allocation events
ansible-playbook playbooks/production/tests/nomad-cli.yml \
  -e "nomad_command='alloc status <id>'"

# Retrieve logs via Nomad API (if container crashes instantly)
ansible-playbook playbooks/production/tests/debug-nomad-allocation.yml \
  -e "job_name=myapp task_name=app"
```

**Debugging Strategy:**
1. **Check Vault templates** - Did secrets inject correctly?
2. **Check volumes** - Do paths exist with correct permissions?
3. **Check database** - Can app connect to database?
4. **Check entrypoint** - Is command syntax correct?
5. **Check logs** - Use Nomad Allocation Filesystem API

**Real Example:** ownCloud Versions 1-8 (34 failed allocations)
- Symptom: Container crashes within 100ms, no Docker container exists
- Root Cause: Database connection using `localhost` instead of `127.0.0.1`
- Detection Method: Nomad Allocation Filesystem API to retrieve stderr logs
- Fix Time: 8 versions across multiple sessions (would have been 5 minutes with logs)

**Prevention:**
- ✅ Deploy hello-world FIRST to validate infrastructure
- ✅ Run `validate-nomad-job.yml` before deployment
- ✅ Set conservative restart policy (attempts=3, mode="fail")
- ✅ Use `debug-nomad-allocation.yml` immediately on crash
- ✅ Check Grafana "Nomad Allocation Health" dashboard

**References:**
- Complete guide: `docs/troubleshooting/NOMAD_ALLOCATION.md`
- Debug playbook: `ansible/playbooks/production/tests/debug-nomad-allocation.yml`
- Dashboard: Grafana → Nomad Allocation Health

---

## Volume Mount Issues

### Pitfall 9: Missing Volume Directories

**Problem:** Container fails to start with "no such file or directory" error for volume mount.

**Root Cause:** Volume mount path doesn't exist on host, or has wrong permissions.

**❌ WRONG:**
```hcl
task "app" {
  config {
    volumes = [
      "/opt/myapp/data:/data"  # Path doesn't exist!
    ]
  }
}
```

**✅ CORRECT:**
```bash
# 1. Create directory FIRST (via playbook)
- name: Create data directory
  file:
    path: /opt/myapp/data
    state: directory
    owner: 1000  # Match container UID
    group: 1000  # Match container GID
    mode: '0755'

# 2. THEN deploy job with volume mount
task "app" {
  config {
    volumes = [
      "/opt/myapp/data:/data"
    ]
  }
}
```

**Pre-Deployment Validation:**
```bash
# Verify volume paths exist
ansible-playbook playbooks/production/tests/validate-nomad-job.yml \
  -e "job_file=nomad/jobs/myapp.nomad"

# Checks:
# - Paths exist
# - Correct permissions
# - Correct ownership
```

**Prevention:**
- ✅ Create volumes via deployment playbook BEFORE running job
- ✅ Set correct UID/GID matching container user
- ✅ Document required volumes in job comments
- ✅ Use `validate-nomad-job.yml` to verify

**References:**
- Template: `ansible/playbooks/production/services/hello-world.yml` (lines 470-482)
- Validation: `ansible/playbooks/production/tests/validate-nomad-job.yml`

---

## Health Check Mistakes

### Pitfall 10: Health Check on Non-Existent Endpoint

**Problem:** Service marked unhealthy, Traefik removes from routing, returns 503/404.

**Root Cause:** Health check path doesn't exist in application.

**❌ WRONG:**
```hcl
check {
  type = "http"
  path = "/health"  # App has no /health endpoint!
  interval = "10s"
}
# Result: Consul marks unhealthy → Traefik removes → 503/404
```

**✅ CORRECT:**
```hcl
check {
  type = "http"
  path = "/"  # Use existing endpoint (if no dedicated health endpoint)
  interval = "10s"
  timeout = "2s"
}

# OR: Add /health endpoint to application
app.get('/health', (req, res) => {
  res.status(200).json({ status: 'healthy' });
});
```

**Testing Health Endpoints:**
```bash
# Test health endpoint directly
curl -v http://65.109.81.169:PORT/health

# Expected: 200 OK with health status
# If 404 → Health endpoint doesn't exist
```

**Prevention:**
- ✅ Test health endpoint manually BEFORE adding check
- ✅ Add dedicated `/health` and `/ready` endpoints to all apps
- ✅ Use realistic timeouts (2s for simple apps, 5-10s for complex)
- ✅ Monitor Consul health checks in Grafana

**References:**
- Health endpoint example: `apps/hello-world/src/server.js` (lines 193-222)
- Dashboard: Grafana → Consul Service Health

---

## Pre-Deployment Checklist

Use this checklist to prevent ALL pitfalls above:

### Before Writing Job Definition
- [ ] Review hello-world template (`apps/hello-world/deploy/nomad-job.hcl`)
- [ ] Check COMMON_PITFALLS.md (this file)
- [ ] Plan Vault policies and secrets needed

### While Writing Job Definition
- [ ] Use IP addresses (not `localhost`) for database connections
- [ ] Include `tls.certresolver=le-resolver` in Traefik tags
- [ ] Use unique router names (not generic: web, api, app)
- [ ] Match network port labels to service port references
- [ ] Set `network_mode` in Docker config (even with group network block)
- [ ] Create Vault policy BEFORE referencing in job
- [ ] Document required volumes in comments

### Before Deploying
- [ ] Create Vault policy: `vault policy write ...`
- [ ] Store secrets in Vault: `vault kv put ...`
- [ ] Create volume directories with correct permissions
- [ ] Test health endpoints manually: `curl ...`
- [ ] Validate job syntax: `nomad job validate ...`
- [ ] Run pre-flight validation: `validate-nomad-job.yml`

### Deployment Strategy
- [ ] Deploy hello-world FIRST to validate infrastructure
- [ ] Use staging TLS resolver (`dev-resolver`) for testing
- [ ] Deploy to production with production resolver (`le-resolver`)
- [ ] Run post-deployment tests: `test-*.yml`

### After Deployment
- [ ] Verify in Nomad: `nomad job status ...`
- [ ] Verify in Consul: `curl http://localhost:8500/v1/catalog/service/...`
- [ ] Verify in Traefik: `curl http://localhost:8080/api/http/routers`
- [ ] Test HTTPS: `curl https://myapp.cloudya.net`
- [ ] Check Grafana dashboards (Nomad Health, Traefik 404s, Service Health)

---

## Quick Reference: Common Fix Patterns

| Issue | Quick Fix | Full Documentation |
|-------|-----------|-------------------|
| Database connection fails | Use `127.0.0.1` not `localhost` | [Pitfall 1](#pitfall-1-using-localhost-instead-of-ip-address) |
| Self-signed cert warning | Add `tls.certresolver=le-resolver` | [Pitfall 2](#pitfall-2-missing-certificate-resolver-tag) |
| Intermittent 404 errors | Use unique router names | [Pitfall 3](#pitfall-3-router-name-conflicts) |
| 502 Bad Gateway | Match port labels | [Pitfall 4](#pitfall-4-port-label-mismatch) |
| Rate limited by Let's Encrypt | Use `dev-resolver` for testing | [Pitfall 5](#pitfall-5-testing-with-production-resolver-rate-limits) |
| Vault auth fails | Create policy first | [Pitfall 6](#pitfall-6-missing-vault-policy) |
| Network mode not working | Set `network_mode` in Docker config | [Pitfall 7](#pitfall-7-forgetting-network_mode-in-docker-config) |
| Container crashes instantly | Deploy hello-world first, check logs | [Pitfall 8](#pitfall-8-instant-container-crashes-exit--100ms) |
| Volume mount fails | Create directory first | [Pitfall 9](#pitfall-9-missing-volume-directories) |
| Service marked unhealthy | Test health endpoint exists | [Pitfall 10](#pitfall-10-health-check-on-non-existent-endpoint) |

---

## Learning from Real Debugging Sessions

**ownCloud Deployment (75+ minutes, 34 failed allocations):**
- **Issue**: Container crashes within 100ms
- **Root Cause**: Database connection using `localhost` instead of `127.0.0.1`
- **Lesson**: Deploy hello-world FIRST to validate infrastructure
- **Time Saved with Hello-World**: Would have caught issue in 2 minutes instead of 75+

**Prometheus Deployment (Multiple iterations):**
- **Issue**: Self-signed certificate despite HTTPS working
- **Root Cause**: Missing `tls.certresolver=le-resolver` tag
- **Lesson**: Always include complete Traefik tag set from template

**Traefik Admin Port Conflict:**
- **Issue**: Port 8080 conflict between Traefik API and services
- **Root Cause**: Traefik admin on :8080, services trying to use :8080
- **Lesson**: Check port conflicts BEFORE deployment

---

## Contributing

Found a new pitfall? Document it here:

1. **Describe the problem** (symptoms, error messages)
2. **Explain root cause** (why it happened)
3. **Show wrong vs correct** (code examples)
4. **Provide detection method** (how to catch it)
5. **Add prevention steps** (how to avoid)
6. **Reference documentation** (links to detailed guides)

**Format:** Follow existing pitfall structure for consistency.

---

**Document Version:** 1.0
**Last Updated:** 2025-10-20
**Maintainer:** Hello-World Maintainer Agent
**Source:** Production debugging sessions (Cloudya Infrastructure)
