/**
 * Pino Logger Configuration
 *
 * Provides structured JSON logging for the application.
 * Log levels: trace, debug, info, warn, error, fatal
 */

const pino = require('pino');

const LOG_LEVEL = process.env.LOG_LEVEL || 'info';
const NODE_ENV = process.env.NODE_ENV || 'development';

// Pretty print in development, JSON in production
const logger = pino({
  level: LOG_LEVEL,
  formatters: {
    level: (label) => {
      return { level: label };
    },
  },
  timestamp: pino.stdTimeFunctions.isoTime,
  ...(NODE_ENV === 'development' && {
    transport: {
      target: 'pino-pretty',
      options: {
        colorize: true,
        translateTime: 'HH:MM:ss.l',
        ignore: 'pid,hostname',
      },
    },
  }),
});

// Add request ID to child loggers
logger.withRequestId = (requestId) => {
  return logger.child({ requestId });
};

module.exports = logger;
