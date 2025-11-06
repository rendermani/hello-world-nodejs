/**
 * Configuration Module Tests
 */

const Config = require('../src/config');

describe('Config', () => {
  let originalEnv;

  beforeEach(() => {
    // Save original env
    originalEnv = { ...process.env };
  });

  afterEach(() => {
    // Restore original env
    process.env = originalEnv;
  });

  describe('Constructor', () => {
    it('should load default values', () => {
      const config = new Config();
      
      expect(config.port).toBe(8080);
      expect(config.appName).toBe('hello-world');
      expect(config.logLevel).toBe('info');
      expect(config.env).toBe('production');
    });

    it('should read from environment variables', () => {
      process.env.PORT = '3000';
      process.env.APP_NAME = 'test-app';
      process.env.LOG_LEVEL = 'debug';
      process.env.NODE_ENV = 'development';

      const config = new Config();
      
      expect(config.port).toBe(3000);
      expect(config.appName).toBe('test-app');
      expect(config.logLevel).toBe('debug');
      expect(config.env).toBe('development');
    });

    it('should parse PORT as integer', () => {
      process.env.PORT = '8080';
      const config = new Config();
      
      expect(typeof config.port).toBe('number');
      expect(config.port).toBe(8080);
    });
  });

  describe('get()', () => {
    it('should return value for existing key', () => {
      const config = new Config();
      config.vaultConfig = {
        features: {
          debug_mode: true
        }
      };

      expect(config.get('features.debug_mode')).toBe(true);
    });

    it('should return default for non-existing key', () => {
      const config = new Config();
      config.vaultConfig = {};

      expect(config.get('missing.key', 'default')).toBe('default');
    });

    it('should handle nested keys', () => {
      const config = new Config();
      config.vaultConfig = {
        level1: {
          level2: {
            level3: 'value'
          }
        }
      };

      expect(config.get('level1.level2.level3')).toBe('value');
    });
  });

  describe('getDefaultConfig()', () => {
    it('should return default configuration object', () => {
      const config = new Config();
      const defaults = config.getDefaultConfig();

      expect(defaults).toHaveProperty('features');
      expect(defaults).toHaveProperty('limits');
      expect(defaults).toHaveProperty('messages');
    });

    it('should have expected default values', () => {
      const config = new Config();
      const defaults = config.getDefaultConfig();

      expect(defaults.features.debug_mode).toBe(false);
      expect(defaults.features.request_logging).toBe(true);
      expect(defaults.limits.max_request_size).toBe('1mb');
    });
  });

  describe('toJSON()', () => {
    it('should return configuration object', () => {
      const config = new Config();
      const json = config.toJSON();

      expect(json).toHaveProperty('port');
      expect(json).toHaveProperty('appName');
      expect(json).toHaveProperty('env');
    });

    it('should redact sensitive values', () => {
      const config = new Config();
      config.vaultConfig = {
        api_key: 'secret123',
        password: 'pass123',
        normal_value: 'visible'
      };

      const json = config.toJSON();
      
      expect(json.vaultConfig.api_key).toBe('***REDACTED***');
      expect(json.vaultConfig.password).toBe('***REDACTED***');
      expect(json.vaultConfig.normal_value).toBe('visible');
    });
  });

  describe('redactSensitive()', () => {
    it('should redact password fields', () => {
      const config = new Config();
      const obj = {
        username: 'user',
        password: 'secret',
        nested: {
          api_key: 'key123'
        }
      };

      const redacted = config.redactSensitive(obj);
      
      expect(redacted.username).toBe('user');
      expect(redacted.password).toBe('***REDACTED***');
      expect(redacted.nested.api_key).toBe('***REDACTED***');
    });

    it('should handle non-object inputs', () => {
      const config = new Config();
      
      expect(config.redactSensitive(null)).toBe(null);
      expect(config.redactSensitive('string')).toBe('string');
      expect(config.redactSensitive(123)).toBe(123);
    });
  });
});
