const test = require('node:test');
const assert = require('node:assert/strict');

process.env.USERS_TABLE = 'CareBookUsers';
process.env.DOCTORS_TABLE = 'CareBookDoctors';
process.env.SLOTS_TABLE = 'CareBookSlots';
process.env.APPOINTMENTS_TABLE = 'CareBookAppointments';
process.env.IDEMPOTENCY_TABLE = 'CareBookIdempotencyKeys';
process.env.PRESCRIPTIONS_BUCKET = 'carebook-test-bucket';
process.env.DEMO_JWT_SECRET = 'test-secret-for-carebook-suite';

const { setDb } = require('../src/lib/db');
const { createMemoryDb } = require('../src/lib/memoryDb');
const authHandler = require('../src/authHandler');
const doctors = require('../src/doctors');
const appointments = require('../src/appointments');
const prescriptions = require('../src/prescriptions');
const { getFutureDates } = require('../src/seedData');

function makeEvent({ body, headers = {}, queryStringParameters = {}, pathParameters = {} } = {}) {
  return {
    headers,
    queryStringParameters,
    pathParameters,
    body: body === undefined ? undefined : JSON.stringify(body),
  };
}

async function loginAs(email, password = 'CareBook@123') {
  const res = await authHandler.login(makeEvent({ body: { email, password } }));
  assert.equal(res.statusCode, 200);
  return JSON.parse(res.body);
}

function setupFreshEnv() {
  const mem = createMemoryDb({ seed: true, env: process.env });
  setDb(mem);
  prescriptions.setUrlSigner(async (_client, cmd) => `https://s3.mock.local/${cmd.input.Key}`);
  prescriptions.setObjectVerifier(async () => true);
  return mem;
}

test('Auth: login rejects bad password and verifies server-side role', async () => {
  setupFreshEnv();

  const bad = await authHandler.login(
    makeEvent({ body: { email: 'patient01@carebook.com', password: 'wrong' } })
  );
  assert.equal(bad.statusCode, 401);

  // Even if client sends role: 'doctor', server ignores it and issues patient role.
  const pat = await authHandler.login(
    makeEvent({
      body: { email: 'patient01@carebook.com', password: 'CareBook@123', role: 'doctor' },
    })
  );
  assert.equal(pat.statusCode, 200);
  const parsed = JSON.parse(pat.body);
  assert.equal(parsed.user.role, 'patient');
  assert.equal(parsed.user.userId, 'pat-001');

  // Self-registration creates patient role only (ignores client role) and supports login
  const reg = await authHandler.register(
    makeEvent({
      body: {
        name: 'Ritu Sen',
        email: 'ritu@carebook.com',
        phone: '+91 9876543299',
        password: 'MySecretPassword1',
        role: 'doctor',
      },
    })
  );
  assert.equal(reg.statusCode, 201);
  const regBody = JSON.parse(reg.body);
  assert.equal(regBody.user.role, 'patient');

  const regDup = await authHandler.register(
    makeEvent({
      body: {
        name: 'Ritu Sen',
        email: 'ritu@carebook.com',
        phone: '+91 9876543299',
        password: 'MySecretPassword1',
      },
    })
  );
  assert.equal(regDup.statusCode, 409);

  const regLogin = await authHandler.login(
    makeEvent({ body: { email: 'ritu@carebook.com', password: 'MySecretPassword1' } })
  );
  assert.equal(regLogin.statusCode, 200);
  assert.equal(JSON.parse(regLogin.body).user.name, 'Ritu Sen');

  // Demo Google Sign-In provisions patient role only
  const gLogin = await authHandler.googleLogin(
    makeEvent({ body: { email: 'google.user@gmail.com', name: 'Google User' } })
  );
  assert.equal(gLogin.statusCode, 200);
  const gBody = JSON.parse(gLogin.body);
  assert.equal(gBody.user.role, 'patient');
  assert.equal(gBody.user.email, 'google.user@gmail.com');
});

test('Doctors: 200 seeded doctors paginate at 10/page and support search/specialty + slots', async () => {
  setupFreshEnv();

  const seenIds = new Set();
  let nextToken = undefined;
  let pages = 0;

  do {
    const resp = await doctors.list(
      makeEvent({ queryStringParameters: { limit: '10', ...(nextToken ? { nextToken } : {}) } })
    );
    assert.equal(resp.statusCode, 200);
    const body = JSON.parse(resp.body);
    assert.equal(body.items.length, 10);
    assert.equal(body.total, 200);
    if (pages === 0) assert.equal(body.items[0].doctorId, 'doc-001');
    for (const d of body.items) seenIds.add(d.doctorId);
    nextToken = body.nextToken;
    pages += 1;
  } while (nextToken);

  assert.equal(pages, 20);
  assert.equal(seenIds.size, 200);

  const filtered = await doctors.list(
    makeEvent({ queryStringParameters: { specialty: 'Cardiologist', q: 'Rohan', limit: '10' } })
  );
  const filteredBody = JSON.parse(filtered.body);
  assert.ok(filteredBody.items.some((d) => d.doctorId === 'doc-002'));

  const futureDate = getFutureDates(3)[1];
  const slotsResp = await doctors.listSlots(
    makeEvent({ pathParameters: { doctorId: 'doc-150' }, queryStringParameters: { date: futureDate } })
  );
  assert.equal(slotsResp.statusCode, 200);
  const slotsBody = JSON.parse(slotsResp.body);
  assert.equal(slotsBody.items.length, 6);
  assert.equal(slotsBody.items[0].availableCount, 1);
});

test('Trap 1 & 2: Idempotency prevents duplicate; second patient gets Slot Not Available & count never < 0', async () => {
  const mem = setupFreshEnv();
  const pat1 = await loginAs('patient01@carebook.com');
  const pat2 = await loginAs('patient02@carebook.com');
  const futureDate = getFutureDates(3)[1];

  // Past date blocked
  const pastRes = await appointments.create(
    makeEvent({
      headers: { Authorization: `Bearer ${pat1.token}`, 'Idempotency-Key': 'k-past' },
      body: { doctorId: 'doc-001', date: '2020-01-01', slot: '09:00 AM', reason: 'Fever check' },
    })
  );
  assert.equal(pastRes.statusCode, 400);

  // First booking succeeds
  const first = await appointments.create(
    makeEvent({
      headers: { Authorization: `Bearer ${pat1.token}`, 'Idempotency-Key': 'idem-tap-1' },
      body: { doctorId: 'doc-001', date: futureDate, slot: '09:00 AM', reason: 'Fever and cough' },
    })
  );
  assert.equal(first.statusCode, 201);
  const firstBody = JSON.parse(first.body);

  // Duplicate double-tap with same idempotency key returns original appointment
  const replay = await appointments.create(
    makeEvent({
      headers: { Authorization: `Bearer ${pat1.token}`, 'Idempotency-Key': 'idem-tap-1' },
      body: { doctorId: 'doc-001', date: futureDate, slot: '09:00 AM', reason: 'Fever and cough' },
    })
  );
  assert.equal(replay.statusCode, 201);
  const replayBody = JSON.parse(replay.body);
  assert.equal(replayBody.appointmentId, firstBody.appointmentId);
  assert.equal(replayBody.idempotentReplay, true);
  assert.equal(mem.tables.get('CareBookAppointments').size, 1);

  // Reusing same idempotency key with DIFFERENT booking details returns 409
  const mismatch = await appointments.create(
    makeEvent({
      headers: { Authorization: `Bearer ${pat1.token}`, 'Idempotency-Key': 'idem-tap-1' },
      body: { doctorId: 'doc-002', date: futureDate, slot: '10:30 AM', reason: 'Different doctor' },
    })
  );
  assert.equal(mismatch.statusCode, 409);

  // Second patient trying same slot gets 409 "Slot Not Available"
  const collision = await appointments.create(
    makeEvent({
      headers: { Authorization: `Bearer ${pat2.token}`, 'Idempotency-Key': 'idem-pat2' },
      body: { doctorId: 'doc-001', date: futureDate, slot: '09:00 AM', reason: 'Routine visit' },
    })
  );
  assert.equal(collision.statusCode, 409);
  assert.equal(JSON.parse(collision.body).message, 'Slot Not Available');

  const slotRecord = mem.tables.get('CareBookSlots').get(`doc-001#${futureDate}#09:00 AM`);
  assert.equal(slotRecord.availableCount, 0);
  assert.equal(slotRecord.available, false);
});

test('Trap 3 & 4: Role checks return 403 Access Denied and status jumps are blocked', async () => {
  setupFreshEnv();
  const pat1 = await loginAs('patient01@carebook.com');
  const pat2 = await loginAs('patient02@carebook.com');
  const doc1 = await loginAs('doctor01@carebook.com');
  const doc2 = await loginAs('doctor02@carebook.com');
  const futureDate = getFutureDates(3)[1];

  // Patient accessing doctor dashboard gets 403 Access Denied
  const forbiddenDash = await appointments.listDoctor(
    makeEvent({ headers: { Authorization: `Bearer ${pat1.token}` } })
  );
  assert.equal(forbiddenDash.statusCode, 403);
  assert.equal(JSON.parse(forbiddenDash.body).message, 'Access Denied');

  const created = await appointments.create(
    makeEvent({
      headers: { Authorization: `Bearer ${pat1.token}`, 'Idempotency-Key': 'idem-flow-1' },
      body: { doctorId: 'doc-001', date: futureDate, slot: '10:30 AM', reason: 'Headache' },
    })
  );
  const appt = JSON.parse(created.body);

  // Patient cannot confirm
  const patConfirm = await appointments.updateStatus(
    makeEvent({
      headers: { Authorization: `Bearer ${pat1.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { status: 'CONFIRMED' },
    })
  );
  assert.equal(patConfirm.statusCode, 403);

  // Unrelated patient / unrelated doctor get 403
  const otherPat = await appointments.updateStatus(
    makeEvent({
      headers: { Authorization: `Bearer ${pat2.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { status: 'CANCELLED' },
    })
  );
  assert.equal(otherPat.statusCode, 403);

  const otherDoc = await appointments.updateStatus(
    makeEvent({
      headers: { Authorization: `Bearer ${doc2.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { status: 'CONFIRMED' },
    })
  );
  assert.equal(otherDoc.statusCode, 403);

  // Doctor cannot jump BOOKED -> COMPLETED
  const jump = await appointments.updateStatus(
    makeEvent({
      headers: { Authorization: `Bearer ${doc1.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { status: 'COMPLETED' },
    })
  );
  assert.equal(jump.statusCode, 409);

  // Valid flow: BOOKED -> CONFIRMED -> COMPLETED
  const confirmed = await appointments.updateStatus(
    makeEvent({
      headers: { Authorization: `Bearer ${doc1.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { status: 'CONFIRMED' },
    })
  );
  assert.equal(confirmed.statusCode, 200);
  assert.equal(JSON.parse(confirmed.body).status, 'CONFIRMED');

  const completed = await appointments.updateStatus(
    makeEvent({
      headers: { Authorization: `Bearer ${doc1.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { status: 'COMPLETED' },
    })
  );
  assert.equal(completed.statusCode, 200);
  assert.equal(JSON.parse(completed.body).status, 'COMPLETED');

  // Cannot cancel after COMPLETED
  const postCompleteCancel = await appointments.updateStatus(
    makeEvent({
      headers: { Authorization: `Bearer ${pat1.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { status: 'CANCELLED' },
    })
  );
  assert.equal(postCompleteCancel.statusCode, 409);
});

test('Trap 5: S3 prescription/ID proof enforces CONFIRMED+, PDF/JPG only, <= 2 MB, and ownership', async () => {
  setupFreshEnv();
  const pat1 = await loginAs('patient01@carebook.com');
  const pat2 = await loginAs('patient02@carebook.com');
  const doc1 = await loginAs('doctor01@carebook.com');
  const futureDate = getFutureDates(3)[1];

  const created = await appointments.create(
    makeEvent({
      headers: { Authorization: `Bearer ${pat1.token}`, 'Idempotency-Key': 'idem-rx-1' },
      body: { doctorId: 'doc-001', date: futureDate, slot: '12:00 PM', reason: 'Skin rash' },
    })
  );
  const appt = JSON.parse(created.body);

  // Blocked while BOOKED
  const beforeConfirm = await prescriptions.createUploadUrl(
    makeEvent({
      headers: { Authorization: `Bearer ${doc1.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { fileName: 'rx.pdf', contentType: 'application/pdf', fileSize: 1024 },
    })
  );
  assert.equal(beforeConfirm.statusCode, 409);

  // Confirm appointment
  await appointments.updateStatus(
    makeEvent({
      headers: { Authorization: `Bearer ${doc1.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { status: 'CONFIRMED' },
    })
  );

  // Reject unsupported file type
  const badType = await prescriptions.createUploadUrl(
    makeEvent({
      headers: { Authorization: `Bearer ${doc1.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { fileName: 'photo.png', contentType: 'image/png', fileSize: 1024 },
    })
  );
  assert.equal(badType.statusCode, 400);

  // Reject > 2 MB
  const tooBig = await prescriptions.createUploadUrl(
    makeEvent({
      headers: { Authorization: `Bearer ${doc1.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: {
        fileName: 'huge.pdf',
        contentType: 'application/pdf',
        fileSize: 2 * 1024 * 1024 + 1,
      },
    })
  );
  assert.equal(tooBig.statusCode, 400);

  // Valid PDF <= 2 MB succeeds
  const validUpload = await prescriptions.createUploadUrl(
    makeEvent({
      headers: { Authorization: `Bearer ${doc1.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { fileName: 'prescription.pdf', contentType: 'application/pdf', fileSize: 250000 },
    })
  );
  assert.equal(validUpload.statusCode, 200);
  const upBody = JSON.parse(validUpload.body);
  assert.ok(upBody.uploadUrl.startsWith('https://s3.mock.local/prescriptions/'));

  // Owning patient can download; unrelated patient gets 403
  const patGet = await prescriptions.getPrescription(
    makeEvent({
      headers: { Authorization: `Bearer ${pat1.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
    })
  );
  assert.equal(patGet.statusCode, 200);
  assert.ok(JSON.parse(patGet.body).downloadUrl);

  const otherGet = await prescriptions.getPrescription(
    makeEvent({
      headers: { Authorization: `Bearer ${pat2.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
    })
  );
  assert.equal(otherGet.statusCode, 403);
});

test('Cancellation releases slot and concurrent booking allows only one winner', async () => {
  const mem = setupFreshEnv();
  const pat1 = await loginAs('patient01@carebook.com');
  const pat2 = await loginAs('patient02@carebook.com');
  const futureDate = getFutureDates(3)[1];

  const [resA, resB] = await Promise.all([
    appointments.create(
      makeEvent({
        headers: { Authorization: `Bearer ${pat1.token}`, 'Idempotency-Key': 'race-1' },
        body: { doctorId: 'doc-003', date: futureDate, slot: '02:00 PM', reason: 'Consult A' },
      })
    ),
    appointments.create(
      makeEvent({
        headers: { Authorization: `Bearer ${pat2.token}`, 'Idempotency-Key': 'race-2' },
        body: { doctorId: 'doc-003', date: futureDate, slot: '02:00 PM', reason: 'Consult B' },
      })
    ),
  ]);

  const statuses = [resA.statusCode, resB.statusCode].sort();
  assert.deepEqual(statuses, [201, 409]);

  const winner = resA.statusCode === 201 ? JSON.parse(resA.body) : JSON.parse(resB.body);
  const winnerToken = resA.statusCode === 201 ? pat1.token : pat2.token;
  const loserToken = resA.statusCode === 201 ? pat2.token : pat1.token;

  // Winner cancels -> slot is released back to availableCount = 1
  const cancelRes = await appointments.cancelDelete(
    makeEvent({
      headers: { Authorization: `Bearer ${winnerToken}` },
      pathParameters: { appointmentId: winner.appointmentId },
    })
  );
  assert.equal(cancelRes.statusCode, 200);
  assert.equal(JSON.parse(cancelRes.body).status, 'CANCELLED');

  const slotAfterCancel = mem.tables.get('CareBookSlots').get(`doc-003#${futureDate}#02:00 PM`);
  assert.equal(slotAfterCancel.availableCount, 1);
  assert.equal(slotAfterCancel.available, true);

  // Second patient can now book the released slot
  const rebook = await appointments.create(
    makeEvent({
      headers: { Authorization: `Bearer ${loserToken}`, 'Idempotency-Key': 'rebook-after-cancel' },
      body: { doctorId: 'doc-003', date: futureDate, slot: '02:00 PM', reason: 'Rebooked slot' },
    })
  );
  assert.equal(rebook.statusCode, 201);
});

test('Security & S3 HeadObject guard: rejects default JWT secret in AWS Lambda and missing S3 object', async () => {
  setupFreshEnv();
  const { signDemoJwt } = require('../src/lib/auth');
  const prevLambda = process.env.AWS_LAMBDA_FUNCTION_NAME;
  const prevSecret = process.env.DEMO_JWT_SECRET;
  try {
    process.env.AWS_LAMBDA_FUNCTION_NAME = 'CareBookProdFn';
    process.env.DEMO_JWT_SECRET = 'change-me-before-deploy-use-32-chars-min';
    assert.throws(() => signDemoJwt({ sub: 'x', role: 'patient' }), /DEMO_JWT_SECRET/);
  } finally {
    if (prevLambda === undefined) delete process.env.AWS_LAMBDA_FUNCTION_NAME;
    else process.env.AWS_LAMBDA_FUNCTION_NAME = prevLambda;
    process.env.DEMO_JWT_SECRET = prevSecret;
  }

  const pat1 = await loginAs('patient01@carebook.com');
  const doc1 = await loginAs('doctor01@carebook.com');
  const futureDate = getFutureDates(3)[1];
  const created = await appointments.create(
    makeEvent({
      headers: { Authorization: `Bearer ${pat1.token}`, 'Idempotency-Key': 'idem-ghost-rx' },
      body: { doctorId: 'doc-001', date: futureDate, slot: '05:00 PM', reason: 'Follow up' },
    })
  );
  const appt = JSON.parse(created.body);
  await appointments.updateStatus(
    makeEvent({
      headers: { Authorization: `Bearer ${doc1.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { status: 'CONFIRMED' },
    })
  );
  await prescriptions.createUploadUrl(
    makeEvent({
      headers: { Authorization: `Bearer ${doc1.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { fileName: 'rx.pdf', contentType: 'application/pdf', fileSize: 512 },
    })
  );

  // If object wasn't actually uploaded to S3 yet, GET must return 404 (not ghost URL).
  prescriptions.setObjectVerifier(async () => false);
  const ghostGet = await prescriptions.getPrescription(
    makeEvent({
      headers: { Authorization: `Bearer ${pat1.token}` },
      pathParameters: { appointmentId: appt.appointmentId },
    })
  );
  assert.equal(ghostGet.statusCode, 404);
});
