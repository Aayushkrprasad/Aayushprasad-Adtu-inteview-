const { QueryCommand, GetCommand } = require('@aws-sdk/lib-dynamodb');
const { getDb } = require('./lib/db');
const { res, encodeNextToken, decodeNextToken, parseLimit } = require('./lib/http');

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

function parseSlotMinutes(slotLabel) {
  const m = /^(\d{1,2}):(\d{2})\s*(AM|PM)$/i.exec((slotLabel || '').trim());
  if (!m) return 9999;
  let hh = Number(m[1]);
  const mm = Number(m[2]);
  const period = m[3].toUpperCase();
  if (period === 'PM' && hh !== 12) hh += 12;
  if (period === 'AM' && hh === 12) hh = 0;
  return hh * 60 + mm;
}

exports.list = async (event) => {
  try {
    const db = getDb();
    const qs = event?.queryStringParameters || {};
    const q = (qs.q || '').trim().toLowerCase();
    const specialty = (qs.specialty || '').trim();
    const limit = parseLimit(qs.limit, 10, 50);
    let cursor = decodeNextToken(qs.nextToken);

    const useSpecialtyIndex = Boolean(specialty && specialty.toLowerCase() !== 'all');
    const indexName = useSpecialtyIndex ? 'SpecialtyIndex' : 'CatalogIndex';
    const keyExpr = '#idxKey = :k';
    const keyNames = { '#idxKey': useSpecialtyIndex ? 'specialty' : 'catalog' };
    const keyVal = useSpecialtyIndex ? specialty : 'DOCTOR';

    const items = [];
    let lastScannedKey = null;

    // Loop pages safely so search queries still return up to `limit` items without skipping records.
    do {
      const command = new QueryCommand({
        TableName: process.env.DOCTORS_TABLE,
        IndexName: indexName,
        KeyConditionExpression: keyExpr,
        ExpressionAttributeNames: keyNames,
        ExpressionAttributeValues: { ':k': keyVal },
        ScanIndexForward: true,
        Limit: Math.max(limit * 2, 20),
        ExclusiveStartKey: cursor,
      });

      const result = await db.send(command);
      const batch = result.Items || [];

      for (let i = 0; i < batch.length; i += 1) {
        const doc = batch[i];
        const matchesQuery =
          !q ||
          `${doc.name || ''} ${doc.specialty || ''} ${doc.bio || ''}`.toLowerCase().includes(q);
        if (matchesQuery) {
          items.push(doc);
          if (items.length === limit) {
            const hasMoreInBatch = i < batch.length - 1;
            const hasMoreInTable = Boolean(result.LastEvaluatedKey);
            if (hasMoreInBatch || hasMoreInTable) {
              lastScannedKey = useSpecialtyIndex
                ? { doctorId: doc.doctorId, specialty: doc.specialty }
                : { doctorId: doc.doctorId, catalog: doc.catalog || 'DOCTOR' };
            } else {
              lastScannedKey = null;
            }
            break;
          }
        }
      }

      if (items.length === limit) break;
      cursor = result.LastEvaluatedKey;
      lastScannedKey = cursor || null;
    } while (cursor);

    let total = null;
    if (!q) {
      const countRes = await db.send(
        new QueryCommand({
          TableName: process.env.DOCTORS_TABLE,
          IndexName: indexName,
          KeyConditionExpression: keyExpr,
          ExpressionAttributeNames: keyNames,
          ExpressionAttributeValues: { ':k': keyVal },
          Select: 'COUNT',
        })
      );
      total = countRes.Count ?? null;
    }

    return res(200, {
      items,
      pageSize: limit,
      count: items.length,
      total,
      nextToken: encodeNextToken(lastScannedKey),
    });
  } catch (err) {
    return res(err.statusCode || 500, { message: err.message || 'Failed to fetch doctors' });
  }
};

exports.getOne = async (event) => {
  try {
    const doctorId = event?.pathParameters?.doctorId;
    if (!doctorId) return res(400, { message: 'doctorId is required' });

    const db = getDb();
    const found = await db.send(
      new GetCommand({
        TableName: process.env.DOCTORS_TABLE,
        Key: { doctorId },
      })
    );
    if (!found.Item) return res(404, { message: 'Doctor not found' });
    return res(200, found.Item);
  } catch (err) {
    return res(err.statusCode || 500, { message: err.message || 'Failed to fetch doctor' });
  }
};

exports.listSlots = async (event) => {
  try {
    const doctorId = event?.pathParameters?.doctorId;
    const date = (event?.queryStringParameters?.date || '').trim();
    if (!doctorId) return res(400, { message: 'doctorId is required' });
    if (!DATE_RE.test(date)) {
      return res(400, { message: 'date query parameter is required in YYYY-MM-DD format' });
    }

    const db = getDb();
    const doctorDate = `${doctorId}#${date}`;
    const result = await db.send(
      new QueryCommand({
        TableName: process.env.SLOTS_TABLE,
        IndexName: 'DoctorDateSlotsIndex',
        KeyConditionExpression: 'doctorDate = :dd',
        ExpressionAttributeValues: { ':dd': doctorDate },
      })
    );

    const slots = (result.Items || []).sort(
      (a, b) => parseSlotMinutes(a.slot) - parseSlotMinutes(b.slot)
    );

    return res(200, {
      doctorId,
      date,
      items: slots,
    });
  } catch (err) {
    return res(err.statusCode || 500, { message: err.message || 'Failed to fetch slots' });
  }
};
