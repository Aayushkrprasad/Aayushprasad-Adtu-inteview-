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
    role: 'patient',
    doctorId: null,
  },
  'patient02@carebook.com': {
    sub: 'pat-002',
    email: 'patient02@carebook.com',
    name: 'Neha Verma',
    role: 'patient',
    doctorId: null,
  },
  'doctor01@carebook.com': {
    sub: 'usr-doc-001',
    email: 'doctor01@carebook.com',
    name: 'Dr. Ananya Sharma',
    role: 'doctor',
    doctorId: 'doc-001',
  },
  'doctor02@carebook.com': {
    sub: 'usr-doc-002',
    email: 'doctor02@carebook.com',
    name: 'Dr. Rohan Mehta',
    role: 'doctor',
    doctorId: 'doc-002',
  },
  'doctor03@carebook.com': {
    sub: 'usr-doc-003',
    email: 'doctor03@carebook.com',
    name: 'Dr. Priya Das',
    role: 'doctor',
    doctorId: 'doc-003',
  },
  'doctor04@carebook.com': {
    sub: 'usr-doc-004',
    email: 'doctor04@carebook.com',
    name: 'Dr. Kabir Singh',
    role: 'doctor',
    doctorId: 'doc-004',
  },
};

exports.login = async (event) => {
  try {
    const body = parseJsonBody(event);
    const email = (body.email || '').trim().toLowerCase();
    const password = body.password || '';

    if (!email || !password) {
      return res(400, { message: 'email and password are required' });
    }

    const account = DEMO_USERS[email];
    if (!account || password !== DEMO_PASSWORD) {
      return res(401, { message: 'Invalid email or password' });
    }

    const token = signDemoJwt({
      sub: account.sub,
      email: account.email,
      name: account.name,
      role: account.role,
      doctorId: account.doctorId,
    });

    return res(200, {
      token,
      authMode: 'demo-jwt',
      user: {
        userId: account.sub,
        email: account.email,
        name: account.name,
        role: account.role,
        doctorId: account.doctorId,
      },
    });
  } catch (err) {
    return res(err.statusCode || 500, { message: err.message || 'Login failed' });
  }
};

exports.me = async (event) => {
  const auth = requireAuth(event);
  if (!auth.ok) return auth.response;
  return res(200, { user: auth.user });
};
