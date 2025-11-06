# Hello World - Cloudya Application Template

Production-ready application template for the Cloudya infrastructure with complete integration of all core services.

## Overview

This template provides a fully-integrated reference application demonstrating best practices for deploying containerized applications on the Cloudya infrastructure. It includes:

- **Vault Integration**: Secure secrets management using AppRole authentication
- **Traefik Routing**: Automatic HTTPS with Let's Encrypt SSL certificates
- **Prometheus Metrics**: Built-in metrics collection and instrumentation
- **OpenTelemetry Tracing**: Distributed tracing with automatic instrumentation
- **Consul Service Discovery**: Automatic service registration and health checks
- **Nomad Orchestration**: Container deployment, scheduling, and lifecycle management
- **Structured Logging**: JSON logs with Pino for log aggregation (Loki)

## Features

### Security
- Non-root container execution
- Vault AppRole authentication with automatic token renewal
- Secure credential injection via Nomad templates
- No secrets in environment variables or config files

### Observability
- Prometheus metrics endpoint with custom application metrics
- OpenTelemetry distributed tracing with OTLP exporter
- Structured JSON logging with trace context correlation
- Health and readiness probes for Nomad/Kubernetes
- Request instrumentation and tracing headers (X-Trace-ID, X-Span-ID)

### Reliability
- Graceful shutdown handling (SIGTERM)
- Health checks with automatic restarts
- Rolling deployments with canary releases
- Automatic rollback on deployment failures

### Developer Experience
- Hot reload in development mode
- Comprehensive error handling
- Configuration from Vault
- Easy local development with Docker

## Quick Start

### Prerequisites

- Docker installed locally
- Access to Cloudya infrastructure
- 1Password CLI configured
- Vault access configured

### 1. Clone and Setup

```bash
# Navigate to the template
cd apps/hello-world

# Copy environment example
cp .env.example .env

# Edit .env with your values
nano .env
```

### 2. Local Development

```bash
# Install dependencies
npm install

# Run locally (requires Vault access)
npm run dev

# Or with Docker
docker build -t hello-world:dev .
docker run -p 8080:8080 --env-file .env hello-world:dev
```

### 3. Deploy to Production

```bash
# Setup Vault AppRole (one-time)
./deploy/setup-vault.sh hello-world

# Build and push Docker image
./deploy/build.sh hello-world v1.0.0

# Deploy to Nomad
./deploy/deploy.sh hello-world v1.0.0
```

Your application will be available at: `https://hello-world.cloudya.net`

## Application Endpoints

| Endpoint | Description | Auth Required |
|----------|-------------|---------------|
| `/` | Welcome message | No |
| `/health` | Liveness probe | No |
| `/ready` | Readiness probe | No |
| `/metrics` | Prometheus metrics | No |
| `/traces` | Tracing status and current trace ID | No |
| `/config` | Configuration view | Dev only |
| `/version` | Version information | No |

## Configuration

### Environment Variables

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `PORT` | No | 8080 | HTTP server port |
| `APP_NAME` | No | hello-world | Application identifier |
| `NODE_ENV` | No | production | Environment mode |
| `LOG_LEVEL` | No | info | Log level (trace, debug, info, warn, error) |
| `VAULT_ADDR` | Yes | - | Vault server URL |
| `VAULT_ROLE_ID` | Yes | - | Vault AppRole role_id |
| `VAULT_SECRET_ID` | Yes | - | Vault AppRole secret_id |
| `OTEL_TRACING_ENABLED` | No | true | Enable/disable OpenTelemetry tracing |
| `OTEL_SERVICE_NAME` | No | hello-world | Service name for traces |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | No | http://otel-collector.service.consul:4318/v1/traces | OTLP endpoint |

### Vault Configuration

Application configuration is stored in Vault at:
`secret/apps/hello-world/config`

Example structure:
```json
{
  "features": {
    "debug_mode": false,
    "request_logging": true
  },
  "limits": {
    "max_request_size": "1mb",
    "timeout_seconds": 30
  },
  "messages": {
    "welcome": "Hello from Cloudya!",
    "version": "1.0.0"
  }
}
```

## Monitoring and Logging

### Prometheus Metrics

Access metrics at: `https://hello-world.cloudya.net/metrics`

Custom metrics include:
- `http_requests_total` - Total HTTP requests
- `http_request_duration_seconds` - Request latency histogram
- `http_requests_in_progress` - Current active requests
- `vault_operations_total` - Vault API calls
- `vault_operation_duration_seconds` - Vault operation latency

### Distributed Tracing

OpenTelemetry traces are exported to the OTel Collector (OTLP gRPC) and forwarded to Jaeger for storage and visualization.

**Phase 1 Complete (2025-11-05):**
- ✅ Auto-instrumentation enabled (HTTP, Express, Vault)
- ✅ OTLP gRPC exporter configured
- ✅ Trace flow verified (App → OTel → Jaeger)
- ✅ Prometheus scraping OTel metrics
- ✅ 3 Grafana dashboards operational

**View traces in Jaeger:**
- URL: `https://jaeger.cloudya.net`
- Service: `hello-world`
- All HTTP requests are automatically traced
- Custom spans for Vault operations
- Trace context propagated to downstream services

**Trace context in logs:**
All logs include `trace_id` and `span_id` fields for correlation with traces.

**Check tracing status:**
```bash
curl https://hello-world.cloudya.net/traces
```

**Learn More:**
- [Tracing Guide](../../docs/Tracing-Guide.md) - Complete distributed tracing guide
- [OTel Integration](../../docs/Services/Otel-Collector/Integration.md) - Integration patterns

### Logs

Logs are automatically collected by Promtail and sent to Loki. View in Grafana:

```
{job="hello-world"} |= ""
```

**Correlate logs with traces:**
```
{job="hello-world"} | json | trace_id="<your-trace-id>"
```

## Creating New Applications

To create a new application from this template:

1. **Copy the template**:
```bash
cp -r apps/hello-world apps/my-new-app
cd apps/my-new-app
```

2. **Update configuration**:
```bash
# Update package.json name
sed -i 's/hello-world/my-new-app/g' package.json

# Update Nomad job
sed -i 's/hello-world/my-new-app/g' deploy/nomad-job.hcl

# Update workflows
find .github/workflows -type f -exec sed -i 's/hello-world/my-new-app/g' {} +
```

3. **Setup Vault**:
```bash
./deploy/setup-vault.sh my-new-app
```

4. **Customize application**:
- Add your business logic to `src/server.js`
- Add new routes and handlers
- Update tests

5. **Deploy**:
```bash
./deploy/build.sh my-new-app v1.0.0
./deploy/deploy.sh my-new-app v1.0.0
```

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                        Internet                              │
└────────────────────────┬────────────────────────────────────┘
                         │ HTTPS
                         ▼
                   ┌──────────┐
                   │ Traefik  │ (SSL termination, routing)
                   └─────┬────┘
                         │
                         ▼
            ┌────────────────────────┐
            │  Hello World Container │
            │  (Nomad managed)       │
            └─────┬──────────────┬───┘
                  │              │
         ┌────────▼───┐    ┌────▼──────┐
         │   Vault    │    │  Consul   │
         │ (Secrets)  │    │ (Service  │
         │            │    │ Discovery)│
         └────────────┘    └───────────┘
                  │
         ┌────────▼──────────┐
         │   Prometheus      │
         │ (Metrics scraping)│
         └───────────────────┘
```

## Troubleshooting

### Application won't start

```bash
# Check Nomad allocation logs
nomad alloc logs -job hello-world

# Check Vault authentication
vault read auth/approle/role/hello-world
```

### Cannot connect to Vault

```bash
# Verify role_id and secret_id in Vault
vault kv get secret/apps/hello-world/approle

# Test AppRole login
vault write auth/approle/login \
  role_id="xxx" \
  secret_id="yyy"
```

### 502 Bad Gateway

```bash
# Check container is running
nomad job status hello-world

# Check Consul service registration
consul catalog services | grep hello-world

# Check Traefik can reach service
curl http://localhost:8080/api/http/routers | grep hello-world
```

### Metrics not appearing in Prometheus

Verify service tags in Consul:
```bash
consul catalog service hello-world
```

Should include:
- `prometheus.io/scrape=true`
- `prometheus.io/port=8080`
- `prometheus.io/path=/metrics`

## Development

See [DEVELOPMENT.md](./DEVELOPMENT.md) for:
- Local development setup
- Running tests
- Debugging
- Code structure

## Deployment

See [DEPLOYMENT.md](./DEPLOYMENT.md) for:
- Deployment process
- CI/CD pipelines
- Rollback procedures
- Production checklist

## License

MIT License - Cloudya Infrastructure Team
