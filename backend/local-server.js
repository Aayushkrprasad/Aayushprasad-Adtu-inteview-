const http = require('http');
const { URL } = require('url');

process.env.USERS_TABLE = process.env.USERS_TABLE || 'CareBookUsers';
process.env.DOCTORS_TABLE = process.env.DOCTORS_TABLE || 'CareBookDoctors';
process.env.SLOTS_TABLE = process.env.SLOTS_TABLE || 'CareBookSlots';
process.env.APPOINTMENTS_TABLE = process.env.APPOINTMENTS_TABLE || 'CareBookAppointments';
process.env.IDEMPOTENCY_TABLE = process.env.IDEMPOTENCY_TABLE || 'CareBookIdempotencyKeys';
process.env.PRESCRIPTIONS_BUCKET = process.env.PRESCRIPTIONS_BUCKET || 'carebook-local-bucket';
process.env.DEMO_JWT_SECRET = process.env.DEMO_JWT_SECRET || 'carebook-local-dev-secret-2026';

const { setDb } = require('./src/lib/db');
const { createMemoryDb } = require('./src/lib/memoryDb');
const authHandler = require('./src/authHandler');
const doctors = require('./src/doctors');
const appointments = require('./src/appointments');
const prescriptions = require('./src/prescriptions');
const { corsHeaders } = require('./src/lib/http');

// Local in-memory S3 object store for local dev testing when AWS S3 is not deployed yet.
const localFiles = new Map();
const PORT = Number(process.env.PORT || 3001);

setDb(createMemoryDb({ seed: true, env: process.env }));

prescriptions.setUrlSigner(async (_client, command) => {
  const key = command.input.Key;
  const encodedKey = encodeURIComponent(key);
  const ctype = command.input.ContentType ? `&contentType=${encodeURIComponent(command.input.ContentType)}` : '';
  return `http://localhost:${PORT}/_local-s3?key=${encodedKey}${ctype}`;
});
prescriptions.setObjectVerifier(async (_bucket, key) => localFiles.has(key));

function readRawBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

async function routeRequest(req, resStream) {
  if (req.method === 'OPTIONS') {
    resStream.writeHead(204, corsHeaders);
    resStream.end();
    return;
  }

  const parsedUrl = new URL(req.url, `http://localhost:${PORT}`);
  const pathname = parsedUrl.pathname;
  const queryStringParameters = Object.fromEntries(parsedUrl.searchParams.entries());
  const rawBuf = await readRawBody(req);

  // Local S3 PUT/GET simulation
  if (pathname === '/_local-s3') {
    const key = queryStringParameters.key;
    if (req.method === 'PUT') {
      localFiles.set(key, {
        bytes: rawBuf,
        contentType: req.headers['content-type'] || queryStringParameters.contentType || 'application/octet-stream',
      });
      resStream.writeHead(200, corsHeaders);
      resStream.end();
      return;
    }
    if (req.method === 'GET') {
      const file = localFiles.get(key);
      if (!file) {
        resStream.writeHead(404, corsHeaders);
        resStream.end(JSON.stringify({ message: 'File not found in local S3 store' }));
        return;
      }
      resStream.writeHead(200, {
        'Content-Type': file.contentType,
        'Access-Control-Allow-Origin': '*',
      });
      resStream.end(file.bytes);
      return;
    }
  }

  const event = {
    httpMethod: req.method,
    path: pathname,
    headers: req.headers,
    queryStringParameters,
    pathParameters: {},
    body: rawBuf.toString('utf8'),
  };

  let result;
  if (req.method === 'GET' && pathname === '/') {
    result = {
      statusCode: 200,
      headers: corsHeaders,
      body: JSON.stringify({
        service: 'CareBook Local Lambda API',
        status: 'ok',
        tryInBrowser: '/doctors?limit=10',
      }),
    };
  } else if (req.method === 'POST' && pathname === '/auth/login') {
    result = await authHandler.login(event);
  } else if (req.method === 'POST' && pathname === '/auth/register') {
    result = await authHandler.register(event);
  } else if (req.method === 'POST' && pathname === '/auth/google') {
    result = await authHandler.googleLogin(event);
  } else if (req.method === 'GET' && pathname === '/auth/me') {
    result = await authHandler.me(event);
  } else if (req.method === 'GET' && pathname === '/doctors') {
    result = await doctors.list(event);
  } else if (req.method === 'GET' && /^\/doctors\/[^/]+\/slots$/.test(pathname)) {
    event.pathParameters.doctorId = pathname.split('/')[2];
    result = await doctors.listSlots(event);
  } else if (req.method === 'GET' && /^\/doctors\/[^/]+$/.test(pathname)) {
    event.pathParameters.doctorId = pathname.split('/')[2];
    result = await doctors.getOne(event);
  } else if (req.method === 'POST' && pathname === '/appointments') {
    result = await appointments.create(event);
  } else if (req.method === 'GET' && pathname === '/appointments/mine') {
    result = await appointments.listMine(event);
  } else if (req.method === 'GET' && pathname === '/appointments/doctor') {
    result = await appointments.listDoctor(event);
  } else if (req.method === 'PATCH' && /^\/appointments\/[^/]+\/status$/.test(pathname)) {
    event.pathParameters.appointmentId = pathname.split('/')[2];
    result = await appointments.updateStatus(event);
  } else if (req.method === 'DELETE' && /^\/appointments\/[^/]+$/.test(pathname)) {
    event.pathParameters.appointmentId = pathname.split('/')[2];
    result = await appointments.cancelDelete(event);
  } else if (req.method === 'POST' && /^\/appointments\/[^/]+\/prescription-upload-url$/.test(pathname)) {
    event.pathParameters.appointmentId = pathname.split('/')[2];
    result = await prescriptions.createUploadUrl(event);
  } else if (req.method === 'GET' && /^\/appointments\/[^/]+\/prescription$/.test(pathname)) {
    event.pathParameters.appointmentId = pathname.split('/')[2];
    result = await prescriptions.getPrescription(event);
  } else {
    result = {
      statusCode: 404,
      headers: corsHeaders,
      body: JSON.stringify({ message: `Route not found: ${req.method} ${pathname}` }),
    };
  }

  resStream.writeHead(result.statusCode, result.headers || corsHeaders);
  resStream.end(result.body);
}

const server = http.createServer((req, resStream) => {
  routeRequest(req, resStream).catch((err) => {
    resStream.writeHead(500, corsHeaders);
    resStream.end(JSON.stringify({ message: err.message || 'Internal error' }));
  });
});

if (require.main === module) {
  server.listen(PORT, () => {
    console.log(
      `CareBook local Lambda dev server listening on http://localhost:${PORT} (200 seeded doctors + slots)`
    );
  });
}

module.exports = { server, routeRequest };
