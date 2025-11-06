# Architecture

## System Overview

The Hello World application is a production-ready reference implementation demonstrating the full integration stack of the Cloudya infrastructure.

```
                             Internet
                                │
                                │ HTTPS (443)
                                ▼
                         ┌─────────────┐
                         │   Traefik   │
                         │  (Reverse   │
                         │   Proxy)    │
                         └──────┬──────┘
                                │
                    ┌───────────┴───────────┐
                    │                       │
           Host: hello-world.cloudya.net    │
           SSL: Let's Encrypt               │
                    │                       │
                    ▼                       │
            ┌──────────────┐                │
            │  Consul      │◄───────────────┘
            │  (Service    │
            │  Discovery)  │
            └──────┬───────┘
                   │ Service Registration
                   │ Health Checks
                   ▼
         ┌──────────────────────┐
         │  Nomad Scheduler     │
         └──────────┬───────────┘
                    │ Container Lifecycle
                    ▼
         ┌──────────────────────┐
         │  Hello World         │
         │  Container           │
         │  (Docker)            │
         └───┬──────────────┬───┘
             │              │
    ┌────────▼──┐      ┌───▼────────┐
    │  Vault    │      │ Prometheus │
    │ (Secrets) │      │ (Metrics)  │
    └───────────┘      └────────────┘
```

## Component Integration

### 1. Application Layer

**Technology**: Node.js 18 + Express
**Port**: 8080
**Container**: Docker (multi-stage build)

**Responsibilities**:
- Serve HTTP requests
- Authenticate with Vault
- Emit Prometheus metrics
- Structured JSON logging
- Health and readiness endpoints

### 2. Orchestration Layer (Nomad)

**Responsibilities**:
- Container scheduling and placement
- Service lifecycle management
- Rolling deployments with health checks
- Resource allocation (CPU, memory)
- Automatic restarts on failures

**Configuration**:
```hcl
job "hello-world" {
  datacenters = ["dc1"]
  type        = "service"
  
  group "app" {
    count = 1
    
    task "app" {
      driver = "docker"
      resources {
        cpu    = 200
        memory = 256
      }
    }
  }
}
```

### 3. Service Discovery (Consul)

**Responsibilities**:
- Service registration
- Health check monitoring
- DNS-based service discovery
- KV store for configuration

**Integration**:
- Nomad automatically registers services
- Traefik discovers services via Consul
- Health checks trigger restarts

### 4. Routing Layer (Traefik)

**Responsibilities**:
- HTTPS termination (Let's Encrypt)
- Request routing based on Host header
- Load balancing across instances
- Automatic SSL certificate renewal

**Configuration via Docker Labels**:
```
traefik.enable=true
traefik.http.routers.hello-world.rule=Host(`hello-world.cloudya.net`)
traefik.http.routers.hello-world.entrypoints=websecure
traefik.http.routers.hello-world.tls.certresolver=le-resolver
```

### 5. Secrets Management (Vault)

**Responsibilities**:
- Secure storage of credentials
- AppRole authentication for applications
- Dynamic secret generation
- Secret rotation

**Authentication Flow**:
1. Nomad injects `role_id` and `secret_id` from Vault
2. Application authenticates using AppRole
3. Receives time-limited token
4. Reads configuration from `secret/apps/hello-world/config`

**Vault Paths**:
- AppRole credentials: `secret/apps/hello-world/approle`
- Application config: `secret/apps/hello-world/config`
- Vault policy: `apps/hello-world-policy`

### 6. Observability Layer

#### Metrics (Prometheus)

**Scraping Configuration**:
```yaml
- job_name: 'hello-world'
  consul_sd_configs:
    - server: 'localhost:8500'
  relabel_configs:
    - source_labels: [__meta_consul_service]
      target_label: job
```

**Exposed Metrics**:
- Application: `http_requests_total`, `http_request_duration_seconds`
- Runtime: `nodejs_heap_size_total_bytes`, `process_cpu_user_seconds_total`
- Custom: `vault_operations_total`, `app_info`

#### Logs (Loki + Promtail)

**Log Flow**:
1. Application writes JSON logs to stdout
2. Docker captures container logs
3. Promtail scrapes Docker logs
4. Logs sent to Loki
5. Queryable in Grafana

**Log Format**:
```json
{
  "level": "info",
  "time": "2025-01-17T10:30:45.123Z",
  "req": {
    "method": "GET",
    "url": "/",
    "id": "abc123"
  },
  "res": {
    "statusCode": 200
  },
  "responseTime": 5
}
```

## Data Flow

### Request Flow

```
1. Client Request
   └─> HTTPS (443) to hello-world.cloudya.net

2. Traefik
   ├─> SSL Termination
   ├─> Host-based routing
   └─> Forward to backend (Consul service)

3. Consul
   ├─> DNS resolution (hello-world.service.consul)
   ├─> Health check validation
   └─> Return healthy instance IP:port

4. Application (Container)
   ├─> Receive HTTP request on port 8080
   ├─> Log request (Pino)
   ├─> Process request
   ├─> Emit metrics (Prometheus)
   └─> Return response

5. Response Flow
   └─> Container → Traefik → Client
```

### Startup Flow

```
1. Nomad schedules container
   └─> Pull image from registry

2. Container starts
   ├─> Nomad injects environment variables
   └─> Nomad injects Vault credentials via template

3. Application initialization
   ├─> Load environment configuration
   ├─> Authenticate with Vault (AppRole)
   ├─> Read configuration from Vault
   └─> Initialize metrics registry

4. HTTP server starts
   └─> Listen on port 8080

5. Service registration
   ├─> Nomad registers service in Consul
   ├─> Health checks begin
   └─> Traefik discovers service

6. Ready to serve traffic
   └─> /ready endpoint returns 200
```

### Secrets Flow

```
1. Vault Setup (one-time)
   ├─> Create AppRole
   ├─> Create policy (apps/hello-world-policy)
   └─> Store credentials in 1Password

2. Deployment
   ├─> Admin stores role_id/secret_id in Vault
   └─> Nomad deployment references Vault path

3. Container Startup
   ├─> Nomad reads secret/apps/hello-world/approle
   ├─> Injects VAULT_ROLE_ID and VAULT_SECRET_ID as env vars
   └─> Container starts with credentials

4. Application Runtime
   ├─> App uses role_id/secret_id to authenticate
   ├─> Receives Vault token (TTL: 1 hour)
   ├─> Reads configuration
   └─> Token automatically renewed before expiry
```

## Deployment Architecture

### Build Pipeline

```
1. Git Push
   └─> GitHub Actions triggered

2. Test Phase
   ├─> Lint code (ESLint)
   ├─> Run tests (Jest)
   └─> Build Docker image

3. Build Phase (on main branch)
   ├─> Build multi-stage Docker image
   ├─> Tag with commit SHA
   ├─> Tag with 'latest'
   └─> Push to registry.cloudya.net

4. Deploy Phase
   ├─> Validate Nomad job definition
   ├─> Submit deployment to Nomad
   ├─> Nomad creates canary allocation
   ├─> Health checks validate canary
   ├─> Auto-promote if healthy
   └─> Auto-revert if unhealthy
```

### High Availability

**Current**: Single instance
**Scaling to HA**:

```hcl
group "app" {
  count = 3  # Multiple instances
  
  # Spread across failure domains
  spread {
    attribute = "${node.datacenter}"
    target "dc1" { percent = 50 }
    target "dc2" { percent = 50 }
  }
}
```

**Benefits**:
- Zero-downtime deployments
- Load distribution
- Fault tolerance
- Geographic distribution

## Security Architecture

### Defense in Depth

1. **Network Layer**
   - HTTPS only (TLS 1.2+)
   - Traefik terminates SSL
   - Internal services not exposed

2. **Container Layer**
   - Non-root user (UID 1001)
   - Read-only filesystem (except /tmp)
   - Minimal attack surface (alpine)
   - No shell access

3. **Application Layer**
   - No hardcoded secrets
   - Input validation
   - Error handling without info leaks
   - Security headers

4. **Secrets Layer**
   - Vault for all credentials
   - Short-lived tokens
   - Automatic rotation
   - Audit logging

### Trust Boundaries

```
Internet (Untrusted)
    │
    ▼
Traefik (TLS termination, rate limiting)
    │
    ▼
Application Container (Isolated, non-root)
    │
    ▼
Vault (Authenticated, audited)
```

## Performance Considerations

### Resource Limits

```hcl
resources {
  cpu    = 200   # 0.2 CPU cores
  memory = 256   # 256 MB RAM
}
```

**Typical Usage**:
- Idle: ~50 MB RAM, 0% CPU
- Under load (100 req/s): ~150 MB RAM, 50% CPU

### Scaling Triggers

Consider scaling when:
- CPU usage > 70% sustained
- Memory usage > 80%
- Request latency > 500ms (p95)
- Error rate > 1%

### Optimization Opportunities

1. **Connection Pooling**: Reuse Vault client connections
2. **Caching**: Cache Vault configuration (with TTL)
3. **Async I/O**: Non-blocking operations for Vault calls
4. **Compression**: Enable gzip for responses
5. **CDN**: Add CloudFlare in front of Traefik

## Future Enhancements

### Database Integration

```
Application → PostgreSQL (via Vault dynamic credentials)
```

### Message Queue Integration

```
Application → RabbitMQ/Redis → Background Workers
```

### Distributed Tracing

```
Application → OpenTelemetry → Jaeger
```

### Service Mesh

```
Application ← Consul Connect ← mTLS ← Other Services
```

## Troubleshooting Architecture

### Common Issues

1. **502 Bad Gateway**
   - Check: Consul service registration
   - Check: Container is running
   - Check: Traefik configuration

2. **Vault Authentication Failure**
   - Check: AppRole credentials in Vault
   - Check: Nomad template injection
   - Check: Vault policy permissions

3. **Metrics Not Scraped**
   - Check: Prometheus service tags
   - Check: /metrics endpoint accessible
   - Check: Prometheus configuration

### Monitoring Points

```
External → Traefik → Application → Vault
   │         │           │           │
   └─────────┴───────────┴───────────┴──→ Grafana
```

Monitor at each layer:
- External: Uptime monitoring
- Traefik: Request rates, errors
- Application: Latency, errors, custom metrics
- Vault: Authentication success/failure

## References

- [Nomad Architecture](https://www.nomadproject.io/docs/internals/architecture)
- [Consul Architecture](https://www.consul.io/docs/architecture)
- [Vault Architecture](https://www.vaultproject.io/docs/internals/architecture)
- [Traefik Architecture](https://doc.traefik.io/traefik/getting-started/concepts/)
