const { randomUUID, createHash } = require('crypto');
const {
  GetCommand,
  QueryCommand,
  UpdateCommand,
  TransactWriteCommand,
} = require('@aws-sdk/lib-dynamodb');
const { getDb } = require('./lib/db');
const {
  res,
  parseJsonBody,
  encodeNextToken,
  decodeNextToken,
  parseLimit,
  getHeader,
} = require('./lib/http');
const { requireAuth, requireRole } = require('./lib/auth');

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

const TRANSITIONS = {
  BOOKED: ['CONFIRMED', 'CANCELLED'],
  CONFIRMED: ['COMPLETED', 'CANCELLED'],
  COMPLETED: [],
  CANCELLED: [],
};

function isValidCalendarDate(dateStr) {
  if (!DATE_RE.test(dateStr)) return false;
  const [y, m, d] = dateStr.split('-').map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d));
  return (
    dt.getUTCFullYear() === y &&
    dt.getUTCMonth() === m - 1 &&
    dt.getUTCDate() === d
  );
}

function getTodayDateString() {
  return process.env.CAREBOOK_TODAY_DATE || new Date().toISOString().slice(0, 10);
}

exports.create = async (event) => {
  try {
    const auth = requireAuth(event);
    if (!auth.ok) return auth.response;

    const roleCheck = requireRole(auth.user, ['patient']);
    if (!roleCheck.ok) return roleCheck.response;

    const body = parseJsonBody(event);
    const idempotencyKeyRaw = (
      getHeader(event, 'Idempotency-Key') ||
      body.idempotencyKey ||
      ''
    ).trim();

    const doctorId = (body.doctorId || '').trim();
    const date = (body.date || '').trim();
    const slot = (body.slot || '').trim();
    const reason = (body.reason || '').trim();
    const rawPayMethod = (body.paymentMethod || 'CASH_AT_CLINIC').trim().toUpperCase();
    const paymentMethod = rawPayMethod === 'UPI_DEMO' ? 'UPI_DEMO' : 'CASH_AT_CLINIC';

    if (!doctorId || !date || !slot || !reason || !idempotencyKeyRaw) {
      return res(400, {
        message: 'doctorId, date, slot, reason and idempotencyKey are required',
      });
    }

    if (!isValidCalendarDate(date)) {
      return res(400, { message: 'date must be a valid YYYY-MM-DD date' });
    }

    if (date < getTodayDateString()) {
      return res(400, { message: 'Past dates are not allowed for booking' });
    }

    if (reason.length < 3 || reason.length > 500) {
      return res(400, { message: 'reason must be between 3 and 500 characters' });
    }

    const db = getDb();
    const patientId = auth.user.userId;
    const scopedIdempotencyKey = `${patientId}#${idempotencyKeyRaw}`;
    const requestHash = createHash('sha256')
      .update(JSON.stringify({ doctorId, date, slot, reason }))
      .digest('hex');

    // Trap 1: Return original appointment on duplicate tap / retry; reject mismatched payload reuse.
    const existingIdem = await db.send(
      new GetCommand({
        TableName: process.env.IDEMPOTENCY_TABLE,
        Key: { idempotencyKey: scopedIdempotencyKey },
      })
    );
    if (existingIdem.Item?.responseBody) {
      if (existingIdem.Item.requestHash && existingIdem.Item.requestHash !== requestHash) {
        return res(409, {
          message: 'Idempotency-Key already used with different booking details',
        });
      }
      return res(existingIdem.Item.statusCode || 200, {
        ...existingIdem.Item.responseBody,
        idempotentReplay: true,
      });
    }

    // Resolve doctor snapshot server-side (never trust client-supplied fee/name).
    const doctorRes = await db.send(
      new GetCommand({
        TableName: process.env.DOCTORS_TABLE,
        Key: { doctorId },
      })
    );
    if (!doctorRes.Item) {
      return res(404, { message: 'Doctor not found' });
    }
    const doctor = doctorRes.Item;

    const appointmentId = `CB-${randomUUID().slice(0, 8)}`;
    const slotId = `${doctorId}#${date}#${slot}`;
    const now = new Date().toISOString();
    const expiresAt = Math.floor(Date.now() / 1000) + 24 * 60 * 60;

    const appointment = {
      appointmentId,
      patientId,
      patientName: auth.user.name,
      doctorId,
      doctorName: doctor.name,
      specialty: doctor.specialty,
      fee: doctor.fee,
      bookingFee: 0,
      totalAmount: doctor.fee,
      paymentMethod,
      paymentStatus: paymentMethod === 'UPI_DEMO' ? 'PAID_DEMO' : 'PAY_AT_CLINIC',
      date,
      slot,
      reason,
      status: 'BOOKED',
      createdAt: now,
      updatedAt: now,
      idempotencyKey: idempotencyKeyRaw,
    };

    try {
      // Trap 2: Atomic reservation (availableCount never < 0) + appointment + idempotency key.
      await db.send(
        new TransactWriteCommand({
          TransactItems: [
            {
              Update: {
                TableName: process.env.SLOTS_TABLE,
                Key: { slotId },
                UpdateExpression:
                  'SET availableCount = availableCount - :one, available = :false, booked = :true, appointmentId = :aid, updatedAt = :now',
                ConditionExpression:
                  'attribute_exists(slotId) AND available = :true AND availableCount >= :one',
                ExpressionAttributeValues: {
                  ':one': 1,
                  ':true': true,
                  ':false': false,
                  ':aid': appointmentId,
                  ':now': now,
                },
              },
            },
            {
              Put: {
                TableName: process.env.APPOINTMENTS_TABLE,
                Item: appointment,
                ConditionExpression: 'attribute_not_exists(appointmentId)',
              },
            },
            {
              Put: {
                TableName: process.env.IDEMPOTENCY_TABLE,
                Item: {
                  idempotencyKey: scopedIdempotencyKey,
                  patientId,
                  appointmentId,
                  requestHash,
                  statusCode: 201,
                  responseBody: appointment,
                  createdAt: now,
                  expiresAt,
                },
                ConditionExpression: 'attribute_not_exists(idempotencyKey)',
              },
            },
          ],
        })
      );
    } catch (txErr) {
      if (txErr.name === 'TransactionCanceledException') {
        const reasons = txErr.CancellationReasons || [];
        // Concurrent identical idempotency key race: return original record.
        if (reasons[2]?.Code === 'ConditionalCheckFailed') {
          const winner = await db.send(
            new GetCommand({
              TableName: process.env.IDEMPOTENCY_TABLE,
              Key: { idempotencyKey: scopedIdempotencyKey },
            })
          );
          if (winner.Item?.responseBody) {
            if (winner.Item.requestHash && winner.Item.requestHash !== requestHash) {
              return res(409, {
                message: 'Idempotency-Key already used with different booking details',
              });
            }
            return res(200, { ...winner.Item.responseBody, idempotentReplay: true });
          }
        }
        return res(409, { message: 'Slot Not Available' });
      }
      throw txErr;
    }

    return res(201, appointment);
  } catch (err) {
    return res(err.statusCode || 500, { message: err.message || 'Failed to create appointment' });
  }
};

async function listByIndex({ indexName, keyName, keyValue, qs }) {
  const db = getDb();
  const limit = parseLimit(qs.limit, 10, 50);
  const filter = (qs.filter || 'all').toLowerCase();
  let cursor = decodeNextToken(qs.nextToken);

  const filterStatuses =
    filter === 'upcoming'
      ? ['BOOKED', 'CONFIRMED']
      : filter === 'past'
        ? ['COMPLETED', 'CANCELLED']
        : null;

  const items = [];
  let lastKey = null;

  do {
    const result = await db.send(
      new QueryCommand({
        TableName: process.env.APPOINTMENTS_TABLE,
        IndexName: indexName,
        KeyConditionExpression: `${keyName} = :val`,
        ExpressionAttributeValues: { ':val': keyValue },
        ScanIndexForward: false,
        Limit: Math.max(limit * 2, 20),
        ExclusiveStartKey: cursor,
      })
    );

    const batch = result.Items || [];
    for (let i = 0; i < batch.length; i += 1) {
      const appt = batch[i];
      if (!filterStatuses || filterStatuses.includes(appt.status)) {
        items.push(appt);
        if (items.length === limit) {
          const hasMore = i < batch.length - 1 || Boolean(result.LastEvaluatedKey);
          lastKey = hasMore
            ? {
                appointmentId: appt.appointmentId,
                [keyName]: appt[keyName],
                createdAt: appt.createdAt,
              }
            : null;
          break;
        }
      }
    }

    if (items.length === limit) break;
    cursor = result.LastEvaluatedKey;
    lastKey = cursor || null;
  } while (cursor);

  return {
    items,
    pageSize: limit,
    count: items.length,
    nextToken: encodeNextToken(lastKey),
  };
}

exports.listMine = async (event) => {
  try {
    const auth = requireAuth(event);
    if (!auth.ok) return auth.response;

    const roleCheck = requireRole(auth.user, ['patient']);
    if (!roleCheck.ok) return roleCheck.response;

    const data = await listByIndex({
      indexName: 'PatientAppointments',
      keyName: 'patientId',
      keyValue: auth.user.userId,
      qs: event?.queryStringParameters || {},
    });
    return res(200, data);
  } catch (err) {
    return res(err.statusCode || 500, { message: err.message || 'Failed to fetch appointments' });
  }
};

exports.listDoctor = async (event) => {
  try {
    const auth = requireAuth(event);
    if (!auth.ok) return auth.response;

    // Trap 3: Patient trying to access doctor dashboard gets 403 Access Denied.
    const roleCheck = requireRole(auth.user, ['doctor']);
    if (!roleCheck.ok) return roleCheck.response;

    if (!auth.user.doctorId) {
      return res(403, { message: 'Access Denied' });
    }

    const data = await listByIndex({
      indexName: 'DoctorAppointments',
      keyName: 'doctorId',
      keyValue: auth.user.doctorId,
      qs: event?.queryStringParameters || {},
    });
    return res(200, data);
  } catch (err) {
    return res(err.statusCode || 500, { message: err.message || 'Failed to fetch doctor appointments' });
  }
};

async function performStatusTransition(event, forcedStatus) {
  const auth = requireAuth(event);
  if (!auth.ok) return auth.response;

  const appointmentId = event?.pathParameters?.appointmentId;
  if (!appointmentId) return res(400, { message: 'appointmentId is required' });

  const body = forcedStatus ? { status: forcedStatus } : parseJsonBody(event);
  const nextStatus = (body.status || '').trim().toUpperCase();
  if (!['BOOKED', 'CONFIRMED', 'COMPLETED', 'CANCELLED'].includes(nextStatus)) {
    return res(400, { message: 'Invalid status value' });
  }

  const db = getDb();
  const found = await db.send(
    new GetCommand({
      TableName: process.env.APPOINTMENTS_TABLE,
      Key: { appointmentId },
    })
  );
  const appt = found.Item;
  if (!appt) return res(404, { message: 'Appointment not found' });

  // Trap 3: Strict ownership & role checks from verified JWT claims.
  const isPatientOwner = auth.user.role === 'patient' && appt.patientId === auth.user.userId;
  const isAssignedDoctor =
    auth.user.role === 'doctor' && Boolean(auth.user.doctorId) && appt.doctorId === auth.user.doctorId;

  if (!isPatientOwner && !isAssignedDoctor) {
    return res(403, { message: 'Access Denied' });
  }

  const roleAllowed =
    (isAssignedDoctor && ['CONFIRMED', 'CANCELLED', 'COMPLETED'].includes(nextStatus)) ||
    (isPatientOwner && nextStatus === 'CANCELLED');
  if (!roleAllowed) {
    return res(403, { message: 'Access Denied' });
  }

  // Trap 4: Strict status flow enforcement (no skipping, no exit from COMPLETED/CANCELLED).
  const allowedNext = TRANSITIONS[appt.status] || [];
  if (!allowedNext.includes(nextStatus)) {
    return res(409, {
      message: `Invalid status transition from ${appt.status} to ${nextStatus}`,
    });
  }

  const now = new Date().toISOString();

  try {
    if (nextStatus === 'CANCELLED') {
      const slotId = `${appt.doctorId}#${appt.date}#${appt.slot}`;
      await db.send(
        new TransactWriteCommand({
          TransactItems: [
            {
              Update: {
                TableName: process.env.APPOINTMENTS_TABLE,
                Key: { appointmentId },
                UpdateExpression: 'SET #s = :next, updatedAt = :now',
                ConditionExpression: '#s = :old',
                ExpressionAttributeNames: { '#s': 'status' },
                ExpressionAttributeValues: {
                  ':next': nextStatus,
                  ':old': appt.status,
                  ':now': now,
                },
              },
            },
            {
              Update: {
                TableName: process.env.SLOTS_TABLE,
                Key: { slotId },
                UpdateExpression:
                  'SET availableCount = :one, available = :true, booked = :false, appointmentId = :null, updatedAt = :now',
                ConditionExpression: 'attribute_exists(slotId) AND appointmentId = :aid',
                ExpressionAttributeValues: {
                  ':one': 1,
                  ':true': true,
                  ':false': false,
                  ':null': null,
                  ':aid': appointmentId,
                  ':now': now,
                },
              },
            },
          ],
        })
      );
      return res(200, { ...appt, status: nextStatus, updatedAt: now });
    }

    const updated = await db.send(
      new UpdateCommand({
        TableName: process.env.APPOINTMENTS_TABLE,
        Key: { appointmentId },
        UpdateExpression: 'SET #s = :next, updatedAt = :now',
        ConditionExpression: '#s = :old',
        ExpressionAttributeNames: { '#s': 'status' },
        ExpressionAttributeValues: {
          ':next': nextStatus,
          ':old': appt.status,
          ':now': now,
        },
        ReturnValues: 'ALL_NEW',
      })
    );
    return res(200, updated.Attributes);
  } catch (err) {
    if (
      err.name === 'ConditionalCheckFailedException' ||
      err.name === 'TransactionCanceledException'
    ) {
      return res(409, { message: 'Appointment status conflict; please refresh and retry' });
    }
    throw err;
  }
}

exports.updateStatus = async (event) => {
  try {
    return await performStatusTransition(event, null);
  } catch (err) {
    return res(err.statusCode || 500, { message: err.message || 'Failed to update status' });
  }
};

exports.cancelDelete = async (event) => {
  try {
    return await performStatusTransition(event, 'CANCELLED');
  } catch (err) {
    return res(err.statusCode || 500, { message: err.message || 'Failed to cancel appointment' });
  }
};
