# Deployment Guide

## Prerequisites

Before deploying, ensure you have:

1. Access to Cloudya infrastructure
2. Nomad CLI installed and configured
3. Vault access configured
4. Docker registry credentials
5. 1Password CLI configured

## Deployment Process

### 1. Setup Vault AppRole (One-time)

Every application needs a Vault AppRole for secure authentication:

```bash
./deploy/setup-vault.sh hello-world
```

This creates:
- Vault policy: `apps/hello-world-policy`
- AppRole: `hello-world`
- Credentials stored in 1Password: `Cloudya Vault AppRole - hello-world`

### 2. Store AppRole Credentials in Vault

```bash
# Get credentials from 1Password
op item get "Cloudya Vault AppRole - hello-world" --vault Cloudya --format json

# Store in Vault for Nomad to inject
vault kv put secret/apps/hello-world/approle \
  role_id="xxx-from-1password" \
  secret_id="yyy-from-1password"
```

### 3. Configure Application Secrets

```bash
# Store application configuration
vault kv put secret/apps/hello-world/config \
  features='{"debug_mode": false, "request_logging": true}' \
  limits='{"max_request_size": "1mb", "timeout_seconds": 30}' \
  messages='{"welcome": "Hello from Cloudya!", "version": "1.0.0"}'
```

### 4. Build Docker Image

```bash
# Build and push to registry
./deploy/build.sh hello-world v1.0.0

# Or manually
docker build -t registry.cloudya.net/hello-world:v1.0.0 .
docker push registry.cloudya.net/hello-world:v1.0.0
```

### 5. Deploy to Nomad

```bash
# Deploy specific version
./deploy/deploy.sh hello-world v1.0.0

# Or deploy latest
./deploy/deploy.sh hello-world latest
```

### 6. Verify Deployment

```bash
# Check job status
nomad job status hello-world

# Check allocation
nomad alloc logs -job hello-world

# Test endpoints
curl https://hello-world.cloudya.net/health
curl https://hello-world.cloudya.net/ready
curl https://hello-world.cloudya.net/
```

## CI/CD Pipeline

### GitHub Actions Workflow

The repository includes three workflows:

#### 1. Test Workflow (`.github/workflows/test.yml`)

Runs on every PR and push:
- Lints code
- Runs tests with coverage
- Builds Docker image

#### 2. Build Workflow (`.github/workflows/build.yml`)

Runs on push to main branch:
- Builds Docker image
- Pushes to registry with tags:
  - `latest` for main branch
  - `<sha>` for commit tracking
  - `v1.2.3` for version tags

#### 3. Deploy Workflow (`.github/workflows/deploy.yml`)

Runs after successful build:
- Validates Nomad job definition
- Deploys to Nomad cluster
- Verifies health endpoints

### Required GitHub Secrets

```bash
NOMAD_ADDR          # https://nomad.cloudya.net
NOMAD_TOKEN         # Nomad ACL token
REGISTRY_USERNAME   # Docker registry username
REGISTRY_PASSWORD   # Docker registry password
```

## Deployment Strategies

### Blue-Green Deployment

```hcl
# In nomad-job.hcl
update {
  max_parallel      = 1
  canary            = 1
  auto_promote      = true
  auto_revert       = true
}
```

This creates a canary instance, verifies health, then promotes.

### Rolling Update

```hcl
update {
  max_parallel     = 1
  min_healthy_time = "10s"
  auto_revert      = true
}
```

Updates one instance at a time, reverting on failure.

### Manual Approval

```bash
# Deploy with manual promotion
nomad job run -var="image_tag=v2.0.0" deploy/nomad-job.hcl

# Check canary health
nomad alloc status <canary-alloc-id>

# Promote if healthy
nomad job promote hello-world

# Or revert if issues
nomad job revert hello-world
```

## Rollback Procedures

### Automatic Rollback

Nomad automatically reverts failed deployments if:
- Health checks fail
- Deployment deadline exceeded
- Canary unhealthy

### Manual Rollback

```bash
# View deployment history
nomad job history hello-world

# Revert to previous version
nomad job revert hello-world 0

# Or deploy specific version
./deploy/deploy.sh hello-world v1.0.0
```

## Monitoring Deployment

### Real-time Logs

```bash
# Follow logs from all allocations
nomad alloc logs -job hello-world -f

# Specific allocation
nomad alloc logs -stderr <alloc-id> -f
```

### Metrics

View deployment metrics in Prometheus:

```promql
# Request rate
rate(http_requests_total{job="hello-world"}[5m])

# Error rate
rate(http_requests_total{job="hello-world",status_code=~"5.."}[5m])

# Latency
histogram_quantile(0.95, rate(http_request_duration_seconds_bucket[5m]))
```

### Grafana Dashboard

Pre-built dashboard available for:
- Request rates
- Error rates
- Latency percentiles
- Vault operations
- Container resources

## Scaling

### Manual Scaling

```bash
# Scale to 3 instances
nomad job scale hello-world 3

# Or update job file
# Set: group "app" { count = 3 }
nomad job run deploy/nomad-job.hcl
```

### Autoscaling

Configure in Nomad job:

```hcl
scaling {
  min     = 1
  max     = 5
  enabled = true

  policy {
    evaluation_interval = "10s"
    cooldown            = "1m"

    check "cpu" {
      source = "prometheus"
      query  = "avg(nomad_client_allocs_cpu_user{job='hello-world'})"

      strategy "target-value" {
        target = 70
      }
    }
  }
}
```

## Production Checklist

Before deploying to production:

- [ ] Vault AppRole created and tested
- [ ] Application secrets configured in Vault
- [ ] Docker image built and pushed to registry
- [ ] Nomad job definition validated
- [ ] Health check endpoints tested
- [ ] Metrics endpoint accessible
- [ ] Traefik routing configured
- [ ] SSL certificates working (Let's Encrypt)
- [ ] Prometheus scraping configured
- [ ] Grafana dashboard imported
- [ ] Backup/rollback procedure tested
- [ ] Monitoring alerts configured
- [ ] Documentation updated

## Troubleshooting Deployments

### Deployment Stuck

```bash
# Check deployment status
nomad deployment status <deployment-id>

# Check allocation events
nomad alloc status <alloc-id>

# Force fail deployment
nomad deployment fail <deployment-id>
```

### Health Checks Failing

```bash
# View allocation logs
nomad alloc logs <alloc-id>

# Check health endpoint directly
curl http://<alloc-ip>:8080/health

# Verify Vault access
nomad alloc exec <alloc-id> env | grep VAULT
```

### Image Pull Failures

```bash
# Check Docker registry access
docker login registry.cloudya.net

# Verify image exists
docker pull registry.cloudya.net/hello-world:v1.0.0

# Check Nomad logs
journalctl -u nomad -f
```

### Traefik Routing Issues

```bash
# Check Consul service registration
consul catalog services | grep hello-world

# Verify Traefik sees the service
curl http://traefik.cloudya.net/api/http/routers | jq '.[] | select(.rule | contains("hello-world"))'

# Check Traefik logs
journalctl -u traefik -f
```

## Security Considerations

1. **Secrets Management**
   - Never commit secrets to git
   - Use Vault for all sensitive data
   - Rotate AppRole credentials regularly

2. **Container Security**
   - Run as non-root user
   - Minimal base image (alpine)
   - No unnecessary packages
   - Regular security updates

3. **Network Security**
   - HTTPS only (enforced by Traefik)
   - Internal services not exposed
   - Consul ACLs enabled
   - Nomad ACLs enabled

4. **Access Control**
   - Vault policies limit access
   - Nomad ACL tokens per service
   - Docker registry authentication
   - GitHub Actions secrets protected

## Post-Deployment

After successful deployment:

1. **Verify all endpoints**:
```bash
curl https://hello-world.cloudya.net/health
curl https://hello-world.cloudya.net/metrics
```

2. **Check logs in Grafana**:
```
{job="hello-world"} |= ""
```

3. **Monitor metrics in Prometheus**:
```
up{job="hello-world"}
```

4. **Test application functionality**

5. **Update documentation** if needed

## Resources

- [Nomad Job Specification](https://www.nomadproject.io/docs/job-specification)
- [Vault AppRole](https://www.vaultproject.io/docs/auth/approle)
- [Traefik Docker Labels](https://doc.traefik.io/traefik/routing/providers/docker/)
- [Consul Service Discovery](https://www.consul.io/docs/discovery/services)
