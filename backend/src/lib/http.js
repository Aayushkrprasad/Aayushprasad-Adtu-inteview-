const corsHeaders = {
  'Content-Type': 'application/json',
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'Content-Type,Authorization,Idempotency-Key',
  'Access-Control-Allow-Methods': 'GET,POST,PATCH,DELETE,OPTIONS',
};

function res(statusCode, body) {
  return {
    statusCode,
    headers: corsHeaders,
    body: JSON.stringify(body),
  };
}

function parseJsonBody(event) {
  if (!event || !event.body) return {};
  if (typeof event.body === 'object') return event.body;
  try {
    return JSON.parse(event.body);
  } catch {
    const err = new Error('Invalid JSON request body');
    err.statusCode = 400;
    throw err;
  }
}

function encodeNextToken(key) {
  if (!key) return null;
  return Buffer.from(JSON.stringify(key), 'utf8').toString('base64url');
}

function decodeNextToken(token) {
  if (!token) return undefined;
  try {
    const parsed = JSON.parse(Buffer.from(token, 'base64url').toString('utf8'));
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
      throw new Error('bad token');
    }
    return parsed;
  } catch {
    const err = new Error('Invalid nextToken pagination cursor');
    err.statusCode = 400;
    throw err;
  }
}

function parseLimit(rawLimit, defaultLimit = 10, maxLimit = 50) {
  if (rawLimit === undefined || rawLimit === null || rawLimit === '') return defaultLimit;
  const n = Number(rawLimit);
  if (!Number.isInteger(n) || n < 1) {
    const err = new Error('limit must be a positive integer');
    err.statusCode = 400;
    throw err;
  }
  return Math.min(n, maxLimit);
}

function getHeader(event, name) {
  const headers = event?.headers || {};
  const target = name.toLowerCase();
  for (const [k, v] of Object.entries(headers)) {
    if (k.toLowerCase() === target) return v;
  }
  return undefined;
}

module.exports = {
  corsHeaders,
  res,
  parseJsonBody,
  encodeNextToken,
  decodeNextToken,
  parseLimit,
  getHeader,
};
