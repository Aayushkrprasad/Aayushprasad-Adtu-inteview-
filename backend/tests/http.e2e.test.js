const test = require('node:test');
const assert = require('node:assert/strict');
const { server } = require('../local-server');
const prescriptions = require('../src/prescriptions');
const { getFutureDates } = require('../src/seedData');

test('HTTP E2E: full CareBook flow over real HTTP endpoints', async (t) => {
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  const base = `http://127.0.0.1:${port}`;

  prescriptions.setUrlSigner(async (_client, command) => {
    const key = command.input.Key;
    const ctype = command.input.ContentType
      ? `&contentType=${encodeURIComponent(command.input.ContentType)}`
      : '';
    return `${base}/_local-s3?key=${encodeURIComponent(key)}${ctype}`;
  });

  t.after(() => new Promise((resolve) => server.close(resolve)));

  const pat1Login = await fetch(`${base}/auth/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: 'patient01@carebook.com', password: 'CareBook@123' }),
  });
  assert.equal(pat1Login.status, 200);
  const pat1 = await pat1Login.json();

  const pat2Login = await fetch(`${base}/auth/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: 'patient02@carebook.com', password: 'CareBook@123' }),
  });
  const pat2 = await pat2Login.json();

  const doc1Login = await fetch(`${base}/auth/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: 'doctor01@carebook.com', password: 'CareBook@123' }),
  });
  assert.equal(doc1Login.status, 200);
  const doc1 = await doc1Login.json();

  // 10/page doctors
  const docsRes = await fetch(`${base}/doctors?limit=10`);
  assert.equal(docsRes.status, 200);
  const docsData = await docsRes.json();
  assert.equal(docsData.items.length, 10);
  assert.ok(docsData.nextToken);

  // Patient blocked from doctor dashboard
  const denyRes = await fetch(`${base}/appointments/doctor`, {
    headers: { Authorization: `Bearer ${pat1.token}` },
  });
  assert.equal(denyRes.status, 403);
  assert.equal((await denyRes.json()).message, 'Access Denied');

  // Book + duplicate tap replay + double booking conflict
  const futureDate = getFutureDates(3)[1];
  const book1 = await fetch(`${base}/appointments`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${pat1.token}`,
      'Idempotency-Key': 'e2e-idem-1',
    },
    body: JSON.stringify({
      doctorId: 'doc-001',
      date: futureDate,
      slot: '03:30 PM',
      reason: 'E2E checkup',
    }),
  });
  assert.equal(book1.status, 201);
  const appt = await book1.json();

  const replay = await fetch(`${base}/appointments`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${pat1.token}`,
      'Idempotency-Key': 'e2e-idem-1',
    },
    body: JSON.stringify({
      doctorId: 'doc-001',
      date: futureDate,
      slot: '03:30 PM',
      reason: 'E2E checkup',
    }),
  });
  assert.equal(replay.status, 201);
  const replayBody = await replay.json();
  assert.equal(replayBody.appointmentId, appt.appointmentId);
  assert.equal(replayBody.idempotentReplay, true);

  const conflict = await fetch(`${base}/appointments`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${pat2.token}`,
      'Idempotency-Key': 'e2e-idem-2',
    },
    body: JSON.stringify({
      doctorId: 'doc-001',
      date: futureDate,
      slot: '03:30 PM',
      reason: 'Overlap check',
    }),
  });
  assert.equal(conflict.status, 409);
  assert.equal((await conflict.json()).message, 'Slot Not Available');

  // Doctor confirms, uploads PDF, patient downloads
  const conf = await fetch(`${base}/appointments/${appt.appointmentId}/status`, {
    method: 'PATCH',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${doc1.token}`,
    },
    body: JSON.stringify({ status: 'CONFIRMED' }),
  });
  assert.equal(conf.status, 200);
  assert.equal((await conf.json()).status, 'CONFIRMED');

  const upUrlRes = await fetch(
    `${base}/appointments/${appt.appointmentId}/prescription-upload-url`,
    {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${doc1.token}`,
      },
      body: JSON.stringify({
        fileName: 'rx.pdf',
        contentType: 'application/pdf',
        fileSize: 12,
      }),
    }
  );
  assert.equal(upUrlRes.status, 200);
  const { uploadUrl } = await upUrlRes.json();

  // Before S3 PUT finishes, GET /prescription must return 404 (no ghost download URL)
  const ghostRes = await fetch(`${base}/appointments/${appt.appointmentId}/prescription`, {
    headers: { Authorization: `Bearer ${pat1.token}` },
  });
  assert.equal(ghostRes.status, 404);

  const putRes = await fetch(uploadUrl, {
    method: 'PUT',
    headers: { 'Content-Type': 'application/pdf' },
    body: '%PDF-1.4 OK!',
  });
  assert.equal(putRes.status, 200);

  const dlMetaRes = await fetch(`${base}/appointments/${appt.appointmentId}/prescription`, {
    headers: { Authorization: `Bearer ${pat1.token}` },
  });
  assert.equal(dlMetaRes.status, 200);
  const { downloadUrl } = await dlMetaRes.json();

  const dlRes = await fetch(downloadUrl);
  assert.equal(dlRes.status, 200);
  assert.equal(await dlRes.text(), '%PDF-1.4 OK!');
});
