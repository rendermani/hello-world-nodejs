#!/bin/bash
# Local testing script for hello-world application with OpenTelemetry

# Set environment variables
export PORT=8080
export APP_NAME=hello-world
export NODE_ENV=development
export LOG_LEVEL=info
export OTEL_TRACING_ENABLED=true
export OTEL_SERVICE_NAME=hello-world-dev
export OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318/v1/traces

# Don't set Vault credentials - test without Vault
unset VAULT_ROLE_ID
unset VAULT_SECRET_ID

echo "Starting hello-world application with OpenTelemetry..."
echo "OTEL_TRACING_ENABLED: $OTEL_TRACING_ENABLED"
echo "OTEL_EXPORTER_OTLP_ENDPOINT: $OTEL_EXPORTER_OTLP_ENDPOINT"
echo ""

# Start the application
node src/server.js
