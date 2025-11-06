/**
 * Hello World PoC Application
 * Demonstrates full integration with Cloudya infrastructure:
 * - Vault AppRole authentication
 * - Prometheus metrics collection
 * - Structured JSON logging (Pino)
 * - Health and readiness checks
 * - Graceful shutdown
 */

const express = require('express');
const pino = require('pino');
const pinoHttp = require('pino-http');
const promClient = require('prom-client');
const vault = require('node-vault');

// ============================================================================
// CONFIGURATION
// ============================================================================

const PORT = process.env.PORT || 8080;
const VAULT_ADDR = process.env.VAULT_ADDR || 'https://vault.cloudya.net';
const VAULT_ROLE_ID = process.env.VAULT_ROLE_ID;
const VAULT_SECRET_ID = process.env.VAULT_SECRET_ID;

// ============================================================================
// LOGGING
// ============================================================================

const logger = pino({
  level: process.env.LOG_LEVEL || 'info',
  formatters: {
    level: (label) => {
      return { level: label };
    }
  },
  timestamp: pino.stdTimeFunctions.isoTime
});

// ============================================================================
// PROMETHEUS METRICS
// ============================================================================

const register = new promClient.Registry();

// Collect default metrics (CPU, memory, etc.)
promClient.collectDefaultMetrics({
  register,
  prefix: 'hello_world_'
});

// Custom metrics
const httpRequestDuration = new promClient.Histogram({
  name: 'hello_world_http_request_duration_seconds',
  help: 'Duration of HTTP requests in seconds',
  labelNames: ['method', 'route', 'status_code'],
  buckets: [0.001, 0.005, 0.01, 0.05, 0.1, 0.5, 1, 5],
  registers: [register]
});

const httpRequestCounter = new promClient.Counter({
  name: 'hello_world_http_requests_total',
  help: 'Total number of HTTP requests',
  labelNames: ['method', 'route', 'status_code'],
  registers: [register]
});

const vaultConnectionStatus = new promClient.Gauge({
  name: 'hello_world_vault_connection_status',
  help: 'Vault connection status (1 = connected, 0 = disconnected)',
  registers: [register]
});

// ============================================================================
// STATE
// ============================================================================

let vaultConnected = false;
let vaultConfig = null;
let vaultClient = null;

// ============================================================================
// VAULT INTEGRATION
// ============================================================================

async function initVault() {
  if (!VAULT_ROLE_ID || !VAULT_SECRET_ID) {
    logger.warn('Vault credentials not provided, running without Vault integration');
    return false;
  }

  try {
    logger.info({ vault_addr: VAULT_ADDR }, 'Initializing Vault connection');

    vaultClient = vault({
      apiVersion: 'v1',
      endpoint: VAULT_ADDR,
      requestOptions: {
        strictSSL: true
      }
    });

    // Authenticate with AppRole
    logger.info('Authenticating with Vault AppRole');
    const loginResult = await vaultClient.approleLogin({
      role_id: VAULT_ROLE_ID,
      secret_id: VAULT_SECRET_ID
    });

    vaultClient.token = loginResult.auth.client_token;
    logger.info({
      lease_duration: loginResult.auth.lease_duration,
      renewable: loginResult.auth.renewable,
      policies: loginResult.auth.policies
    }, 'Vault authentication successful');

    // Retrieve application config from Vault
    logger.info('Retrieving application config from Vault');
    const secretResponse = await vaultClient.read('secret/data/apps/hello-world/config');
    vaultConfig = secretResponse.data.data;

    logger.info({
      app_name: vaultConfig.app_name,
      version: vaultConfig.version,
      environment: vaultConfig.environment
    }, 'Application config retrieved from Vault');

    vaultConnected = true;
    vaultConnectionStatus.set(1);
    return true;
  } catch (error) {
    logger.error({ error: error.message, stack: error.stack }, 'Failed to initialize Vault connection');
    vaultConnected = false;
    vaultConnectionStatus.set(0);
    return false;
  }
}

// ============================================================================
// EXPRESS APP
// ============================================================================

const app = express();

// HTTP request logging
app.use(pinoHttp({ logger }));

// Prometheus metrics middleware
app.use((req, res, next) => {
  const start = Date.now();

  res.on('finish', () => {
    const duration = (Date.now() - start) / 1000;
    const labels = {
      method: req.method,
      route: req.route?.path || req.path,
      status_code: res.statusCode
    };

    httpRequestDuration.observe(labels, duration);
    httpRequestCounter.inc(labels);
  });

  next();
});

// ============================================================================
// ROUTES
// ============================================================================

/**
 * GET /
 * Main hello world endpoint
 */
app.get('/', (req, res) => {
  const response = {
    message: vaultConfig?.message || 'Hello from Cloudya Infrastructure!',
    app_name: vaultConfig?.app_name || 'Hello World PoC',
    version: vaultConfig?.version || '1.0.0',
    environment: vaultConfig?.environment || 'unknown',
    vault_integrated: vaultConnected,
    timestamp: new Date().toISOString()
  };

  logger.info({ path: '/', method: 'GET', vault_connected: vaultConnected }, 'Hello World request');
  res.json(response);
});

/**
 * GET /health
 * Liveness probe - checks if the application is alive
 */
app.get('/health', (req, res) => {
  res.status(200).json({
    status: 'healthy',
    timestamp: new Date().toISOString()
  });
});

/**
 * GET /ready
 * Readiness probe - checks if the application is ready to serve traffic
 */
app.get('/ready', (req, res) => {
  if (vaultConnected || (!VAULT_ROLE_ID && !VAULT_SECRET_ID)) {
    // Ready if Vault connected OR if Vault credentials not configured
    res.status(200).json({
      status: 'ready',
      vault_connected: vaultConnected,
      vault_required: !!(VAULT_ROLE_ID && VAULT_SECRET_ID),
      timestamp: new Date().toISOString()
    });
  } else {
    // Not ready if Vault credentials configured but connection failed
    res.status(503).json({
      status: 'not ready',
      reason: 'Vault connection required but not established',
      vault_connected: vaultConnected,
      timestamp: new Date().toISOString()
    });
  }
});

/**
 * GET /metrics
 * Prometheus metrics endpoint
 */
app.get('/metrics', async (req, res) => {
  res.set('Content-Type', register.contentType);
  const metrics = await register.metrics();
  res.end(metrics);
});

/**
 * GET /config
 * Debug endpoint to view current configuration (sanitized)
 */
app.get('/config', (req, res) => {
  const config = {
    vault_connected: vaultConnected,
    vault_addr: VAULT_ADDR,
    vault_config_loaded: !!vaultConfig,
    app_config: vaultConfig ? {
      app_name: vaultConfig.app_name,
      version: vaultConfig.version,
      environment: vaultConfig.environment,
      features: vaultConfig.features
    } : null,
    port: PORT,
    node_version: process.version
  };

  res.json(config);
});

// ============================================================================
// ERROR HANDLING
// ============================================================================

app.use((err, req, res, next) => {
  logger.error({ error: err.message, stack: err.stack }, 'Unhandled error');
  res.status(500).json({
    error: 'Internal Server Error',
    message: err.message
  });
});

// ============================================================================
// SERVER STARTUP
// ============================================================================

let server;

async function startServer() {
  try {
    // Initialize Vault connection
    await initVault();

    // Start HTTP server
    server = app.listen(PORT, '0.0.0.0', () => {
      logger.info({
        port: PORT,
        vault_connected: vaultConnected,
        vault_addr: VAULT_ADDR,
        node_version: process.version
      }, 'Hello World PoC server started');
    });

    // Graceful shutdown handlers
    const shutdown = async (signal) => {
      logger.info({ signal }, 'Received shutdown signal');

      server.close(() => {
        logger.info('HTTP server closed');

        // Revoke Vault token if connected
        if (vaultClient && vaultConnected) {
          vaultClient.tokenRevokeSelf()
            .then(() => {
              logger.info('Vault token revoked');
              process.exit(0);
            })
            .catch((error) => {
              logger.error({ error: error.message }, 'Failed to revoke Vault token');
              process.exit(1);
            });
        } else {
          process.exit(0);
        }
      });

      // Force shutdown after 10 seconds
      setTimeout(() => {
        logger.error('Forced shutdown after timeout');
        process.exit(1);
      }, 10000);
    };

    process.on('SIGTERM', () => shutdown('SIGTERM'));
    process.on('SIGINT', () => shutdown('SIGINT'));

  } catch (error) {
    logger.error({ error: error.message, stack: error.stack }, 'Failed to start server');
    process.exit(1);
  }
}

// Start the server
startServer();
