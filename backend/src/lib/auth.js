const crypto = require('crypto');
const { res, getHeader } = require('./http');

const UNSAFE_SECRETS = new Set([
  '',
  'change-me-before-deploy-use-32-chars-min',
  'dev-only-carebook-local-secret-change-in-prod',
]);

function getJwtSecret() {
  const secret = (process.env.DEMO_JWT_SECRET || '').trim();
  const isAwsLambda = Boolean(process.env.AWS_LAMBDA_FUNCTION_NAME);
  if (isAwsLambda && (UNSAFE_SECRETS.has(secret) || secret.length < 24)) {
    throw new Error('DEMO_JWT_SECRET must be set to a strong >=24-char secret in AWS Lambda');
  }
  return secret || 'dev-only-carebook-local-secret-change-in-prod';
}

function base64UrlEncode(input) {
  return Buffer.from(input).toString('base64url');
}

function signDemoJwt(payload, expiresInSeconds = 12 * 60 * 60) {
  const now = Math.floor(Date.now() / 1000);
  const fullPayload = {
    ...payload,
    iat: now,
    exp: now + expiresInSeconds,
    iss: 'carebook-demo-auth',
  };
  const headerB64 = base64UrlEncode(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const payloadB64 = base64UrlEncode(JSON.stringify(fullPayload));
  const signature = crypto
    .createHmac('sha256', getJwtSecret())
    .update(`${headerB64}.${payloadB64}`)
    .digest('base64url');
  return `${headerB64}.${payloadB64}.${signature}`;
}

function verifyDemoJwt(token) {
  if (!token || typeof token !== 'string') return null;
  const parts = token.split('.');
  if (parts.length !== 3) return null;
  const [headerB64, payloadB64, sigB64] = parts;
  const expectedSig = crypto
    .createHmac('sha256', getJwtSecret())
    .update(`${headerB64}.${payloadB64}`)
    .digest('base64url');

  const sigBuf = Buffer.from(sigB64);
  const expBuf = Buffer.from(expectedSig);
  if (sigBuf.length !== expBuf.length || !crypto.timingSafeEqual(sigBuf, expBuf)) {
    return null;
  }

  let payload;
  try {
    payload = JSON.parse(Buffer.from(payloadB64, 'base64url').toString('utf8'));
  } catch {
    return null;
  }
  const now = Math.floor(Date.now() / 1000);
  if (!payload.exp || payload.exp < now) return null;
  return payload;
}

function extractUserFromEvent(event) {
  // 1. Cognito / API Gateway JWT authorizer claims
  const cognitoClaims = event?.requestContext?.authorizer?.claims || event?.requestContext?.authorizer?.jwt?.claims;
  if (cognitoClaims && cognitoClaims.sub) {
    const role = cognitoClaims['custom:role'] || cognitoClaims.role;
    if (!['patient', 'doctor'].includes(role)) return null;
    return {
      userId: cognitoClaims.sub,
      email: cognitoClaims.email || '',
      name: cognitoClaims.name || cognitoClaims.email || cognitoClaims.sub,
      role,
      doctorId: cognitoClaims['custom:doctorId'] || cognitoClaims.doctorId || null,
      authProvider: 'cognito',
    };
  }

  // 2. Isolated Demo HMAC-SHA256 Bearer JWT (never trusts raw headers/body for role)
  const authHeader = getHeader(event, 'Authorization');
  if (!authHeader || !authHeader.startsWith('Bearer ')) return null;
  const token = authHeader.slice('Bearer '.length).trim();
  const claims = verifyDemoJwt(token);
  if (!claims || !claims.sub || !['patient', 'doctor'].includes(claims.role)) {
    return null;
  }
  return {
    userId: claims.sub,
    email: claims.email || '',
    name: claims.name || claims.email || claims.sub,
    role: claims.role,
    doctorId: claims.doctorId || null,
    authProvider: 'demo-jwt',
  };
}

function requireAuth(event) {
  const user = extractUserFromEvent(event);
  if (!user) {
    return { ok: false, response: res(401, { message: 'Authentication required' }) };
  }
  return { ok: true, user };
}

function requireRole(user, allowedRoles) {
  if (!user || !allowedRoles.includes(user.role)) {
    return { ok: false, response: res(403, { message: 'Access Denied' }) };
  }
  return { ok: true };
}

module.exports = {
  signDemoJwt,
  verifyDemoJwt,
  extractUserFromEvent,
  requireAuth,
  requireRole,
};
