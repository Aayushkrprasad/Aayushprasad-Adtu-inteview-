const { randomUUID } = require('crypto');
const { DynamoDBClient } = require('@aws-sdk/client-dynamodb');
const { DynamoDBDocumentClient, PutCommand, GetCommand, UpdateCommand, TransactWriteCommand } = require('@aws-sdk/lib-dynamodb');
const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const cors = { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*' };
const res = (statusCode, body) => ({ statusCode, headers: cors, body: JSON.stringify(body) });

exports.create = async (event) => {
  try {
    const claims = event.requestContext?.authorizer?.claims;
    if (!claims) return res(401, { message: 'Authentication required' });
    const patientId = claims.sub;
    const { doctorId, date, slot, reason, idempotencyKey } = JSON.parse(event.body || '{}');
    if (!doctorId || !date || !slot || !reason?.trim() || !idempotencyKey) return res(400, { message: 'doctorId, date, slot, reason and idempotencyKey are required' });
    const appointmentId = randomUUID();
    const slotId = `${doctorId}#${date}#${slot}`;
    const now = new Date().toISOString();
    const appointment = { appointmentId, patientId, doctorId, date, slot, reason: reason.trim(), status: 'BOOKED', createdAt: now, updatedAt: now, idempotencyKey };
    // Slot reservation and appointment creation must be atomic.
    await db.send(new TransactWriteCommand({ TransactItems: [
      { Update: { TableName: process.env.SLOTS_TABLE, Key: { slotId }, UpdateExpression: 'SET booked = :yes, appointmentId = :aid', ConditionExpression: 'attribute_exists(slotId) AND available = :yes', ExpressionAttributeValues: { ':yes': true, ':aid': appointmentId } } },
      { Put: { TableName: process.env.APPOINTMENTS_TABLE, Item: appointment, ConditionExpression: 'attribute_not_exists(appointmentId)' } }
    ] }));
    return res(201, appointment);
  } catch (e) { return res(409, { message: 'Slot unavailable or request conflict', detail: e.message }); }
};

exports.updateStatus = async (event) => {
  try {
    const claims = event.requestContext?.authorizer?.claims;
    if (!claims) return res(401, { message: 'Authentication required' });
    const role = claims['custom:role'];
    const appointmentId = event.pathParameters.appointmentId;
    const { status } = JSON.parse(event.body || '{}');
    const found = await db.send(new GetCommand({ TableName: process.env.APPOINTMENTS_TABLE, Key: { appointmentId } }));
    const appt = found.Item;
    if (!appt) return res(404, { message: 'Appointment not found' });
    const isPatientOwner = role === 'patient' && appt.patientId === claims.sub;
    const isAssignedDoctor = role === 'doctor' && appt.doctorId === claims['custom:doctorId'];
    if (!isPatientOwner && !isAssignedDoctor) return res(403, { message: 'Not authorized for this appointment' });
    const allowed = (isAssignedDoctor && ['CONFIRMED', 'CANCELLED', 'COMPLETED'].includes(status)) ||
                    (isPatientOwner && status === 'CANCELLED');
    if (!allowed) return res(403, { message: 'Role cannot perform this action' });
    const transitions = { BOOKED: ['CONFIRMED', 'CANCELLED'], CONFIRMED: ['COMPLETED', 'CANCELLED'], COMPLETED: [], CANCELLED: [] };
    if (!(transitions[appt.status] || []).includes(status)) return res(409, { message: 'Invalid status transition' });
    const updated = await db.send(new UpdateCommand({
      TableName: process.env.APPOINTMENTS_TABLE, Key: { appointmentId },
      UpdateExpression: 'SET #s = :next, updatedAt = :now',
      ConditionExpression: '#s = :old',
      ExpressionAttributeNames: { '#s': 'status' },
      ExpressionAttributeValues: { ':next': status, ':old': appt.status, ':now': new Date().toISOString() },
      ReturnValues: 'ALL_NEW'
    }));
    return res(200, updated.Attributes);
  } catch (e) { return res(400, { message: e.message }); }
};
