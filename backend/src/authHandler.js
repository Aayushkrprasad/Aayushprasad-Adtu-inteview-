const crypto = require('crypto');
const { GetCommand, PutCommand } = require('@aws-sdk/lib-dynamodb');
const { getDb } = require('./lib/db');
const { res, parseJsonBody } = require('./lib/http');
const { signDemoJwt, requireAuth } = require('./lib/auth');

// Isolated server-side demo directory.
// Role and identity are ALWAYS resolved server-side from email/credentials, never from client body.
const DEMO_PASSWORD = process.env.DEMO_ACCOUNT_PASSWORD || 'CareBook@123';

const DEMO_USERS = {
  'patient01@carebook.com': {
    sub: 'pat-001',
    email: 'patient01@carebook.com',
    name: 'Aarav Patel',
    phone: '+91 9876543210',
    role: 'patient',
    doctorId: null,
  },
  'patient02@carebook.com': {
    sub: 'pat-002',
    email: 'patient02@carebook.com',
    name: 'Neha Verma',
    phone: '+91 9876543211',
    role: 'patient',
    doctorId: null,
  },
  'doctor01@carebook.com': {
    sub: 'usr-doc-001',
    email: 'doctor01@carebook.com',
    name: 'Dr. Ananya Sharma',
    phone: '+91 9876500001',
    role: 'doctor',
    doctorId: 'doc-001',
  },
  'doctor02@carebook.com': {
    sub: 'usr-doc-002',
    email: 'doctor02@carebook.com',
    name: 'Dr. Rohan Mehta',
    phone: '+91 9876500002',
    role: 'doctor',
    doctorId: 'doc-002',
  },
  'doctor03@carebook.com': {
    sub: 'usr-doc-003',
    email: 'doctor03@carebook.com',
    name: 'Dr. Priya Das',
    phone: '+91 9876500003',
    role: 'doctor',
    doctorId: 'doc-003',
  },
  'doctor04@carebook.com': {
    sub: 'usr-doc-004',
    email: 'doctor04@carebook.com',
    name: 'Dr. Kabir Singh',
    phone: '+91 9876500004',
    role: 'doctor',
    doctorId: 'doc-004',
  },
};

function hashPassword(password, salt = crypto.randomBytes(16).toString('hex')) {
  const derived = crypto.scryptSync(password, salt, 64).toString('hex');
  return `${salt}:${derived}`;
}

function verifyPassword(password, storedHash) {
  const [salt, expectedHex] = (storedHash || '').split(':');
  if (!salt || !expectedHex) return false;
  const actualBuf = crypto.scryptSync(password, salt, 64);
  const expectedBuf = Buffer.from(expectedHex, 'hex');
  return actualBuf.length === expectedBuf.length && crypto.timingSafeEqual(actualBuf, expectedBuf);
}

function buildAuthResponse(account) {
  const token = signDemoJwt({
    sub: account.sub,
    email: account.email,
    name: account.name,
    role: account.role,
    doctorId: account.doctorId || null,
  });

  return {
    token,
    authMode: 'demo-jwt',
    user: {
      userId: account.sub,
      email: account.email,
      name: account.name,
      phone: account.phone || '',
      role: account.role,
      doctorId: account.doctorId || null,
    },
  };
}

exports.register = async (event) => {
  try {
    const body = parseJsonBody(event);
    const name = (body.name || '').trim();
    const email = (body.email || '').trim().toLowerCase();
    const phone = (body.phone || '').trim();
    const password = body.password || '';

    if (name.length < 2) {
      return res(400, { message: 'Full name must be at least 2 characters' });
    }
    if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      return res(400, { message: 'Valid email is required' });
    }
    if (phone.length < 8) {
      return res(400, { message: 'Valid phone number is required' });
    }
    if (password.length < 6) {
      return res(400, { message: 'Password must be at least 6 characters' });
    }
    if (DEMO_USERS[email]) {
      return res(409, { message: 'Email is already registered' });
    }

    const usersTable = process.env.USERS_TABLE || 'CareBookUsers';
    const db = getDb();
    const userId = `pat-${crypto.randomUUID().slice(0, 8)}`;
    const now = new Date().toISOString();

    const userRecord = {
      email,
      sub: userId,
      name,
      phone,
      // Self-registration is always patient; doctor accounts cannot be escalated by client.
      role: 'patient',
      doctorId: null,
      passwordHash: hashPassword(password),
      createdAt: now,
      updatedAt: now,
    };

    try {
      await db.send(
        new PutCommand({
          TableName: usersTable,
          Item: userRecord,
          ConditionExpression: 'attribute_not_exists(email)',
        })
      );
    } catch (err) {
      if (err.name === 'ConditionalCheckFailedException') {
        return res(409, { message: 'Email is already registered' });
      }
      throw err;
    }

    return res(201, buildAuthResponse(userRecord));
  } catch (err) {
    return res(err.statusCode || 500, { message: err.message || 'Registration failed' });
  }
};

exports.login = async (event) => {
  try {
    const body = parseJsonBody(event);
    const email = (body.email || '').trim().toLowerCase();
    const password = body.password || '';

    if (!email || !password) {
      return res(400, { message: 'email and password are required' });
    }

    const demoAccount = DEMO_USERS[email];
    if (demoAccount) {
      if (password !== DEMO_PASSWORD) {
        return res(401, { message: 'Invalid email or password' });
      }
      return res(200, buildAuthResponse(demoAccount));
    }

    const usersTable = process.env.USERS_TABLE;
    if (usersTable) {
      const db = getDb();
      const found = await db.send(
        new GetCommand({
          TableName: usersTable,
          Key: { email },
        })
      );
      const user = found.Item;
      if (user && verifyPassword(password, user.passwordHash)) {
        return res(200, buildAuthResponse(user));
      }
    }

    return res(401, { message: 'Invalid email or password' });
  } catch (err) {
    return res(err.statusCode || 500, { message: err.message || 'Login failed' });
  }
};

exports.me = async (event) => {
  const auth = requireAuth(event);
  if (!auth.ok) return auth.response;
  return res(200, { user: auth.user });
};

exports.googleLogin = async (event) => {
  try {
    const body = parseJsonBody(event);
    const idToken = (body.idToken || '').trim();
    const configuredClientId = (process.env.GOOGLE_CLIENT_ID || '').trim();

    let email = '';
    let name = '';

    if (configuredClientId) {
      if (!idToken) {
        return res(400, { message: 'Google idToken is required when GOOGLE_CLIENT_ID is set' });
      }
      const verifyResp = await fetch(
        `https://oauth2.googleapis.com/tokeninfo?id_token=${encodeURIComponent(idToken)}`
      );
      if (!verifyResp.ok) {
        return res(401, { message: 'Invalid Google ID token' });
      }
      const info = await verifyResp.json();
      if (info.aud !== configuredClientId || info.email_verified !== 'true') {
        return res(401, { message: 'Google token audience or email verification failed' });
      }
      email = String(info.email || '').trim().toLowerCase();
      name = String(info.name || email.split('@')[0]).trim();
    } else {
      // Isolated demo Google login when Google Cloud OAuth Client ID is not configured.
      if (process.env.AWS_LAMBDA_FUNCTION_NAME && process.env.ALLOW_DEMO_GOOGLE !== 'true') {
        return res(501, { message: 'GOOGLE_CLIENT_ID is not configured on this deployment' });
      }
      email = (body.email || '').trim().toLowerCase();
      name = (body.name || email.split('@')[0] || 'Google User').trim();
      if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
        return res(400, { message: 'Valid Google email is required' });
      }
    }

    const demoAccount = DEMO_USERS[email];
    if (demoAccount) {
      return res(200, { ...buildAuthResponse(demoAccount), authMode: configuredClientId ? 'google-oauth' : 'demo-google' });
    }

    const usersTable = process.env.USERS_TABLE || 'CareBookUsers';
    const db = getDb();
    const existing = await db.send(new GetCommand({ TableName: usersTable, Key: { email } }));
    if (existing.Item) {
      return res(200, {
        ...buildAuthResponse(existing.Item),
        authMode: configuredClientId ? 'google-oauth' : 'demo-google',
      });
    }

    const now = new Date().toISOString();
    const newUser = {
      email,
      sub: `pat-${crypto.randomUUID().slice(0, 8)}`,
      name,
      phone: '',
      role: 'patient',
      doctorId: null,
      authProvider: 'google',
      createdAt: now,
      updatedAt: now,
    };
    await db.send(
      new PutCommand({
        TableName: usersTable,
        Item: newUser,
        ConditionExpression: 'attribute_not_exists(email)',
      })
    );

    return res(200, {
      ...buildAuthResponse(newUser),
      authMode: configuredClientId ? 'google-oauth' : 'demo-google',
    });
  } catch (err) {
    return res(err.statusCode || 500, { message: err.message || 'Google login failed' });
  }
};
