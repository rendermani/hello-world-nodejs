/**
 * Prometheus Metrics Configuration
 *
 * Provides default metrics and custom application metrics.
 * Metrics are exposed on /metrics endpoint.
 */

const client = require('prom-client');
const logger = require('./logger');

// Enable default metrics (CPU, memory, etc.)
const register = new client.Registry();
client.collectDefaultMetrics({ register });

// Custom metrics
const httpRequestDuration = new client.Histogram({
  name: 'http_request_duration_seconds',
  help: 'Duration of HTTP requests in seconds',
  labelNames: ['method', 'route', 'status_code'],
  buckets: [0.001, 0.005, 0.015, 0.05, 0.1, 0.2, 0.3, 0.4, 0.5, 1, 2, 5],
  registers: [register],
});

const httpRequestTotal = new client.Counter({
  name: 'http_requests_total',
  help: 'Total number of HTTP requests',
  labelNames: ['method', 'route', 'status_code'],
  registers: [register],
});

const httpRequestsInProgress = new client.Gauge({
  name: 'http_requests_in_progress',
  help: 'Number of HTTP requests currently in progress',
  labelNames: ['method', 'route'],
  registers: [register],
});

const vaultOperationsTotal = new client.Counter({
  name: 'vault_operations_total',
  help: 'Total number of Vault operations',
  labelNames: ['operation', 'status'],
  registers: [register],
});

const vaultOperationDuration = new client.Histogram({
  name: 'vault_operation_duration_seconds',
  help: 'Duration of Vault operations in seconds',
  labelNames: ['operation'],
  buckets: [0.01, 0.05, 0.1, 0.5, 1, 2, 5],
  registers: [register],
});

const appInfo = new client.Gauge({
  name: 'app_info',
  help: 'Application information',
  labelNames: ['version', 'name', 'node_version'],
  registers: [register],
});

// Set app info
appInfo.set(
  {
    version: process.env.npm_package_version || '1.0.0',
    name: process.env.APP_NAME || 'hello-world',
    node_version: process.version,
  },
  1
);

/**
 * Middleware to track HTTP metrics
 */
function metricsMiddleware(req, res, next) {
  // Skip metrics endpoint itself
  if (req.path === '/metrics') {
    return next();
  }

  const start = Date.now();
  const route = req.route ? req.route.path : req.path;

  // Track in-progress requests
  httpRequestsInProgress.inc({ method: req.method, route });

  // Track request completion
  res.on('finish', () => {
    const duration = (Date.now() - start) / 1000;
    const labels = {
      method: req.method,
      route,
      status_code: res.statusCode,
    };

    httpRequestDuration.observe(labels, duration);
    httpRequestTotal.inc(labels);
    httpRequestsInProgress.dec({ method: req.method, route });
  });

  next();
}

/**
 * Track Vault operation metrics
 */
function trackVaultOperation(operation, duration, success = true) {
  vaultOperationsTotal.inc({
    operation,
    status: success ? 'success' : 'failure',
  });

  vaultOperationDuration.observe({ operation }, duration / 1000);
}

/**
 * Get metrics for Prometheus scraping
 */
async function getMetrics() {
  try {
    return await register.metrics();
  } catch (error) {
    logger.error({ error: error.message }, 'Failed to generate metrics');
    throw error;
  }
}

/**
 * Get metrics content type
 */
function getContentType() {
  return register.contentType;
}

module.exports = {
  register,
  metricsMiddleware,
  trackVaultOperation,
  getMetrics,
  getContentType,
  // Export individual metrics for testing
  metrics: {
    httpRequestDuration,
    httpRequestTotal,
    httpRequestsInProgress,
    vaultOperationsTotal,
    vaultOperationDuration,
    appInfo,
  },
};
