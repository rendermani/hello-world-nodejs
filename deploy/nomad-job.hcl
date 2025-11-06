/**
 * Nomad Job Definition - Hello World Application
 *
 * Production-ready job with:
 * - Traefik integration (HTTPS with Let's Encrypt)
 * - Vault integration (AppRole credentials)
 * - Consul service registration
 * - Prometheus metrics scraping
 * - Health checks
 * - Resource limits
 * - Update strategies
 */

variable "app_name" {
  type        = string
  default     = "hello-world"
  description = "Application name"
}

variable "image_tag" {
  type        = string
  default     = "latest"
  description = "Docker image tag"
}

variable "domain" {
  type        = string
  default     = "cloudya.net"
  description = "Base domain for routing"
}

variable "count" {
  type        = number
  default     = 1
  description = "Number of instances"
}

variable "registry" {
  type        = string
  default     = "registry.cloudya.net"
  description = "Docker registry"
}

job "hello-world" {
  datacenters = ["dc1"]
  type        = "service"
  
  # Update strategy - rolling deployment with health checks
  update {
    max_parallel      = 1
    min_healthy_time  = "10s"
    healthy_deadline  = "5m"
    progress_deadline = "10m"
    auto_revert       = true
    auto_promote      = true
    canary            = 1
  }
  
  group "app" {
    count = var.count
    
    # Network configuration
    network {
      port "http" {
        to = 8080
      }
    }
    
    # Restart policy
    restart {
      attempts = 3
      interval = "5m"
      delay    = "15s"
      mode     = "fail"
    }
    
    # Service registration in Consul with Traefik integration
    service {
      name = var.app_name
      port = "http"
      
      tags = [
        # Traefik routing
        "traefik.enable=true",
        "traefik.http.routers.${var.app_name}.rule=Host(`${var.app_name}.${var.domain}`)",
        "traefik.http.routers.${var.app_name}.entrypoints=websecure",
        "traefik.http.routers.${var.app_name}.tls.certresolver=le-resolver",
        
        # Prometheus scraping
        "prometheus.io/scrape=true",
        "prometheus.io/port=8080",
        "prometheus.io/path=/metrics",
        
        # Service metadata
        "version=${var.image_tag}",
      ]
      
      # Health check - liveness probe
      check {
        name     = "http-health"
        type     = "http"
        path     = "/health"
        interval = "10s"
        timeout  = "2s"
        
        check_restart {
          limit           = 3
          grace           = "10s"
          ignore_warnings = false
        }
      }
      
      # Readiness check
      check {
        name     = "http-ready"
        type     = "http"
        path     = "/ready"
        interval = "10s"
        timeout  = "2s"
      }
    }
    
    # Application task
    task "app" {
      driver = "docker"
      
      # Docker configuration
      config {
        image = "${var.registry}/${var.app_name}:${var.image_tag}"
        ports = ["http"]
        
        # Security: Force pull to ensure latest image
        force_pull = true
        
        # Logging configuration
        logging {
          type = "json-file"
          config {
            max-size = "10m"
            max-file = "3"
          }
        }
      }
      
      # Vault integration
      vault {
        policies      = ["apps/${var.app_name}-policy"]
        change_mode   = "restart"
        change_signal = "SIGTERM"
      }
      
      # Inject Vault credentials as environment variables
      template {
        data = <<EOH
{{- with secret "secret/data/apps/hello-world/approle" -}}
VAULT_ROLE_ID="{{ .Data.data.role_id }}"
VAULT_SECRET_ID="{{ .Data.data.secret_id }}"
{{- end -}}
EOH
        destination = "secrets/vault.env"
        env         = true
        change_mode = "restart"
      }
      
      # Static environment variables
      env {
        PORT       = "${NOMAD_PORT_http}"
        APP_NAME   = "${var.app_name}"
        VAULT_ADDR = "https://vault.cloudya.net"
        LOG_LEVEL  = "info"
        NODE_ENV   = "production"
      }
      
      # Resource limits
      resources {
        cpu    = 200  # MHz
        memory = 256  # MB
      }
      
      # Task lifecycle
      kill_timeout = "30s"
      kill_signal  = "SIGTERM"
    }
  }
}
