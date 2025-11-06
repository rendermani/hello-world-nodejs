/**
 * Hello World Application Server
 *
 * Production-ready Express application with:
 * - Vault integration (AppRole authentication)
 * - Prometheus metrics
 * - Structured logging (Pino)
 * - OpenTelemetry distributed tracing
 * - Health and readiness endpoints
 * - Graceful shutdown
 * - Error handling
 */

// Initialize tracing FIRST (before any other imports)
const { initializeTracing, isTracingInitialized, getTraceContext, addTraceContext } = require('./tracing');
initializeTracing();

const express = require('express');
const pinoHttp = require('pino-http');
const logger = require('./logger');
const config = require('./config');
const { metricsMiddleware, getMetrics, getContentType } = require('./metrics');

const app = express();

// Request ID and trace context middleware
app.use((req, res, next) => {
  req.id = req.headers['x-request-id'] || `${Date.now()}-${Math.random().toString(36).substr(2, 9)}`;
  res.setHeader('X-Request-ID', req.id);

  // Add trace context to response headers
  const traceContext = getTraceContext();
  if (traceContext.trace_id) {
    res.setHeader('X-Trace-ID', traceContext.trace_id);
    res.setHeader('X-Span-ID', traceContext.span_id);
  }

  next();
});

// HTTP request logging
app.use(pinoHttp({
  logger,
  customLogLevel: (req, res, err) => {
    if (res.statusCode >= 500 || err) return 'error';
    if (res.statusCode >= 400) return 'warn';
    return 'info';
  },
  customSuccessMessage: (req, res) => {
    return `${req.method} ${req.url} ${res.statusCode}`;
  },
  customErrorMessage: (req, res, err) => {
    return `${req.method} ${req.url} ${res.statusCode} - ${err.message}`;
  },
}));

// Metrics middleware
app.use(metricsMiddleware);

// JSON body parser
app.use(express.json({ limit: config.get('limits.max_request_size', '1mb') }));

/**
 * Root endpoint - Welcome message
 */
app.get('/', (req, res) => {
  const welcomeMessage = config.get('messages.welcome', 'Hello from Cloudya!');
  const version = config.get('messages.version', '1.0.0');

  res.json({
    message: welcomeMessage,
    version,
    app: config.appName,
    timestamp: new Date().toISOString(),
    uptime: Math.floor(process.uptime()),
  });
});

/**
 * Health endpoint - Kubernetes/Nomad liveness probe
 * Returns 200 if app is alive (even if dependencies are down)
 */
app.get('/health', async (req, res) => {
  const health = await config.healthCheck();

  if (health.healthy) {
    res.status(200).json({
      status: 'healthy',
      ...health,
    });
  } else {
    res.status(503).json({
      status: 'unhealthy',
      ...health,
    });
  }
});

/**
 * Readiness endpoint - Kubernetes/Nomad readiness probe
 * Returns 200 only when app is ready to serve traffic
 */
app.get('/ready', async (req, res) => {
  const readiness = await config.readinessCheck();

  if (readiness.ready) {
    res.status(200).json({
      status: 'ready',
      ...readiness,
    });
  } else {
    res.status(503).json({
      status: 'not ready',
      ...readiness,
    });
  }
});

/**
 * Metrics endpoint - Prometheus scraping
 */
app.get('/metrics', async (req, res) => {
  try {
    res.set('Content-Type', getContentType());
    const metrics = await getMetrics();
    res.send(metrics);
  } catch (error) {
    logger.error({ error: error.message }, 'Failed to generate metrics');
    res.status(500).json({ error: 'Failed to generate metrics' });
  }
});

/**
 * Config endpoint - View current configuration (debug)
 * Only available in development or if debug_mode is enabled
 */
app.get('/config', (req, res) => {
  const debugMode = config.get('features.debug_mode', false);

  if (config.env !== 'development' && !debugMode) {
    return res.status(403).json({ error: 'Config endpoint disabled in production' });
  }

  res.json(config.toJSON());
});

/**
 * Version endpoint - Application version info
 */
app.get('/version', (req, res) => {
  res.json({
    app: config.appName,
    version: process.env.npm_package_version || '1.0.0',
    node: process.version,
    env: config.env,
  });
});

/**
 * Traces endpoint - OpenTelemetry tracing information
 */
app.get('/traces', (req, res) => {
  const tracingStatus = {
    enabled: isTracingInitialized(),
    current_trace: getTraceContext(),
    endpoint: process.env.OTEL_EXPORTER_OTLP_ENDPOINT || 'http://otel-collector.service.consul:4318/v1/traces',
    service_name: process.env.OTEL_SERVICE_NAME || 'hello-world',
    timestamp: new Date().toISOString(),
  };

  res.json(tracingStatus);
});

/**
 * 404 handler
 */
app.use((req, res) => {
  res.status(404).json({
    error: 'Not Found',
    path: req.path,
    timestamp: new Date().toISOString(),
  });
});

/**
 * Error handler
 */
app.use((err, req, res, next) => {
  logger.error({
    err,
    req: {
      method: req.method,
      url: req.url,
      headers: req.headers,
    },
  }, 'Unhandled error');

  res.status(err.status || 500).json({
    error: err.message || 'Internal Server Error',
    requestId: req.id,
    timestamp: new Date().toISOString(),
  });
});

/**
 * Graceful shutdown handler
 */
let server;
const gracefulShutdown = async (signal) => {
  logger.info({ signal }, 'Received shutdown signal, starting graceful shutdown...');

  if (server) {
    server.close(() => {
      logger.info('HTTP server closed');
      process.exit(0);
    });

    // Force shutdown after 30 seconds
    setTimeout(() => {
      logger.error('Forced shutdown after timeout');
      process.exit(1);
    }, 30000);
  } else {
    process.exit(0);
  }
};

process.on('SIGTERM', () => gracefulShutdown('SIGTERM'));
process.on('SIGINT', () => gracefulShutdown('SIGINT'));

/**
 * Startup function
 */
async function start() {
  try {
    logger.info({
      appName: config.appName,
      port: config.port,
      env: config.env,
      nodeVersion: process.version,
    }, 'Starting application...');

    // Initialize configuration (load from Vault)
    await config.initialize();

    // Start HTTP server
    server = app.listen(config.port, '0.0.0.0', () => {
      logger.info({
        port: config.port,
        env: config.env,
        pid: process.pid,
      }, 'Application started successfully');
    });

  } catch (error) {
    logger.error({ error: error.message }, 'Failed to start application');
    process.exit(1);
  }
}

// Start the application
if (require.main === module) {
  start();
}

// Export for testing
module.exports = { app, start };
