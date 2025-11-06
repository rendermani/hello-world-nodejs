/**
 * OpenTelemetry Tracing Configuration
 *
 * Initializes the OpenTelemetry SDK with:
 * - OTLP HTTP exporter for trace data
 * - Auto-instrumentation for common Node.js libraries
 * - Resource attributes (service info, environment)
 * - Configurable enable/disable via environment variables
 */

const { NodeSDK } = require('@opentelemetry/sdk-node');
const { OTLPTraceExporter } = require('@opentelemetry/exporter-trace-otlp-http');
const { Resource } = require('@opentelemetry/resources');
const { SemanticResourceAttributes } = require('@opentelemetry/semantic-conventions');
const { getNodeAutoInstrumentations } = require('@opentelemetry/auto-instrumentations-node');
const api = require('@opentelemetry/api');

let sdk;
let isInitialized = false;

/**
 * Initialize OpenTelemetry SDK
 * @param {Object} options - Configuration options
 * @returns {NodeSDK|null} Initialized SDK or null if disabled
 */
function initializeTracing(options = {}) {
  // Check if tracing is enabled
  const tracingEnabled = process.env.OTEL_TRACING_ENABLED !== 'false';

  if (!tracingEnabled) {
    console.log('OpenTelemetry tracing is disabled');
    return null;
  }

  try {
    // Configuration
    const serviceName = options.serviceName || process.env.OTEL_SERVICE_NAME || 'hello-world';
    const environment = options.environment || process.env.NODE_ENV || 'production';
    const version = options.version || process.env.npm_package_version || '1.0.0';
    const otlpEndpoint = options.otlpEndpoint ||
                        process.env.OTEL_EXPORTER_OTLP_ENDPOINT ||
                        'http://otel-collector.service.consul:4318/v1/traces';

    // Create resource with service information
    const resource = new Resource({
      [SemanticResourceAttributes.SERVICE_NAME]: serviceName,
      [SemanticResourceAttributes.SERVICE_VERSION]: version,
      [SemanticResourceAttributes.DEPLOYMENT_ENVIRONMENT]: environment,
      'service.namespace': 'cloudya',
      'service.instance.id': process.env.NOMAD_ALLOC_ID || `${serviceName}-${Date.now()}`,
      'cluster.name': 'cloudya-prod',
    });

    // Create OTLP exporter
    const traceExporter = new OTLPTraceExporter({
      url: otlpEndpoint,
      headers: {},
    });

    // Initialize SDK with auto-instrumentation
    sdk = new NodeSDK({
      resource,
      traceExporter,
      instrumentations: [
        getNodeAutoInstrumentations({
          // Disable certain instrumentations if needed
          '@opentelemetry/instrumentation-fs': {
            enabled: false, // File system instrumentation can be noisy
          },
          '@opentelemetry/instrumentation-http': {
            enabled: true,
            requestHook: (span, request) => {
              // Add custom attributes to HTTP spans
              span.setAttribute('http.request_id', request.headers['x-request-id'] || 'unknown');
            },
          },
          '@opentelemetry/instrumentation-express': {
            enabled: true,
          },
        }),
      ],
    });

    // Start the SDK
    sdk.start();
    isInitialized = true;

    console.log(`OpenTelemetry tracing initialized: ${serviceName} -> ${otlpEndpoint}`);

    // Graceful shutdown handler
    process.on('SIGTERM', () => {
      sdk
        .shutdown()
        .then(() => console.log('OpenTelemetry SDK shut down successfully'))
        .catch((error) => console.error('Error shutting down OpenTelemetry SDK', error))
        .finally(() => process.exit(0));
    });

    return sdk;
  } catch (error) {
    console.error('Failed to initialize OpenTelemetry:', error.message);
    return null;
  }
}

/**
 * Get the current tracer
 * @param {string} name - Tracer name
 * @returns {Tracer} OpenTelemetry tracer
 */
function getTracer(name = 'hello-world') {
  return api.trace.getTracer(name);
}

/**
 * Create a custom span
 * @param {string} name - Span name
 * @param {Function} fn - Function to execute within the span
 * @param {Object} attributes - Optional span attributes
 * @returns {Promise<*>} Result of the function
 */
async function withSpan(name, fn, attributes = {}) {
  if (!isInitialized) {
    // If tracing not initialized, just execute the function
    return fn();
  }

  const tracer = getTracer();
  return tracer.startActiveSpan(name, async (span) => {
    try {
      // Set custom attributes
      Object.entries(attributes).forEach(([key, value]) => {
        span.setAttribute(key, value);
      });

      // Execute the function
      const result = await fn(span);

      // Mark span as successful
      span.setStatus({ code: api.SpanStatusCode.OK });

      return result;
    } catch (error) {
      // Record error in span
      span.recordException(error);
      span.setStatus({
        code: api.SpanStatusCode.ERROR,
        message: error.message,
      });
      throw error;
    } finally {
      span.end();
    }
  });
}

/**
 * Get current trace context for logging
 * @returns {Object} Trace context with trace_id and span_id
 */
function getTraceContext() {
  if (!isInitialized) {
    return {};
  }

  const span = api.trace.getActiveSpan();
  if (!span) {
    return {};
  }

  const spanContext = span.spanContext();
  return {
    trace_id: spanContext.traceId,
    span_id: spanContext.spanId,
    trace_flags: spanContext.traceFlags,
  };
}

/**
 * Add trace context to an object (for logging)
 * @param {Object} obj - Object to add trace context to
 * @returns {Object} Object with trace context
 */
function addTraceContext(obj = {}) {
  return {
    ...obj,
    ...getTraceContext(),
  };
}

/**
 * Check if tracing is initialized
 * @returns {boolean} True if initialized
 */
function isTracingInitialized() {
  return isInitialized;
}

module.exports = {
  initializeTracing,
  getTracer,
  withSpan,
  getTraceContext,
  addTraceContext,
  isTracingInitialized,
};
