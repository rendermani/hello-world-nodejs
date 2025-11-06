/**
 * Vault Client Wrapper
 *
 * Handles Vault authentication using AppRole and provides
 * retry logic for resilient secret retrieval.
 */

const nodeVault = require('node-vault');
const logger = require('./logger');
const { withSpan, addTraceContext } = require('./tracing');

class VaultClient {
  constructor(options = {}) {
    this.vaultAddr = options.vaultAddr || process.env.VAULT_ADDR || 'https://vault.cloudya.net';
    this.roleId = options.roleId || process.env.VAULT_ROLE_ID;
    this.secretId = options.secretId || process.env.VAULT_SECRET_ID;
    this.appName = options.appName || process.env.APP_NAME || 'hello-world';

    this.client = null;
    this.token = null;
    this.tokenExpiry = null;

    // Retry configuration
    this.maxRetries = options.maxRetries || 3;
    this.retryDelay = options.retryDelay || 1000; // ms
  }

  /**
   * Authenticate with Vault using AppRole
   * @returns {Promise<string>} Vault token
   */
  async authenticate() {
    return withSpan('vault.authenticate', async (span) => {
      if (!this.roleId || !this.secretId) {
        throw new Error('VAULT_ROLE_ID and VAULT_SECRET_ID must be set');
      }

      span.setAttribute('vault.addr', this.vaultAddr);
      span.setAttribute('vault.app_name', this.appName);

      logger.info(addTraceContext(), 'Authenticating with Vault using AppRole...');

      // Create unauthenticated client for login
      const unauthClient = nodeVault({
        apiVersion: 'v1',
        endpoint: this.vaultAddr,
      });

      // Authenticate with AppRole
      const result = await unauthClient.approleLogin({
        role_id: this.roleId,
        secret_id: this.secretId,
      });

      this.token = result.auth.client_token;
      this.tokenExpiry = Date.now() + (result.auth.lease_duration * 1000);

      // Create authenticated client
      this.client = nodeVault({
        apiVersion: 'v1',
        endpoint: this.vaultAddr,
        token: this.token,
      });

      span.setAttribute('vault.lease_duration', result.auth.lease_duration);
      span.setAttribute('vault.renewable', result.auth.renewable);

      logger.info(addTraceContext({
        leaseDuration: result.auth.lease_duration,
        renewable: result.auth.renewable,
      }), 'Successfully authenticated with Vault');

      return this.token;
    }, {
      'vault.operation': 'authenticate',
    });
  }

  /**
   * Ensure we have a valid token
   */
  async ensureAuthenticated() {
    if (!this.token || !this.tokenExpiry || Date.now() > this.tokenExpiry - 60000) {
      logger.info('Token expired or not present, re-authenticating...');
      await this.authenticate();
    }
  }

  /**
   * Read a secret from Vault with retry logic
   * @param {string} path - Secret path (e.g., 'secret/data/apps/hello-world/config')
   * @returns {Promise<object>} Secret data
   */
  async readSecret(path, retries = this.maxRetries) {
    return withSpan('vault.read_secret', async (span) => {
      await this.ensureAuthenticated();

      span.setAttribute('vault.path', path);
      span.setAttribute('vault.retries_remaining', retries);

      try {
        logger.debug(addTraceContext({ path }), 'Reading secret from Vault');
        const result = await this.client.read(path);

        // KV v2 stores data in .data.data
        const secretData = result.data.data || result.data;

        span.setAttribute('vault.secret_keys_count', Object.keys(secretData).length);

        logger.info(addTraceContext({ path, keys: Object.keys(secretData) }), 'Successfully read secret from Vault');
        return secretData;
      } catch (error) {
        if (retries > 0) {
          logger.warn(addTraceContext({
            path,
            error: error.message,
            retriesLeft: retries - 1,
          }), 'Failed to read secret, retrying...');

          await this.sleep(this.retryDelay);
          return this.readSecret(path, retries - 1);
        }

        logger.error(addTraceContext({ path, error: error.message }), 'Failed to read secret from Vault');
        throw error;
      }
    }, {
      'vault.operation': 'read',
    });
  }

  /**
   * Read application configuration from Vault
   * @returns {Promise<object>} Application configuration
   */
  async readAppConfig() {
    const path = `secret/data/apps/${this.appName}/config`;
    return this.readSecret(path);
  }

  /**
   * Health check - verify Vault is accessible
   * @returns {Promise<boolean>} True if healthy
   */
  async healthCheck() {
    try {
      await this.ensureAuthenticated();
      const health = await this.client.health();
      return health.initialized && !health.sealed;
    } catch (error) {
      logger.error({ error: error.message }, 'Vault health check failed');
      return false;
    }
  }

  /**
   * Sleep helper for retry logic
   */
  sleep(ms) {
    return new Promise(resolve => setTimeout(resolve, ms));
  }
}

module.exports = VaultClient;
