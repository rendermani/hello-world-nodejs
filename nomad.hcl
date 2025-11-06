# Hello-World Node.js Application with OpenTelemetry Tracing
# Purpose: Reference implementation demonstrating OTel instrumentation, Vault integration, and Traefik routing
# Reference: docs/Tracing-Guide.md, docs/Services/Otel-Collector/Integration.md

job "hello-world-nodejs" {
  datacenters = ["cloudya"]
  region      = "global"
  type        = "service"
  priority    = 50

  # Update strategy
  update {
    stagger      = "30s"
    max_parallel = 1
    health_check = "checks"
    min_healthy_time = "30s"
    healthy_deadline = "5m"
    progress_deadline = "10m"
    auto_revert = true
    canary = 0
  }

  # Constraint placement
  constraint {
    attribute = "${attr.kernel.name}"
    value     = "linux"
  }

  group "app" {
    count = 1

    # Graceful shutdown
    shutdown_delay = "5s"

    # Network configuration
    network {
      port "http" {
        to = 8080  # Container port
      }
    }

    # Consul service registration
    service {
      name     = "hello-world-nodejs"
      port     = "http"
      provider = "consul"

      tags = [
        # Traefik routing configuration
        "traefik.enable=true",
        "traefik.http.routers.hello-nodejs.rule=Host(`hello.cloudya.net`)",
        "traefik.http.routers.hello-nodejs.entrypoints=websecure",
        "traefik.http.routers.hello-nodejs.tls=true",
        "traefik.http.routers.hello-nodejs.tls.certresolver=le-resolver",

        # Security headers
        "traefik.http.routers.hello-nodejs.middlewares=security-headers@file",

        # Service metadata
        "otel-instrumented",
        "nodejs",
        "production",
        "reference-app"
      ]

      meta {
        version = "1.0.0"
        env = "production"
        instrumentation = "opentelemetry"
        language = "nodejs"
      }

      # Health check
      check {
        name     = "http-health"
        type     = "http"
        path     = "/health"
        interval = "30s"
        timeout  = "5s"

        check_restart {
          limit = 3
          grace = "30s"
          ignore_warnings = false
        }
      }

      # Application readiness check
      check {
        name     = "http-ready"
        type     = "http"
        path     = "/ready"
        interval = "10s"
        timeout  = "3s"
      }
    }

    # Application task
    task "app" {
      driver = "docker"

      # Vault integration for secrets (JWT Workload Identity)
      # Uses Nomad workload identity to authenticate with Vault
      # Vault JWT role "hello-world" bound to nomad_job_id claim
      vault {
        role = "hello-world"  # JWT role for workload identity authentication
        policies = ["hello-world-policy"]
        change_mode = "restart"
        env = true
      }

      # Environment variables template from Vault
      template {
        data = <<EOH
{{- with secret "secret/data/apps/hello-world" -}}
# Application secrets
VAULT_ADDR={{ .Data.data.vault_addr }}
VAULT_ROLE_ID={{ .Data.data.role_id }}
VAULT_SECRET_ID={{ .Data.data.secret_id }}
APP_SECRET={{ .Data.data.app_secret }}
{{- end }}

{{- with secret "secret/data/registry/ghcr" -}}
# GHCR authentication for private image pull
GHCR_USERNAME={{ .Data.data.username }}
GHCR_TOKEN={{ .Data.data.token }}
{{- end }}
EOH
        destination = "secrets/app.env"
        change_mode = "restart"
        env = true
      }

      # Docker configuration
      config {
        image = "ghcr.io/rendermani/hello-world-nodejs:latest"

        # Pull from GitHub Container Registry (private)
        force_pull = true

        # Authentication for private GHCR (credentials from Vault)
        auth {
          username = "${GHCR_USERNAME}"
          password = "${GHCR_TOKEN}"
        }

        ports = ["http"]

        # Container labels
        labels {
          service = "hello-world-nodejs"
          version = "1.0.0"
          instrumentation = "opentelemetry"
        }
      }

      # OpenTelemetry environment variables
      env {
        # Service identity
        NODE_ENV = "production"
        SERVICE_NAME = "hello-world"
        SERVICE_VERSION = "1.0.0"

        # OpenTelemetry configuration
        OTEL_TRACING_ENABLED = "true"
        OTEL_SERVICE_NAME = "hello-world"
        OTEL_SERVICE_VERSION = "1.0.0"
        OTEL_EXPORTER_OTLP_ENDPOINT = "http://otel-collector.service.consul:4318/v1/traces"
        OTEL_EXPORTER_OTLP_PROTOCOL = "http/protobuf"
        OTEL_LOG_LEVEL = "info"

        # Resource attributes
        OTEL_RESOURCE_ATTRIBUTES = "service.name=hello-world,service.version=1.0.0,deployment.environment=production,service.namespace=cloudya"

        # Performance tuning
        NODE_OPTIONS = "--max-old-space-size=256"

        # Application configuration
        PORT = "8080"
        LOG_LEVEL = "info"
        LOG_FORMAT = "json"

        # Prometheus metrics
        METRICS_ENABLED = "true"
        METRICS_PORT = "8080"
        METRICS_PATH = "/metrics"
      }

      # Resource allocation
      resources {
        cpu    = 200  # MHz
        memory = 256  # MB

        # Allow memory bursting
        memory_max = 512  # MB
      }

      # Service lifecycle
      kill_timeout = "30s"
      kill_signal = "SIGTERM"

      # Restart policy
      restart {
        attempts = 3
        interval = "5m"
        delay    = "25s"
        mode     = "fail"
      }

      # Logs configuration
      logs {
        max_files     = 10
        max_file_size = 10  # MB
      }
    }

    # Group restart policy
    restart {
      attempts = 5
      interval = "10m"
      delay    = "25s"
      mode     = "fail"
    }

    # Reschedule on node failure
    reschedule {
      attempts  = 3
      interval  = "10m"
      delay     = "30s"
      delay_function = "exponential"
      max_delay = "10m"
      unlimited = false
    }

    # Migration strategy
    migrate {
      max_parallel     = 1
      health_check     = "checks"
      min_healthy_time = "30s"
      healthy_deadline = "5m"
    }
  }
}

# ═══════════════════════════════════════════════════════════════════════════════
# DEPLOYMENT WORKFLOW
# ═══════════════════════════════════════════════════════════════════════════════
#
# 1. BUILD DOCKER IMAGE:
#    cd apps/hello-world
#    docker build -t hello-world-nodejs:latest .
#
# 2. SETUP VAULT SECRETS:
#    ansible-playbook -i inventories/production/hosts.yml \
#      playbooks/production/vault/setup-hello-world.yml
#
# 3. DEPLOY:
#    ansible-playbook -i inventories/production/hosts.yml \
#      playbooks/production/services/deploy-hello-world-nodejs.yml
#
# 4. VERIFY TRACES:
#    - Send test request: curl https://hello.cloudya.net
#    - Check Jaeger UI: https://jaeger.cloudya.net
#    - Search for service: hello-world
#    - Verify traces appear with Vault operation spans
#
# 5. TEST ENDPOINTS:
#    curl https://hello.cloudya.net                # Main page
#    curl https://hello.cloudya.net/health         # Health check
#    curl https://hello.cloudya.net/ready          # Readiness check
#    curl https://hello.cloudya.net/metrics        # Prometheus metrics
#    curl https://hello.cloudya.net/traces         # OTel tracing status
#    curl https://hello.cloudya.net/vault          # Vault integration test
#
# ═══════════════════════════════════════════════════════════════════════════════
