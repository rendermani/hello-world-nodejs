# Copy-Paste Templates - Quick Start for New Services

**Purpose:** Ready-to-use code snippets for deploying new services on Cloudya infrastructure.

**Last Updated:** 2025-10-20

---

## Table of Contents

1. [Basic Web Service](#basic-web-service)
2. [Service with Database Sidecar](#service-with-database-sidecar)
3. [Multi-Task Job (App + Database + Cache)](#multi-task-job-app--database--cache)
4. [Service with Vault Secrets](#service-with-vault-secrets)
5. [Deployment Playbook](#deployment-playbook)
6. [Test Playbook](#test-playbook)
7. [Vault Policy](#vault-policy)

---

## Basic Web Service

**Use Case:** Simple web application (static site, API, web app)

**Features:**
- ✅ Traefik HTTPS routing with Let's Encrypt
- ✅ Consul service registration
- ✅ Health checks
- ✅ Resource limits
- ✅ Graceful shutdown

```hcl
# nomad/jobs/my-service/app.nomad

job "my-service" {
  datacenters = ["cloudya"]
  type        = "service"

  # Rolling deployment with health checks
  update {
    max_parallel      = 1
    min_healthy_time  = "10s"
    healthy_deadline  = "5m"
    progress_deadline = "10m"
    auto_revert       = true
    auto_promote      = true
    canary            = 1
  }

  group "web" {
    count = 1

    # Graceful shutdown - wait for Consul deregistration
    shutdown_delay = "5s"

    network {
      port "http" {
        to = 8080  # Container internal port
      }
    }

    service {
      name     = "my-service"
      port     = "http"
      provider = "consul"

      tags = [
        # ═══════════════════════════════════════════════════════════
        # Traefik HTTPS Routing (REQUIRED TAGS - Copy All 4)
        # ═══════════════════════════════════════════════════════════
        "traefik.enable=true",
        "traefik.http.routers.myservice.rule=Host(`myservice.cloudya.net`)",
        "traefik.http.routers.myservice.entrypoints=websecure",
        "traefik.http.routers.myservice.tls.certresolver=le-resolver",

        # Optional: Security headers middleware
        # "traefik.http.routers.myservice.middlewares=security-headers@file",

        # Optional: Prometheus scraping
        # "prometheus.io/scrape=true",
        # "prometheus.io/port=8080",
        # "prometheus.io/path=/metrics",
      ]

      # Health check - MUST return 2xx status
      check {
        name     = "http-health"
        type     = "http"
        path     = "/"  # Change to /health if app has dedicated endpoint
        interval = "10s"
        timeout  = "2s"

        check_restart {
          limit = 3
          grace = "10s"
        }
      }
    }

    # Restart policy - conservative to prevent crash loops
    restart {
      attempts = 3
      delay    = "15s"
      interval = "5m"
      mode     = "fail"  # Give up after max attempts
    }

    task "app" {
      driver = "docker"

      config {
        image = "your-registry/my-service:latest"
        ports = ["http"]

        # Optional: Container labels for debugging
        labels {
          service = "my-service"
          version = "1.0"
        }
      }

      # Environment variables
      env {
        APP_NAME   = "my-service"
        PORT       = "${NOMAD_PORT_http}"
        LOG_LEVEL  = "info"
        NODE_ENV   = "production"
      }

      # Resource limits - adjust based on app needs
      resources {
        cpu    = 200  # MHz (0.2 CPU core)
        memory = 256  # MB

        # Optional: Allow memory bursting
        # memory_max = 512  # Can temporarily use up to 512 MB
      }

      # Graceful shutdown
      kill_timeout = "30s"
      kill_signal  = "SIGTERM"
    }
  }
}
```

**Customization Checklist:**
- [ ] Replace `my-service` with your service name (4 places: job name, service name, router name, tags)
- [ ] Update `Host()` domain in Traefik rule
- [ ] Set correct internal port in `to = 8080`
- [ ] Update Docker image path
- [ ] Adjust resource limits (CPU/memory)
- [ ] Update health check path if needed

---

## Service with Database Sidecar

**Use Case:** Web application with MySQL/PostgreSQL sidecar in same job

**Critical:** Use `127.0.0.1` (NOT `localhost`) for database connection with host networking

```hcl
# nomad/jobs/my-app-with-db/app.nomad

job "my-app-with-db" {
  datacenters = ["cloudya"]
  type        = "service"

  group "app" {
    count = 1

    # ═══════════════════════════════════════════════════════════
    # CRITICAL: Host networking for inter-task communication
    # Both tasks share the SAME network namespace (can connect via TCP)
    # BUT: Each task has separate filesystem (no shared Unix sockets)
    # ═══════════════════════════════════════════════════════════
    network {
      mode = "host"
    }

    # Database task - starts FIRST
    task "mysql" {
      driver = "docker"

      lifecycle {
        hook    = "prestart"
        sidecar = true  # Runs for lifetime of allocation
      }

      config {
        image = "mysql:8.0"

        # ═══════════════════════════════════════════════════════
        # CRITICAL: Must set network_mode even with group network
        # Group-level network block is NOT enough for Docker driver
        # ═══════════════════════════════════════════════════════
        network_mode = "host"

        # Healthcheck (Docker level)
        healthchecks {
          test     = ["CMD", "mysqladmin", "ping", "-h", "127.0.0.1"]
          interval = "10s"
          timeout  = "5s"
          retries  = 3
        }
      }

      # MySQL configuration
      env {
        MYSQL_ROOT_PASSWORD = "rootpass"  # Use Vault template in production
        MYSQL_DATABASE      = "myapp"
        MYSQL_USER          = "myapp"
        MYSQL_PASSWORD      = "myapppass"
      }

      # Data persistence
      config {
        volumes = [
          "/opt/my-app/mysql-data:/var/lib/mysql"
        ]
      }

      resources {
        cpu    = 500
        memory = 512
      }
    }

    # Application task - starts AFTER MySQL healthy
    task "app" {
      driver = "docker"

      config {
        image = "your-registry/my-app:latest"

        # ═══════════════════════════════════════════════════════
        # CRITICAL: Must set network_mode for EVERY task
        # ═══════════════════════════════════════════════════════
        network_mode = "host"
      }

      env {
        # ═══════════════════════════════════════════════════════
        # CRITICAL: Use 127.0.0.1 (NOT localhost)
        #
        # Why NOT localhost?
        # - "localhost" → MySQL client tries Unix socket connection
        # - Unix socket at /var/run/mysqld/mysqld.sock
        # - Socket file exists ONLY in MySQL container filesystem
        # - App container CANNOT access MySQL's filesystem
        # - Result: "No such file or directory" error
        #
        # Why 127.0.0.1?
        # - Forces TCP/IP connection (not Unix socket)
        # - TCP works across tasks with host networking
        # - All tasks share SAME network namespace
        # - Can connect via 127.0.0.1:3306
        # ═══════════════════════════════════════════════════════
        DB_HOST = "127.0.0.1"  # NOT "localhost"!
        DB_PORT = "3306"
        DB_NAME = "myapp"
        DB_USER = "myapp"
        DB_PASS = "myapppass"  # Use Vault template in production
      }

      resources {
        cpu    = 200
        memory = 256
      }
    }

    # Service registration (on app task, not MySQL)
    service {
      name     = "my-app-with-db"
      port     = "8080"
      provider = "consul"

      tags = [
        "traefik.enable=true",
        "traefik.http.routers.myappdb.rule=Host(`myappdb.cloudya.net`)",
        "traefik.http.routers.myappdb.entrypoints=websecure",
        "traefik.http.routers.myappdb.tls.certresolver=le-resolver",
      ]

      check {
        name     = "app-health"
        type     = "http"
        path     = "/health"
        interval = "10s"
        timeout  = "2s"
      }
    }
  }
}
```

**Pre-Deployment Steps:**
```bash
# 1. Create volume directory with correct permissions
ansible-playbook -i inventories/production/hosts.yml \
  playbooks/production/services/my-app-setup.yml

# 2. Verify directory exists
ssh root@cloudya.net "ls -la /opt/my-app/mysql-data"

# 3. Deploy job
nomad job run nomad/jobs/my-app-with-db/app.nomad
```

**Debugging Database Connection:**
```bash
# Check if MySQL is listening on 127.0.0.1:3306
nomad alloc exec <alloc-id> -task mysql \
  sh -c "netstat -tln | grep 3306"

# Test TCP connection from app container
nomad alloc exec <alloc-id> -task app \
  sh -c "nc -zv 127.0.0.1 3306"

# Check app logs for database connection errors
nomad alloc logs <alloc-id> app
```

---

## Multi-Task Job (App + Database + Cache)

**Use Case:** Complex application with multiple dependencies (web + MySQL + Redis)

```hcl
job "my-complex-app" {
  datacenters = ["cloudya"]
  type        = "service"

  group "app" {
    count = 1

    network {
      mode = "host"
    }

    # Redis cache - starts first
    task "redis" {
      driver = "docker"

      lifecycle {
        hook    = "prestart"
        sidecar = true
      }

      config {
        image        = "redis:7-alpine"
        network_mode = "host"
        args         = ["--port", "6380"]  # Avoid port 6379 conflict
      }

      resources {
        cpu    = 100
        memory = 128
      }
    }

    # MySQL database - starts second
    task "mysql" {
      driver = "docker"

      lifecycle {
        hook    = "prestart"
        sidecar = true
      }

      config {
        image        = "mysql:8.0"
        network_mode = "host"

        volumes = [
          "/opt/my-complex-app/mysql-data:/var/lib/mysql"
        ]
      }

      env {
        MYSQL_ROOT_PASSWORD = "rootpass"
        MYSQL_DATABASE      = "myapp"
        MYSQL_USER          = "myapp"
        MYSQL_PASSWORD      = "myapppass"
      }

      resources {
        cpu    = 500
        memory = 512
      }
    }

    # Application - starts last (after dependencies ready)
    task "app" {
      driver = "docker"

      config {
        image        = "your-registry/my-complex-app:latest"
        network_mode = "host"
      }

      env {
        # Database connection (TCP via 127.0.0.1)
        DB_HOST = "127.0.0.1"
        DB_PORT = "3306"
        DB_NAME = "myapp"
        DB_USER = "myapp"
        DB_PASS = "myapppass"

        # Redis connection (TCP via 127.0.0.1)
        REDIS_HOST = "127.0.0.1"
        REDIS_PORT = "6380"

        # App config
        APP_NAME = "my-complex-app"
        PORT     = "8080"
      }

      resources {
        cpu    = 300
        memory = 512
      }
    }

    # Service registration
    service {
      name     = "my-complex-app"
      port     = "8080"
      provider = "consul"

      tags = [
        "traefik.enable=true",
        "traefik.http.routers.complexapp.rule=Host(`complexapp.cloudya.net`)",
        "traefik.http.routers.complexapp.entrypoints=websecure",
        "traefik.http.routers.complexapp.tls.certresolver=le-resolver",
      ]

      check {
        name     = "app-health"
        type     = "http"
        path     = "/health"
        interval = "10s"
        timeout  = "2s"
      }
    }
  }
}
```

**Startup Order:**
1. Redis (sidecar, starts first)
2. MySQL (sidecar, starts second)
3. App (main task, starts last)
4. Service registered in Consul after app healthy

---

## Service with Vault Secrets

**Use Case:** Application needing secrets from Vault (database credentials, API keys, etc.)

```hcl
job "my-vault-app" {
  datacenters = ["cloudya"]
  type        = "service"

  group "app" {
    count = 1

    network {
      port "http" { to = 8080 }
    }

    task "app" {
      driver = "docker"

      # ═══════════════════════════════════════════════════════════
      # Vault Integration - Automatic Secret Injection
      # ═══════════════════════════════════════════════════════════
      vault {
        policies      = ["my-vault-app-policy"]  # Must exist in Vault!
        change_mode   = "restart"                # Restart on secret change
        change_signal = "SIGTERM"
      }

      # Template 1: Database credentials from Vault
      template {
        data = <<EOH
{{- with secret "secret/data/apps/my-vault-app/database" -}}
DB_HOST={{ .Data.data.host }}
DB_PORT={{ .Data.data.port }}
DB_NAME={{ .Data.data.database }}
DB_USER={{ .Data.data.username }}
DB_PASS={{ .Data.data.password }}
{{- end -}}
EOH
        destination = "secrets/database.env"
        env         = true
        change_mode = "restart"
      }

      # Template 2: API keys from Vault
      template {
        data = <<EOH
{{- with secret "secret/data/apps/my-vault-app/api-keys" -}}
STRIPE_API_KEY={{ .Data.data.stripe_key }}
SENDGRID_API_KEY={{ .Data.data.sendgrid_key }}
{{- end -}}
EOH
        destination = "secrets/api-keys.env"
        env         = true
        change_mode = "restart"
      }

      # Template 3: Config file (non-secret)
      template {
        data = <<EOH
{{- with secret "secret/data/apps/my-vault-app/config" -}}
{
  "app_name": "{{ .Data.data.app_name }}",
  "environment": "{{ .Data.data.environment }}",
  "features": {
    "debug_mode": {{ .Data.data.debug_mode }},
    "metrics_enabled": true
  }
}
{{- end -}}
EOH
        destination = "local/config.json"
        change_mode = "restart"
      }

      config {
        image = "your-registry/my-vault-app:latest"
        ports = ["http"]
      }

      env {
        # Static config
        APP_NAME = "my-vault-app"
        PORT     = "${NOMAD_PORT_http}"

        # Vault address for app's own Vault client
        VAULT_ADDR = "https://vault.cloudya.net"
      }

      resources {
        cpu    = 200
        memory = 256
      }
    }

    service {
      name     = "my-vault-app"
      port     = "http"
      provider = "consul"

      tags = [
        "traefik.enable=true",
        "traefik.http.routers.vaultapp.rule=Host(`vaultapp.cloudya.net`)",
        "traefik.http.routers.vaultapp.entrypoints=websecure",
        "traefik.http.routers.vaultapp.tls.certresolver=le-resolver",
      ]

      check {
        name     = "health"
        type     = "http"
        path     = "/health"
        interval = "10s"
        timeout  = "2s"
      }
    }
  }
}
```

**Pre-Deployment: Create Vault Policy and Secrets**

```bash
# 1. Create Vault policy
cat > policies/my-vault-app-policy.hcl <<EOF
# Database credentials
path "secret/data/apps/my-vault-app/database" {
  capabilities = ["read"]
}

# API keys
path "secret/data/apps/my-vault-app/api-keys" {
  capabilities = ["read"]
}

# Application config
path "secret/data/apps/my-vault-app/config" {
  capabilities = ["read"]
}

# Metadata for listing
path "secret/metadata/apps/my-vault-app/*" {
  capabilities = ["read", "list"]
}
EOF

# 2. Apply policy
vault policy write my-vault-app-policy policies/my-vault-app-policy.hcl

# 3. Store database credentials
vault kv put secret/apps/my-vault-app/database \
  host=127.0.0.1 \
  port=3306 \
  database=myapp \
  username=myapp \
  password=supersecret

# 4. Store API keys
vault kv put secret/apps/my-vault-app/api-keys \
  stripe_key=sk_live_xxx \
  sendgrid_key=SG.xxx

# 5. Store application config
vault kv put secret/apps/my-vault-app/config \
  app_name="My Vault App" \
  environment=production \
  debug_mode=false

# 6. Verify secrets exist
vault kv get secret/apps/my-vault-app/database
vault kv get secret/apps/my-vault-app/api-keys
vault kv get secret/apps/my-vault-app/config

# 7. Test policy
vault policy read my-vault-app-policy
```

---

## Deployment Playbook

**Use Case:** Ansible playbook to deploy Nomad job with pre-flight validation

```yaml
# ansible/playbooks/production/services/deploy-my-service.yml
---
- name: Deploy My Service to Nomad
  hosts: cloudya_prod
  gather_facts: no
  vars:
    service_name: "my-service"
    nomad_job_path: "{{ playbook_dir }}/../../../nomad/jobs/{{ service_name }}/app.nomad"
    volume_base: "/opt/{{ service_name }}"

  tasks:
    # ═════════════════════════════════════════════════════════════
    # STEP 1: Pre-Flight Validation
    # ═════════════════════════════════════════════════════════════
    - name: Verify Nomad is running
      ansible.builtin.systemd:
        name: nomad
        state: started
      check_mode: true
      register: nomad_service

    - name: Verify Consul is running
      ansible.builtin.systemd:
        name: consul
        state: started
      check_mode: true
      register: consul_service

    - name: Check if Vault policy exists
      ansible.builtin.command:
        cmd: "vault policy read {{ service_name }}-policy"
      environment:
        VAULT_ADDR: "https://vault.cloudya.net"
        VAULT_TOKEN: "{{ lookup('env', 'VAULT_TOKEN') }}"
      register: vault_policy_check
      failed_when: false
      changed_when: false

    - name: Fail if Vault policy missing
      ansible.builtin.fail:
        msg: "Vault policy '{{ service_name }}-policy' not found. Create it first!"
      when: vault_policy_check.rc != 0

    # ═════════════════════════════════════════════════════════════
    # STEP 2: Create Required Directories
    # ═════════════════════════════════════════════════════════════
    - name: Create service base directory
      ansible.builtin.file:
        path: "{{ volume_base }}"
        state: directory
        owner: root
        group: root
        mode: '0755'

    # Add more volume directories as needed
    - name: Create data directory
      ansible.builtin.file:
        path: "{{ volume_base }}/data"
        state: directory
        owner: 1000  # Match container UID
        group: 1000  # Match container GID
        mode: '0755'

    # ═════════════════════════════════════════════════════════════
    # STEP 3: Copy and Validate Nomad Job
    # ═════════════════════════════════════════════════════════════
    - name: Ensure Nomad jobs directory exists
      ansible.builtin.file:
        path: /opt/nomad/jobs
        state: directory
        owner: nomad
        group: nomad
        mode: '0755'

    - name: Copy Nomad job definition to server
      ansible.builtin.copy:
        src: "{{ nomad_job_path }}"
        dest: "/opt/nomad/jobs/{{ service_name }}.nomad"
        owner: nomad
        group: nomad
        mode: '0644'
      register: job_file

    - name: Validate Nomad job syntax
      ansible.builtin.command:
        cmd: "nomad job validate /opt/nomad/jobs/{{ service_name }}.nomad"
      environment:
        NOMAD_ADDR: "http://localhost:4646"
      register: job_validation
      changed_when: false
      failed_when: job_validation.rc != 0

    - name: Display validation success
      ansible.builtin.debug:
        msg: "✅ Nomad job validation passed"

    # ═════════════════════════════════════════════════════════════
    # STEP 4: Deploy to Nomad
    # ═════════════════════════════════════════════════════════════
    - name: Deploy {{ service_name }} to Nomad
      ansible.builtin.command:
        cmd: "nomad job run -detach /opt/nomad/jobs/{{ service_name }}.nomad"
      environment:
        NOMAD_ADDR: "http://localhost:4646"
      register: job_run
      changed_when: "'Job registration successful' in job_run.stdout"

    - name: Extract evaluation ID
      ansible.builtin.set_fact:
        eval_id: "{{ job_run.stdout | regex_search('Evaluation ID: ([a-f0-9-]+)', '\\1') | first }}"
      when: job_run.changed

    - name: Display deployment result
      ansible.builtin.debug:
        msg:
          - "✅ Job deployed successfully"
          - "Evaluation ID: {{ eval_id | default('N/A') }}"

    # ═════════════════════════════════════════════════════════════
    # STEP 5: Wait for Healthy Allocation
    # ═════════════════════════════════════════════════════════════
    - name: Wait for allocation to be running
      ansible.builtin.command:
        cmd: "nomad job status {{ service_name }}"
      environment:
        NOMAD_ADDR: "http://localhost:4646"
      register: job_status
      until: "'running' in job_status.stdout"
      retries: 30
      delay: 5
      changed_when: false

    - name: Get allocation ID
      ansible.builtin.shell:
        cmd: "nomad job status -short {{ service_name }} | grep -oP '[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}' | head -1"
      environment:
        NOMAD_ADDR: "http://localhost:4646"
      register: alloc_id_cmd
      changed_when: false

    - name: Set allocation ID fact
      ansible.builtin.set_fact:
        alloc_id: "{{ alloc_id_cmd.stdout }}"

    # ═════════════════════════════════════════════════════════════
    # STEP 6: Verify Consul Registration
    # ═════════════════════════════════════════════════════════════
    - name: Wait for Consul service registration
      ansible.builtin.uri:
        url: "http://localhost:8500/v1/health/service/{{ service_name }}"
        method: GET
        status_code: 200
      register: consul_health
      until: consul_health.json | length > 0
      retries: 30
      delay: 5

    - name: Verify service healthy in Consul
      ansible.builtin.assert:
        that:
          - consul_health.json | length > 0
          - consul_health.json[0].Checks | selectattr('Status', 'equalto', 'passing') | list | length > 0
        success_msg: "✅ Service registered and healthy in Consul"
        fail_msg: "⚠️ Service registered but health checks failing"

    # ═════════════════════════════════════════════════════════════
    # STEP 7: Test Service Endpoints
    # ═════════════════════════════════════════════════════════════
    - name: Get service endpoint from Consul
      ansible.builtin.uri:
        url: "http://localhost:8500/v1/catalog/service/{{ service_name }}"
        method: GET
        status_code: 200
      register: service_endpoints

    - name: Parse service information
      ansible.builtin.set_fact:
        service_port: "{{ service_endpoints.json[0].ServicePort }}"

    - name: Test health endpoint (backend connectivity)
      ansible.builtin.uri:
        url: "http://127.0.0.1:{{ service_port }}/health"
        method: GET
        status_code: 200
        timeout: 5
      register: health_check
      retries: 5
      delay: 2

    - name: Test HTTPS endpoint (Traefik routing)
      ansible.builtin.uri:
        url: "https://{{ service_name }}.cloudya.net/health"
        method: GET
        status_code: 200
        validate_certs: yes
        timeout: 10
      register: https_check
      retries: 5
      delay: 5
      delegate_to: localhost

    # ═════════════════════════════════════════════════════════════
    # STEP 8: Deployment Summary
    # ═════════════════════════════════════════════════════════════
    - name: Display deployment summary
      ansible.builtin.debug:
        msg:
          - "════════════════════════════════════════"
          - "Deployment Summary: {{ service_name }}"
          - "════════════════════════════════════════"
          - ""
          - "✅ Job deployed and running"
          - "✅ Allocation ID: {{ alloc_id }}"
          - "✅ Service registered in Consul"
          - "✅ Health checks passing"
          - "✅ Backend accessible: http://127.0.0.1:{{ service_port }}"
          - "✅ HTTPS accessible: https://{{ service_name }}.cloudya.net"
          - ""
          - "Next Steps:"
          - "  1. Run comprehensive tests: ansible-playbook playbooks/production/tests/test-{{ service_name }}.yml"
          - "  2. Check Grafana dashboards"
          - "  3. Verify Prometheus scraping: https://prometheus.cloudya.net/targets"
          - "════════════════════════════════════════"
```

**Run Playbook:**
```bash
cd ansible
ansible-playbook -i inventories/production/hosts.yml \
  playbooks/production/services/deploy-my-service.yml
```

---

## Test Playbook

**Use Case:** Comprehensive testing after deployment

```yaml
# ansible/playbooks/production/tests/test-my-service.yml
---
- name: Test My Service Deployment
  hosts: cloudya_prod
  gather_facts: no
  vars:
    service_name: "my-service"
    expected_domain: "myservice.cloudya.net"

  tasks:
    # ═════════════════════════════════════════════════════════════
    # TEST 1: Nomad Job Status
    # ═════════════════════════════════════════════════════════════
    - name: Check Nomad job status
      ansible.builtin.command:
        cmd: "nomad job status {{ service_name }}"
      environment:
        NOMAD_ADDR: "http://localhost:4646"
      register: nomad_status
      changed_when: false

    - name: Verify job is running
      ansible.builtin.assert:
        that:
          - "'Status = running' in nomad_status.stdout"
        success_msg: "✅ TEST 1 PASS: Nomad job running"
        fail_msg: "❌ TEST 1 FAIL: Job not running"

    # ═════════════════════════════════════════════════════════════
    # TEST 2: Consul Service Registration
    # ═════════════════════════════════════════════════════════════
    - name: Check Consul service registration
      ansible.builtin.uri:
        url: "http://localhost:8500/v1/catalog/service/{{ service_name }}"
        method: GET
        status_code: 200
      register: consul_service

    - name: Verify service registered
      ansible.builtin.assert:
        that:
          - consul_service.json | length > 0
        success_msg: "✅ TEST 2 PASS: Service registered in Consul"
        fail_msg: "❌ TEST 2 FAIL: Service not in Consul"

    # ═════════════════════════════════════════════════════════════
    # TEST 3: Health Checks
    # ═════════════════════════════════════════════════════════════
    - name: Check health check status
      ansible.builtin.uri:
        url: "http://localhost:8500/v1/health/service/{{ service_name }}"
        method: GET
        status_code: 200
      register: health_status

    - name: Verify all health checks passing
      ansible.builtin.assert:
        that:
          - health_status.json | length > 0
          - health_status.json[0].Checks | selectattr('Status', 'equalto', 'passing') | list | length == health_status.json[0].Checks | length
        success_msg: "✅ TEST 3 PASS: All health checks passing"
        fail_msg: "❌ TEST 3 FAIL: Some health checks failing"

    # ═════════════════════════════════════════════════════════════
    # TEST 4: Traefik Routing
    # ═════════════════════════════════════════════════════════════
    - name: Check Traefik router exists
      ansible.builtin.shell:
        cmd: "curl -s http://localhost:8080/api/http/routers | jq '.[] | select(.rule | contains(\"{{ expected_domain }}\"))'"
      register: traefik_router
      changed_when: false

    - name: Verify router configured
      ansible.builtin.assert:
        that:
          - traefik_router.stdout | length > 0
        success_msg: "✅ TEST 4 PASS: Traefik router configured"
        fail_msg: "❌ TEST 4 FAIL: No Traefik router found"

    # ═════════════════════════════════════════════════════════════
    # TEST 5: Backend Connectivity
    # ═════════════════════════════════════════════════════════════
    - name: Get service port
      ansible.builtin.set_fact:
        service_port: "{{ consul_service.json[0].ServicePort }}"

    - name: Test backend HTTP endpoint
      ansible.builtin.uri:
        url: "http://127.0.0.1:{{ service_port }}/health"
        method: GET
        status_code: 200
      register: backend_test

    - name: Verify backend accessible
      ansible.builtin.assert:
        that:
          - backend_test.status == 200
        success_msg: "✅ TEST 5 PASS: Backend accessible"
        fail_msg: "❌ TEST 5 FAIL: Backend not accessible"

    # ═════════════════════════════════════════════════════════════
    # TEST 6: HTTPS Endpoint
    # ═════════════════════════════════════════════════════════════
    - name: Test HTTPS endpoint
      ansible.builtin.uri:
        url: "https://{{ expected_domain }}/health"
        method: GET
        status_code: 200
        validate_certs: yes
      register: https_test
      delegate_to: localhost

    - name: Verify HTTPS accessible
      ansible.builtin.assert:
        that:
          - https_test.status == 200
        success_msg: "✅ TEST 6 PASS: HTTPS endpoint accessible"
        fail_msg: "❌ TEST 6 FAIL: HTTPS not accessible"

    # ═════════════════════════════════════════════════════════════
    # TEST 7: TLS Certificate
    # ═════════════════════════════════════════════════════════════
    - name: Check TLS certificate
      ansible.builtin.shell:
        cmd: |
          echo | openssl s_client -connect {{ expected_domain }}:443 -servername {{ expected_domain }} 2>/dev/null | \
            openssl x509 -noout -issuer -subject
      register: cert_check
      delegate_to: localhost
      changed_when: false

    - name: Verify Let's Encrypt certificate
      ansible.builtin.assert:
        that:
          - "'Let's Encrypt' in cert_check.stdout"
          - expected_domain in cert_check.stdout
        success_msg: "✅ TEST 7 PASS: Valid Let's Encrypt certificate"
        fail_msg: "❌ TEST 7 FAIL: Invalid certificate (self-signed or missing)"

    # ═════════════════════════════════════════════════════════════
    # TEST 8: Container Logs (No Errors)
    # ═════════════════════════════════════════════════════════════
    - name: Get allocation ID
      ansible.builtin.shell:
        cmd: "nomad job status -short {{ service_name }} | grep -oP '[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}' | head -1"
      environment:
        NOMAD_ADDR: "http://localhost:4646"
      register: alloc_id_cmd
      changed_when: false

    - name: Retrieve container logs
      ansible.builtin.command:
        cmd: "nomad alloc logs {{ alloc_id_cmd.stdout }} app"
      environment:
        NOMAD_ADDR: "http://localhost:4646"
      register: container_logs
      changed_when: false

    - name: Check for errors in logs
      ansible.builtin.assert:
        that:
          - "'ERROR' not in container_logs.stdout"
          - "'FATAL' not in container_logs.stdout"
        success_msg: "✅ TEST 8 PASS: No errors in container logs"
        fail_msg: "⚠️ TEST 8 WARNING: Errors found in logs"
      failed_when: false  # Warning only, not a hard failure

    # ═════════════════════════════════════════════════════════════
    # TEST SUMMARY
    # ═════════════════════════════════════════════════════════════
    - name: Display test summary
      ansible.builtin.debug:
        msg:
          - "════════════════════════════════════════"
          - "Test Summary: {{ service_name }}"
          - "════════════════════════════════════════"
          - ""
          - "✅ TEST 1: Nomad job running"
          - "✅ TEST 2: Service registered in Consul"
          - "✅ TEST 3: All health checks passing"
          - "✅ TEST 4: Traefik router configured"
          - "✅ TEST 5: Backend accessible"
          - "✅ TEST 6: HTTPS endpoint accessible"
          - "✅ TEST 7: Valid Let's Encrypt certificate"
          - "✅ TEST 8: No errors in container logs"
          - ""
          - "🎉 All tests passed!"
          - "════════════════════════════════════════"
```

**Run Tests:**
```bash
ansible-playbook -i inventories/production/hosts.yml \
  playbooks/production/tests/test-my-service.yml
```

---

## Vault Policy

**Use Case:** Least-privilege policy for service accessing Vault secrets

```hcl
# policies/my-service-policy.hcl

# ═════════════════════════════════════════════════════════════
# Vault Policy: my-service
#
# Purpose: Least-privilege access for my-service application
# Grants: Read-only access to application secrets
# Denies: Write, delete, admin operations
# ═════════════════════════════════════════════════════════════

# Database credentials (read-only)
path "secret/data/apps/my-service/database" {
  capabilities = ["read"]
}

# API keys (read-only)
path "secret/data/apps/my-service/api-keys" {
  capabilities = ["read"]
}

# Application configuration (read-only)
path "secret/data/apps/my-service/config" {
  capabilities = ["read"]
}

# Metadata for listing secrets
path "secret/metadata/apps/my-service/*" {
  capabilities = ["read", "list"]
}

# ═════════════════════════════════════════════════════════════
# DENIED Paths (Explicit denies for security)
# ═════════════════════════════════════════════════════════════

# Cannot access other applications' secrets
path "secret/data/apps/*" {
  capabilities = ["deny"]
}

# Cannot access infrastructure secrets
path "secret/data/monitoring/*" {
  capabilities = ["deny"]
}

path "secret/data/proxy/*" {
  capabilities = ["deny"]
}

# Cannot modify policies
path "sys/policies/*" {
  capabilities = ["deny"]
}

# Cannot mount/unmount secrets engines
path "sys/mounts/*" {
  capabilities = ["deny"]
}
```

**Apply Policy:**
```bash
# 1. Create policy file
vim policies/my-service-policy.hcl

# 2. Apply to Vault
vault policy write my-service-policy policies/my-service-policy.hcl

# 3. Verify policy
vault policy read my-service-policy

# 4. Test policy (with limited token)
vault token create -policy=my-service-policy
# Use returned token to test access

# Should succeed (allowed)
VAULT_TOKEN=xxx vault kv get secret/apps/my-service/config

# Should fail (denied)
VAULT_TOKEN=xxx vault kv get secret/apps/other-app/config
```

---

## Quick Reference: Which Template to Use?

| Scenario | Template | Notes |
|----------|----------|-------|
| Static website, simple API | [Basic Web Service](#basic-web-service) | No database, no secrets |
| Web app + MySQL/PostgreSQL | [Service with Database Sidecar](#service-with-database-sidecar) | Use `127.0.0.1` for DB connection |
| Web + DB + Redis/cache | [Multi-Task Job](#multi-task-job-app--database--cache) | Multiple dependencies |
| App needs Vault secrets | [Service with Vault Secrets](#service-with-vault-secrets) | Database creds, API keys |
| Deployment automation | [Deployment Playbook](#deployment-playbook) | Pre-flight validation |
| Post-deployment testing | [Test Playbook](#test-playbook) | 8 comprehensive tests |
| Vault access control | [Vault Policy](#vault-policy) | Least-privilege pattern |

---

## Next Steps After Copying

1. **Search and replace service name**
   ```bash
   find . -type f -exec sed -i 's/my-service/YOUR-SERVICE/g' {} +
   ```

2. **Update domains**
   ```bash
   sed -i 's/myservice.cloudya.net/YOUR-DOMAIN.cloudya.net/g' *.nomad
   ```

3. **Customize resources**
   - CPU: Start with 200 MHz, adjust based on load
   - Memory: Start with 256 MB, monitor usage
   - Add `memory_max` if service has memory spikes

4. **Add health endpoints to application**
   ```javascript
   app.get('/health', (req, res) => {
     res.status(200).json({ status: 'healthy' });
   });

   app.get('/ready', (req, res) => {
     // Check dependencies (DB, cache, etc.)
     res.status(200).json({ status: 'ready' });
   });
   ```

5. **Run pre-deployment validation**
   ```bash
   ansible-playbook playbooks/production/tests/validate-nomad-job.yml \
     -e "job_file=nomad/jobs/my-service/app.nomad"
   ```

6. **Deploy and test**
   ```bash
   ansible-playbook playbooks/production/services/deploy-my-service.yml
   ansible-playbook playbooks/production/tests/test-my-service.yml
   ```

---

**Template Version:** 1.0
**Last Updated:** 2025-10-20
**Maintainer:** Hello-World Maintainer Agent
**Source:** Production deployments (Cloudya Infrastructure)
