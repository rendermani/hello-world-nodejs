# Development Guide

## Local Development Setup

### Prerequisites

1. Node.js 18+ installed
2. Docker installed (for containerized testing)
3. Vault CLI installed
4. 1Password CLI installed
5. Access to Cloudya Vault

### Initial Setup

```bash
# Install dependencies
npm install

# Copy environment template
cp .env.example .env

# Configure Vault access
# Get role_id and secret_id from 1Password or Vault admin
nano .env
```

### Running Locally

#### Method 1: Native Node.js

```bash
# Development mode with hot reload
npm run dev

# Production mode
npm start
```

#### Method 2: Docker

```bash
# Build local image
docker build -t hello-world:dev .

# Run with environment file
docker run --rm -p 8080:8080 --env-file .env hello-world:dev

# Run with explicit env vars
docker run --rm -p 8080:8080 \
  -e VAULT_ADDR=https://vault.cloudya.net \
  -e VAULT_ROLE_ID=xxx \
  -e VAULT_SECRET_ID=yyy \
  hello-world:dev
```

#### Method 3: Docker Compose

Create `docker-compose.yml`:

```yaml
version: '3.8'

services:
  app:
    build: .
    ports:
      - "8080:8080"
    environment:
      PORT: 8080
      APP_NAME: hello-world
      VAULT_ADDR: https://vault.cloudya.net
      VAULT_ROLE_ID: ${VAULT_ROLE_ID}
      VAULT_SECRET_ID: ${VAULT_SECRET_ID}
      LOG_LEVEL: debug
      NODE_ENV: development
```

Run with: `docker-compose up`

## Testing

### Running Tests

```bash
# Run all tests
npm test

# Run with coverage
npm test -- --coverage

# Watch mode (re-run on changes)
npm run test:watch

# Run specific test file
npm test -- tests/vault.test.js
```

### Writing Tests

Example test structure:

```javascript
// tests/config.test.js
const Config = require('../src/config');

describe('Config', () => {
  it('should load default configuration', () => {
    const config = new Config();
    expect(config.port).toBe(8080);
    expect(config.appName).toBe('hello-world');
  });

  it('should read from environment', () => {
    process.env.PORT = '3000';
    const config = new Config();
    expect(config.port).toBe(3000);
  });
});
```

## Code Structure

```
src/
├── server.js       # Main application entry point
├── config.js       # Configuration management
├── vault.js        # Vault client wrapper
├── metrics.js      # Prometheus metrics
└── logger.js       # Logging configuration

tests/
├── server.test.js  # Server endpoint tests
├── config.test.js  # Configuration tests
└── vault.test.js   # Vault integration tests

deploy/
├── nomad-job.hcl   # Nomad job definition
├── setup-vault.sh  # Vault setup script
├── deploy.sh       # Deployment script
└── build.sh        # Docker build script
```

## Debugging

### Local Debugging with VS Code

Create `.vscode/launch.json`:

```json
{
  "version": "0.2.0",
  "configurations": [
    {
      "type": "node",
      "request": "launch",
      "name": "Debug App",
      "program": "${workspaceFolder}/src/server.js",
      "env": {
        "PORT": "8080",
        "APP_NAME": "hello-world",
        "VAULT_ADDR": "https://vault.cloudya.net",
        "VAULT_ROLE_ID": "your-role-id",
        "VAULT_SECRET_ID": "your-secret-id",
        "LOG_LEVEL": "debug",
        "NODE_ENV": "development"
      }
    }
  ]
}
```

### Debug Logging

Set `LOG_LEVEL=debug` or `LOG_LEVEL=trace` for verbose output:

```bash
LOG_LEVEL=trace npm run dev
```

### Debugging Vault Integration

```bash
# Test Vault connectivity
curl https://vault.cloudya.net/v1/sys/health

# Test AppRole login manually
vault write auth/approle/login \
  role_id="xxx" \
  secret_id="yyy"

# Read app configuration
export VAULT_TOKEN="xxx"
vault kv get secret/apps/hello-world/config
```

### Debugging Docker Build

```bash
# Build with no cache
docker build --no-cache -t hello-world:debug .

# Inspect layers
docker history hello-world:debug

# Run with interactive shell
docker run -it --entrypoint /bin/sh hello-world:debug
```

## Linting and Code Quality

### Run Linter

```bash
# Check for issues
npm run lint

# Auto-fix issues
npm run lint:fix
```

### ESLint Configuration

Create `.eslintrc.js`:

```javascript
module.exports = {
  env: {
    node: true,
    es2021: true,
    jest: true,
  },
  extends: 'eslint:recommended',
  parserOptions: {
    ecmaVersion: 12,
  },
  rules: {
    'no-console': 'off',
    'no-unused-vars': ['error', { argsIgnorePattern: '^_' }],
  },
};
```

## Performance Testing

### Load Testing with Apache Bench

```bash
# 1000 requests, 10 concurrent
ab -n 1000 -c 10 http://localhost:8080/

# With auth header
ab -n 1000 -c 10 -H "Authorization: Bearer token" \
  http://localhost:8080/
```

### Memory Profiling

```bash
# Run with Node.js inspector
node --inspect src/server.js

# Chrome DevTools
# Open chrome://inspect
# Click "inspect" under Remote Target
```

## Common Development Tasks

### Adding New Endpoints

1. Add route in `src/server.js`:
```javascript
app.get('/api/example', (req, res) => {
  res.json({ message: 'Example endpoint' });
});
```

2. Add tests:
```javascript
// tests/server.test.js
it('should return example response', async () => {
  const response = await request(app).get('/api/example');
  expect(response.status).toBe(200);
  expect(response.body.message).toBe('Example endpoint');
});
```

### Adding Custom Metrics

```javascript
// src/metrics.js
const myCustomMetric = new client.Counter({
  name: 'my_custom_metric_total',
  help: 'Description of my metric',
  labelNames: ['label1', 'label2'],
  registers: [register],
});

// Use in application
myCustomMetric.inc({ label1: 'value1', label2: 'value2' });
```

### Updating Configuration

1. Update Vault secret:
```bash
vault kv put secret/apps/hello-world/config \
  features='{"new_feature": true}' \
  messages='{"welcome": "Updated message"}'
```

2. Restart application to reload config

## Troubleshooting Development Issues

### Port Already in Use

```bash
# Find process using port 8080
lsof -i :8080

# Kill process
kill -9 <PID>
```

### Cannot Connect to Vault

1. Check Vault is accessible:
```bash
curl -I https://vault.cloudya.net/v1/sys/health
```

2. Verify credentials:
```bash
# In .env file
echo $VAULT_ROLE_ID
echo $VAULT_SECRET_ID
```

3. Check Vault logs for auth failures

### Module Not Found

```bash
# Clear node_modules and reinstall
rm -rf node_modules package-lock.json
npm install
```

## Best Practices

1. **Never commit secrets** - Use .env files (gitignored)
2. **Write tests first** - TDD approach
3. **Use structured logging** - JSON format for Loki
4. **Handle errors gracefully** - Try/catch with proper error messages
5. **Document your code** - JSDoc comments for functions
6. **Keep dependencies updated** - Run `npm audit` regularly
7. **Test locally before deploying** - Use Docker to match production

## Resources

- [Express.js Docs](https://expressjs.com/)
- [Pino Logger](https://getpino.io/)
- [Prometheus Client](https://github.com/siimon/prom-client)
- [Node Vault](https://github.com/nodevault/node-vault)
