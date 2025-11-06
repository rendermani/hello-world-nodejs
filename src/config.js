/**
 * Configuration Management
 *
 * Loads configuration from:
 * 1. Environment variables (base config)
 * 2. Vault (secrets and dynamic config)
 * 3. Provides defaults for optional values
 */

const logger = require('./logger');
const VaultClient = require('./vault');

class Config {
  constructor() {
    this.env = process.env.NODE_ENV || 'production';
    this.port = parseInt(process.env.PORT || '8080', 10);
    this.appName = process.env.APP_NAME || 'hello-world';
    this.logLevel = process.env.LOG_LEVEL || 'info';

    // Vault configuration
    this.vaultAddr = process.env.VAULT_ADDR || 'https://vault.cloudya.net';
    this.vaultRoleId = process.env.VAULT_ROLE_ID;
    this.vaultSecretId = process.env.VAULT_SECRET_ID;

    // Runtime configuration from Vault
    this.vaultConfig = null;
    this.vaultClient = null;

    // Health status
    this.healthy = false;
    this.ready = false;

    // Startup time
    this.startupTime = new Date();
  }

  /**
   * Initialize configuration (load from Vault)
   */
  async initialize() {
    logger.info('Initializing configuration...');

    try {
      // Check if Vault credentials are provided
      if (!this.vaultRoleId || !this.vaultSecretId) {
        logger.warn('Vault credentials not provided, using default configuration');
        this.vaultConfig = this.getDefaultConfig();
        this.healthy = true;
        this.ready = true;
        logger.info('Configuration initialized with defaults (no Vault)');
        return true;
      }

      // Initialize Vault client
      this.vaultClient = new VaultClient({
        vaultAddr: this.vaultAddr,
        roleId: this.vaultRoleId,
        secretId: this.vaultSecretId,
        appName: this.appName,
      });

      // Authenticate with Vault
      await this.vaultClient.authenticate();

      // Load application configuration from Vault
      try {
        this.vaultConfig = await this.vaultClient.readAppConfig();
        logger.info({ keys: Object.keys(this.vaultConfig) }, 'Loaded configuration from Vault');
      } catch (error) {
        // If no config exists in Vault, use defaults
        if (error.message.includes('404')) {
          logger.warn('No configuration found in Vault, using defaults');
          this.vaultConfig = this.getDefaultConfig();
        } else {
          throw error;
        }
      }

      this.healthy = true;
      this.ready = true;

      logger.info('Configuration initialized successfully');
      return true;
    } catch (error) {
      logger.error({ error: error.message }, 'Failed to initialize configuration');
      this.healthy = false;
      this.ready = false;
      throw error;
    }
  }

  /**
   * Get default configuration when Vault is unavailable
   */
  getDefaultConfig() {
    return {
      features: {
        debug_mode: false,
        request_logging: true,
      },
      limits: {
        max_request_size: '1mb',
        timeout_seconds: 30,
      },
      messages: {
        welcome: 'Hello from Cloudya!',
        version: '1.0.0',
      },
    };
  }

  /**
   * Get a configuration value
   * @param {string} key - Dot-notation key (e.g., 'features.debug_mode')
   * @param {*} defaultValue - Default value if not found
   */
  get(key, defaultValue = null) {
    if (!this.vaultConfig) {
      return defaultValue;
    }

    const keys = key.split('.');
    let value = this.vaultConfig;

    for (const k of keys) {
      if (value && typeof value === 'object' && k in value) {
        value = value[k];
      } else {
        return defaultValue;
      }
    }

    return value;
  }

  /**
   * Health check - verify all required services
   */
  async healthCheck() {
    const checks = {
      vault: false,
    };

    try {
      if (this.vaultClient) {
        checks.vault = await this.vaultClient.healthCheck();
      }
    } catch (error) {
      logger.error({ error: error.message }, 'Health check failed');
    }

    // Overall health: all checks must pass
    this.healthy = checks.vault;

    return {
      healthy: this.healthy,
      checks,
      timestamp: new Date().toISOString(),
    };
  }

  /**
   * Readiness check - verify app is ready to serve traffic
   */
  async readinessCheck() {
    return {
      ready: this.ready && this.healthy,
      uptime: Math.floor((Date.now() - this.startupTime.getTime()) / 1000),
      timestamp: new Date().toISOString(),
    };
  }

  /**
   * Get all configuration (for debugging)
   * Redacts sensitive values
   */
  toJSON() {
    return {
      env: this.env,
      port: this.port,
      appName: this.appName,
      logLevel: this.logLevel,
      vaultAddr: this.vaultAddr,
      vaultConfig: this.redactSensitive(this.vaultConfig),
      healthy: this.healthy,
      ready: this.ready,
      startupTime: this.startupTime,
    };
  }

  /**
   * Redact sensitive values from config
   */
  redactSensitive(obj) {
    if (!obj || typeof obj !== 'object') {
      return obj;
    }

    const redacted = { ...obj };
    const sensitiveKeys = ['password', 'secret', 'token', 'key', 'api_key'];

    for (const key in redacted) {
      const lowerKey = key.toLowerCase();
      if (sensitiveKeys.some(s => lowerKey.includes(s))) {
        redacted[key] = '***REDACTED***';
      } else if (typeof redacted[key] === 'object') {
        redacted[key] = this.redactSensitive(redacted[key]);
      }
    }

    return redacted;
  }
}

// Export singleton instance
module.exports = new Config();
