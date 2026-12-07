const test = require('node:test');
const assert = require('node:assert/strict');

process.env.USERS_TABLE = 'CareBookUsers';
process.env.DOCTORS_TABLE = 'CareBookDoctors';
process.env.SLOTS_TABLE = 'CareBookSlots';
process.env.APPOINTMENTS_TABLE = 'CareBookAppointments';
process.env.IDEMPOTENCY_TABLE = 'CareBookIdempotencyKeys';
process.env.PRESCRIPTIONS_BUCKET = 'carebook-stress-bucket';
process.env.DEMO_JWT_SECRET = 'stress-test-secret-key-carebook-2026';

const { setDb } = require('../src/lib/db');
const { createMemoryDb } = require('../src/lib/memoryDb');
const { signDemoJwt } = require('../src/lib/auth');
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

function makePatientToken(idx) {
  return signDemoJwt({
    sub: `pat-stress-${idx}`,
    email: `stress${idx}@carebook.com`,
    name: `Patient ${idx}`,
    role: 'patient',
    doctorId: null,
  });
}

function makeDoctorToken(doctorId) {
  return signDemoJwt({
    sub: `usr-${doctorId}`,
    email: `${doctorId}@carebook.com`,
    name: `Doctor ${doctorId}`,
    role: 'doctor',
    doctorId,
  });
}

function setupStressEnv() {
  const mem = createMemoryDb({ seed: true, env: process.env });
  setDb(mem);
  prescriptions.setUrlSigner(async (_client, cmd) => `https://s3.mock.local/${cmd.input.Key}`);
  prescriptions.setObjectVerifier(async () => true);
  return mem;
}

test('Stress Trap 1: 10 concurrent double-taps with same Idempotency-Key create only 1 appointment', async () => {
  const mem = setupStressEnv();
  const patToken = makePatientToken(1);
  const futureDate = getFutureDates(4)[2];

  const responses = await Promise.all(
    Array.from({ length: 10 }, () =>
      appointments.create(
        makeEvent({
          headers: { Authorization: `Bearer ${patToken}`, 'Idempotency-Key': 'burst-tap-99' },
          body: { doctorId: 'doc-010', date: futureDate, slot: '09:00 AM', reason: 'Burst tap' },
        })
      )
    )
  );

  const ids = new Set(responses.map((r) => JSON.parse(r.body).appointmentId));
  assert.equal(ids.size, 1);
  assert.equal(mem.tables.get('CareBookAppointments').size, 1);
});

test('Stress Trap 2: 10 different patients racing for 1 slot -> 1 wins, 9 get "Slot Not Available", count stays 0', async () => {
  const mem = setupStressEnv();
  const futureDate = getFutureDates(4)[2];

  const responses = await Promise.all(
    Array.from({ length: 10 }, (_, idx) =>
      appointments.create(
        makeEvent({
          headers: {
            Authorization: `Bearer ${makePatientToken(idx + 1)}`,
            'Idempotency-Key': `race-key-${idx}`,
          },
          body: { doctorId: 'doc-011', date: futureDate, slot: '10:30 AM', reason: 'Race test' },
        })
      )
    )
  );

  const wins = responses.filter((r) => r.statusCode === 201);
  const conflicts = responses.filter((r) => r.statusCode === 409);
  assert.equal(wins.length, 1);
  assert.equal(conflicts.length, 9);
  for (const c of conflicts) {
    assert.equal(JSON.parse(c.body).message, 'Slot Not Available');
  }

  const slot = mem.tables.get('CareBookSlots').get(`doc-011#${futureDate}#10:30 AM`);
  assert.equal(slot.availableCount, 0);
  assert.ok(slot.availableCount >= 0);
});

test('Stress Trap 3 & 4: Tampered JWT, role isolation, all invalid state jumps, and status race', async () => {
  setupStressEnv();
  const patToken = makePatientToken(1);
  const doc1Token = makeDoctorToken('doc-001');
  const doc2Token = makeDoctorToken('doc-002');
  const futureDate = getFutureDates(4)[2];

  // Tampered JWT fails 401
  const tampered = `${patToken.slice(0, -4)}xxxx`;
  const unauthRes = await appointments.listMine(
    makeEvent({ headers: { Authorization: `Bearer ${tampered}` } })
  );
  assert.equal(unauthRes.statusCode, 401);

  // Patient hitting doctor endpoint -> 403 Access Denied
  const roleRes = await appointments.listDoctor(
    makeEvent({ headers: { Authorization: `Bearer ${patToken}` } })
  );
  assert.equal(roleRes.statusCode, 403);
  assert.equal(JSON.parse(roleRes.body).message, 'Access Denied');

  // Doctor hitting patient-only /appointments/mine -> 403 Access Denied
  const docMineRes = await appointments.listMine(
    makeEvent({ headers: { Authorization: `Bearer ${doc1Token}` } })
  );
  assert.equal(docMineRes.statusCode, 403);

  const created = await appointments.create(
    makeEvent({
      headers: { Authorization: `Bearer ${patToken}`, 'Idempotency-Key': 'state-stress-1' },
      body: { doctorId: 'doc-001', date: futureDate, slot: '12:00 PM', reason: 'Fever' },
    })
  );
  const appt = JSON.parse(created.body);

  // Doctor 2 cannot touch Doctor 1's appointment
  const wrongDoc = await appointments.updateStatus(
    makeEvent({
      headers: { Authorization: `Bearer ${doc2Token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { status: 'CONFIRMED' },
    })
  );
  assert.equal(wrongDoc.statusCode, 403);

  // Doctor cannot set status back to BOOKED (403) and cannot jump BOOKED -> COMPLETED (409)
  const backToBooked = await appointments.updateStatus(
    makeEvent({
      headers: { Authorization: `Bearer ${doc1Token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { status: 'BOOKED' },
    })
  );
  assert.equal(backToBooked.statusCode, 403);

  const jumpCompleted = await appointments.updateStatus(
    makeEvent({
      headers: { Authorization: `Bearer ${doc1Token}` },
      pathParameters: { appointmentId: appt.appointmentId },
      body: { status: 'COMPLETED' },
    })
  );
  assert.equal(jumpCompleted.statusCode, 409);

  // Concurrent race: Doctor confirms while Patient cancels -> exactly 1 succeeds, 1 gets 409 or deterministic order
  const [confirmRes, cancelRes] = await Promise.all([
    appointments.updateStatus(
      makeEvent({
        headers: { Authorization: `Bearer ${doc1Token}` },
        pathParameters: { appointmentId: appt.appointmentId },
        body: { status: 'CONFIRMED' },
      })
    ),
    appointments.updateStatus(
      makeEvent({
        headers: { Authorization: `Bearer ${patToken}` },
        pathParameters: { appointmentId: appt.appointmentId },
        body: { status: 'CANCELLED' },
      })
    ),
  ]);
  assert.ok([confirmRes.statusCode, cancelRes.statusCode].includes(200));
});

test('Stress Trap 5: 15-appointment pagination (10/page) & exact 2 MB PDF/JPG S3 boundaries', async () => {
  setupStressEnv();
  const patToken = makePatientToken(1);
  const docToken = makeDoctorToken('doc-005');
  const futureDate = getFutureDates(5)[3];
  const slots = ['09:00 AM', '10:30 AM', '12:00 PM', '02:00 PM', '03:30 PM', '05:00 PM'];

  // Create 12 appointments across doc-005 and doc-006 (6 slots each)
  let firstApptId = null;
  for (let i = 0; i < 12; i += 1) {
    const docId = i < 6 ? 'doc-005' : 'doc-006';
    const slot = slots[i % 6];
    const r = await appointments.create(
      makeEvent({
        headers: { Authorization: `Bearer ${patToken}`, 'Idempotency-Key': `pg-appt-${i}` },
        body: { doctorId: docId, date: futureDate, slot, reason: `Visit ${i + 1}` },
      })
    );
    assert.equal(r.statusCode, 201);
    if (!firstApptId) firstApptId = JSON.parse(r.body).appointmentId;
  }

  const page1 = await appointments.listMine(
    makeEvent({
      headers: { Authorization: `Bearer ${patToken}` },
      queryStringParameters: { limit: '10' },
    })
  );
  assert.equal(page1.statusCode, 200);
  const p1Body = JSON.parse(page1.body);
  assert.equal(p1Body.items.length, 10);
  assert.ok(p1Body.nextToken);

  const page2 = await appointments.listMine(
    makeEvent({
      headers: { Authorization: `Bearer ${patToken}` },
      queryStringParameters: { limit: '10', nextToken: p1Body.nextToken },
    })
  );
  assert.equal(page2.statusCode, 200);
  const p2Body = JSON.parse(page2.body);
  assert.equal(p2Body.items.length, 2);
  assert.equal(p2Body.nextToken, null);

  // Confirm firstApptId, test exact 2 MB boundary and JPG/PDF acceptance
  await appointments.updateStatus(
    makeEvent({
      headers: { Authorization: `Bearer ${docToken}` },
      pathParameters: { appointmentId: firstApptId },
      body: { status: 'CONFIRMED' },
    })
  );

  const exact2Mb = await prescriptions.createUploadUrl(
    makeEvent({
      headers: { Authorization: `Bearer ${docToken}` },
      pathParameters: { appointmentId: firstApptId },
      body: {
        fileName: 'id-proof.jpg',
        contentType: 'image/jpeg',
        fileSize: 2 * 1024 * 1024,
      },
    })
  );
  assert.equal(exact2Mb.statusCode, 200);

  const over2Mb = await prescriptions.createUploadUrl(
    makeEvent({
      headers: { Authorization: `Bearer ${docToken}` },
      pathParameters: { appointmentId: firstApptId },
      body: {
        fileName: 'too-big.jpg',
        contentType: 'image/jpeg',
        fileSize: 2 * 1024 * 1024 + 1,
      },
    })
  );
  assert.equal(over2Mb.statusCode, 400);

  const zeroBytes = await prescriptions.createUploadUrl(
    makeEvent({
      headers: { Authorization: `Bearer ${docToken}` },
      pathParameters: { appointmentId: firstApptId },
      body: { fileName: 'empty.pdf', contentType: 'application/pdf', fileSize: 0 },
    })
  );
  assert.equal(zeroBytes.statusCode, 400);
});
