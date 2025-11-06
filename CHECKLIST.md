# Hello World Template - Deployment Checklist

Use this checklist when deploying the hello-world template or creating new applications from it.

## Pre-Deployment Checklist

### Environment Setup
- [ ] Docker installed and running
- [ ] Node.js 18+ installed
- [ ] Nomad CLI installed and configured
- [ ] Vault CLI installed and configured
- [ ] 1Password CLI installed and authenticated
- [ ] Access to Cloudya infrastructure verified

### Repository Setup
- [ ] Template files copied to `apps/hello-world/`
- [ ] All 24 files present
- [ ] No syntax errors in source files
- [ ] Dependencies listed in package.json

### Vault Configuration
- [ ] Vault AppRole created for application
- [ ] Policy created: `apps/hello-world-policy`
- [ ] Credentials stored in 1Password
- [ ] AppRole credentials stored in Vault at `secret/apps/hello-world/approle`
- [ ] Application config stored at `secret/apps/hello-world/config`

### Docker Registry
- [ ] Registry credentials configured
- [ ] Can push to `registry.cloudya.net`
- [ ] Image naming convention understood

## Deployment Checklist

### Build Phase
- [ ] `npm install` runs successfully
- [ ] `npm test` passes all tests
- [ ] `npm run lint` shows no errors
- [ ] Docker image builds successfully
- [ ] Image tagged correctly (version + latest)
- [ ] Image pushed to registry

### Nomad Configuration
- [ ] `nomad-job.hcl` validated
- [ ] Variables set correctly (app_name, image_tag, domain)
- [ ] Resource limits appropriate (200 MHz CPU, 256 MB RAM)
- [ ] Health check paths correct (/health, /ready)
- [ ] Traefik tags configured
- [ ] Prometheus tags configured
- [ ] Vault policy referenced correctly

### Deployment
- [ ] Nomad job submitted successfully
- [ ] Canary allocation created
- [ ] Health checks passing
- [ ] Deployment auto-promoted
- [ ] No auto-revert triggered

## Post-Deployment Verification

### Service Registration
- [ ] Service appears in Consul: `consul catalog service hello-world`
- [ ] Health checks passing in Consul
- [ ] DNS resolves: `dig hello-world.service.consul`

### Traefik Routing
- [ ] Service appears in Traefik dashboard
- [ ] HTTPS endpoint accessible: `https://hello-world.cloudya.net`
- [ ] SSL certificate valid (Let's Encrypt)
- [ ] No 502/503 errors

### Application Health
- [ ] Health endpoint returns 200: `curl https://hello-world.cloudya.net/health`
- [ ] Readiness endpoint returns 200: `curl https://hello-world.cloudya.net/ready`
- [ ] Root endpoint works: `curl https://hello-world.cloudya.net/`
- [ ] Version endpoint works: `curl https://hello-world.cloudya.net/version`

### Metrics
- [ ] Metrics endpoint accessible: `curl https://hello-world.cloudya.net/metrics`
- [ ] Prometheus scraping configured
- [ ] Metrics appearing in Prometheus UI
- [ ] Custom metrics present (http_requests_total, etc.)

### Logs
- [ ] Container logs visible: `nomad alloc logs -job hello-world`
- [ ] Logs in JSON format
- [ ] Logs appearing in Loki
- [ ] Logs queryable in Grafana: `{job="hello-world"}`

### Security
- [ ] Container running as non-root (UID 1001)
- [ ] Vault authentication working
- [ ] No secrets in environment variables
- [ ] HTTPS enforced (no HTTP access)

### Monitoring
- [ ] Grafana dashboard showing metrics
- [ ] No errors in application logs
- [ ] Response times acceptable (< 100ms p95)
- [ ] Memory usage stable (< 256 MB)
- [ ] CPU usage reasonable (< 50%)

## CI/CD Checklist

### GitHub Actions Setup
- [ ] Repository secrets configured:
  - [ ] `NOMAD_ADDR`
  - [ ] `NOMAD_TOKEN`
  - [ ] `REGISTRY_USERNAME`
  - [ ] `REGISTRY_PASSWORD`
- [ ] Test workflow (`.github/workflows/test.yml`) present
- [ ] Build workflow (`.github/workflows/build.yml`) present
- [ ] Deploy workflow (`.github/workflows/deploy.yml`) present

### Pipeline Verification
- [ ] Test workflow runs on PR
- [ ] Build workflow runs on push to main
- [ ] Deploy workflow runs after successful build
- [ ] All workflows passing

## Creating New Application Checklist

When creating a new application from this template:

### Copy and Rename
- [ ] Copy template: `cp -r apps/hello-world apps/my-app`
- [ ] Update package.json name
- [ ] Update Nomad job name and variables
- [ ] Update GitHub workflows paths
- [ ] Update documentation with new app name

### Vault Setup
- [ ] Create Vault AppRole: `./deploy/setup-vault.sh my-app`
- [ ] Store credentials in 1Password
- [ ] Store AppRole in Vault
- [ ] Create application config in Vault

### Customization
- [ ] Modify `src/server.js` with business logic
- [ ] Add new routes/endpoints as needed
- [ ] Update tests for new functionality
- [ ] Update documentation

### Deployment
- [ ] Build Docker image: `./deploy/build.sh my-app v1.0.0`
- [ ] Deploy to Nomad: `./deploy/deploy.sh my-app v1.0.0`
- [ ] Verify deployment using this checklist

## Troubleshooting Checklist

If deployment fails, check:

### Container Issues
- [ ] Container starts: `nomad job status hello-world`
- [ ] No restart loops
- [ ] Allocation logs show no errors
- [ ] Resource limits not exceeded

### Vault Issues
- [ ] AppRole exists: `vault read auth/approle/role/hello-world`
- [ ] Credentials correct in Vault
- [ ] Policy allows required operations
- [ ] Token not expired

### Networking Issues
- [ ] Port 8080 accessible within container
- [ ] Consul service registration successful
- [ ] Traefik can reach backend
- [ ] DNS resolution working

### Configuration Issues
- [ ] Environment variables set correctly
- [ ] Nomad template injection working
- [ ] Config loaded from Vault
- [ ] No syntax errors in config

## Maintenance Checklist

Regular maintenance tasks:

### Weekly
- [ ] Review application logs for errors
- [ ] Check metrics for anomalies
- [ ] Verify SSL certificate validity
- [ ] Update dependencies if needed

### Monthly
- [ ] Review and rotate Vault credentials
- [ ] Check for security updates
- [ ] Review resource usage trends
- [ ] Update documentation if changed

### Quarterly
- [ ] Review and update Vault policies
- [ ] Conduct security audit
- [ ] Performance testing
- [ ] Update template with improvements

## Documentation Checklist

Ensure documentation is complete:

- [ ] README.md updated with current info
- [ ] DEVELOPMENT.md reflects dev process
- [ ] DEPLOYMENT.md matches deployment steps
- [ ] ARCHITECTURE.md shows current architecture
- [ ] TEMPLATE_REPORT.md generated
- [ ] This CHECKLIST.md completed

## Sign-Off

Deployment completed by: _______________  
Date: _______________  
Application: _______________  
Version: _______________  

Verified by: _______________  
Date: _______________  

Notes:
_______________________________________________________
_______________________________________________________
_______________________________________________________

---

**Template Version:** 1.0.0  
**Last Updated:** 2025-01-17
