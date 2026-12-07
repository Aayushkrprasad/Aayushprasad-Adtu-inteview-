const { randomUUID } = require('crypto');
const { GetCommand, UpdateCommand } = require('@aws-sdk/lib-dynamodb');
const { PutObjectCommand, GetObjectCommand, HeadObjectCommand } = require('@aws-sdk/client-s3');
const { getSignedUrl } = require('@aws-sdk/s3-request-presigner');
const { getDb, getS3 } = require('./lib/db');
const { res, parseJsonBody } = require('./lib/http');
const { requireAuth } = require('./lib/auth');

const MAX_FILE_SIZE_BYTES = 2 * 1024 * 1024; // 2 MB
const ALLOWED_MIME_TYPES = {
  'application/pdf': 'pdf',
  'image/jpeg': 'jpg',
};
const PRESCRIPTION_ALLOWED_STATUSES = ['CONFIRMED', 'COMPLETED'];

let urlSigner = getSignedUrl;
let objectVerifier = async (bucket, key) => {
  try {
    await getS3().send(new HeadObjectCommand({ Bucket: bucket, Key: key }));
    return true;
  } catch (err) {
    if (err.name === 'NotFound' || err.$metadata?.httpStatusCode === 404) {
      return false;
    }
    throw err;
  }
};

function setUrlSigner(fn) {
  urlSigner = fn;
}

function setObjectVerifier(fn) {
  objectVerifier = fn;
}

function canAccessAppointment(user, appt) {
  const isPatientOwner = user.role === 'patient' && appt.patientId === user.userId;
  const isAssignedDoctor =
    user.role === 'doctor' && Boolean(user.doctorId) && appt.doctorId === user.doctorId;
  return isPatientOwner || isAssignedDoctor;
}

exports.setUrlSigner = setUrlSigner;
exports.setObjectVerifier = setObjectVerifier;

exports.createUploadUrl = async (event) => {
  try {
    const auth = requireAuth(event);
    if (!auth.ok) return auth.response;

    const appointmentId = event?.pathParameters?.appointmentId;
    if (!appointmentId) return res(400, { message: 'appointmentId is required' });

    const body = parseJsonBody(event);
    const fileName = (body.fileName || '').trim();
    const contentType = (body.contentType || '').trim().toLowerCase();
    const fileSize = Number(body.fileSize);

    const ext = ALLOWED_MIME_TYPES[contentType];
    if (!ext) {
      return res(400, {
        message: 'Only PDF (application/pdf) and JPG (image/jpeg) files are allowed',
      });
    }

    if (!Number.isFinite(fileSize) || fileSize <= 0 || fileSize > MAX_FILE_SIZE_BYTES) {
      return res(400, {
        message: 'File size must be greater than 0 and at most 2 MB (2097152 bytes)',
      });
    }

    if (!fileName) {
      return res(400, { message: 'fileName is required' });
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

    if (!canAccessAppointment(auth.user, appt)) {
      return res(403, { message: 'Access Denied' });
    }

    if (!PRESCRIPTION_ALLOWED_STATUSES.includes(appt.status)) {
      return res(409, {
        message: 'Prescription and document upload is only allowed after appointment is CONFIRMED',
      });
    }

    const bucket = process.env.PRESCRIPTIONS_BUCKET;
    if (!bucket) {
      return res(500, { message: 'PRESCRIPTIONS_BUCKET is not configured' });
    }

    const objectKey = `prescriptions/${appointmentId}/${randomUUID()}.${ext}`;
    const command = new PutObjectCommand({
      Bucket: bucket,
      Key: objectKey,
      ContentType: contentType,
      ContentLength: fileSize,
    });

    const uploadUrl = await urlSigner(getS3(), command, { expiresIn: 300 });
    const now = new Date().toISOString();

    await db.send(
      new UpdateCommand({
        TableName: process.env.APPOINTMENTS_TABLE,
        Key: { appointmentId },
        UpdateExpression:
          'SET prescriptionKey = :key, prescriptionFileName = :fname, prescriptionContentType = :ctype, prescriptionSize = :fsize, prescriptionUploadedBy = :uid, updatedAt = :now',
        ConditionExpression: '#s IN (:confirmed, :completed)',
        ExpressionAttributeNames: { '#s': 'status' },
        ExpressionAttributeValues: {
          ':key': objectKey,
          ':fname': fileName.slice(0, 120),
          ':ctype': contentType,
          ':fsize': fileSize,
          ':uid': auth.user.userId,
          ':now': now,
          ':confirmed': 'CONFIRMED',
          ':completed': 'COMPLETED',
        },
      })
    );

    return res(200, {
      uploadUrl,
      objectKey,
      contentType,
      maxSizeBytes: MAX_FILE_SIZE_BYTES,
      expiresIn: 300,
    });
  } catch (err) {
    if (err.name === 'ConditionalCheckFailedException') {
      return res(409, {
        message: 'Prescription and document upload is only allowed after appointment is CONFIRMED',
      });
    }
    return res(err.statusCode || 500, { message: err.message || 'Failed to generate upload URL' });
  }
};

exports.getPrescription = async (event) => {
  try {
    const auth = requireAuth(event);
    if (!auth.ok) return auth.response;

    const appointmentId = event?.pathParameters?.appointmentId;
    if (!appointmentId) return res(400, { message: 'appointmentId is required' });

    const db = getDb();
    const found = await db.send(
      new GetCommand({
        TableName: process.env.APPOINTMENTS_TABLE,
        Key: { appointmentId },
      })
    );
    const appt = found.Item;
    if (!appt) return res(404, { message: 'Appointment not found' });

    if (!canAccessAppointment(auth.user, appt)) {
      return res(403, { message: 'Access Denied' });
    }

    if (!PRESCRIPTION_ALLOWED_STATUSES.includes(appt.status)) {
      return res(409, {
        message: 'Prescription is unavailable until appointment is CONFIRMED',
      });
    }

    if (!appt.prescriptionKey) {
      return res(404, { message: 'No prescription uploaded for this appointment' });
    }

    const bucket = process.env.PRESCRIPTIONS_BUCKET;
    if (!bucket) {
      return res(500, { message: 'PRESCRIPTIONS_BUCKET is not configured' });
    }

    const existsInS3 = await objectVerifier(bucket, appt.prescriptionKey);
    if (!existsInS3) {
      return res(404, { message: 'Prescription file has not been uploaded to S3 yet' });
    }

    const downloadUrl = await urlSigner(
      getS3(),
      new GetObjectCommand({
        Bucket: bucket,
        Key: appt.prescriptionKey,
      }),
      { expiresIn: 300 }
    );

    return res(200, {
      downloadUrl,
      objectKey: appt.prescriptionKey,
      fileName: appt.prescriptionFileName,
      contentType: appt.prescriptionContentType,
      sizeBytes: appt.prescriptionSize,
      expiresIn: 300,
    });
  } catch (err) {
    return res(err.statusCode || 500, { message: err.message || 'Failed to get prescription' });
  }
};
