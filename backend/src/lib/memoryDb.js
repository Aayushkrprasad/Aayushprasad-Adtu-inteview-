const { buildDoctors, buildSlotsForDoctors } = require('../seedData');

function clone(obj) {
  return obj === undefined ? undefined : JSON.parse(JSON.stringify(obj));
}

function getPrimaryKeyName(tableName, env) {
  if (tableName === (env.USERS_TABLE || 'CareBookUsers')) return 'email';
  if (tableName === env.DOCTORS_TABLE) return 'doctorId';
  if (tableName === env.SLOTS_TABLE) return 'slotId';
  if (tableName === env.APPOINTMENTS_TABLE) return 'appointmentId';
  if (tableName === env.IDEMPOTENCY_TABLE) return 'idempotencyKey';
  throw new Error(`Unknown table: ${tableName}`);
}

function resolveName(token, names = {}) {
  return names[token] || token;
}

function evaluateCondition(item, expr, names = {}, values = {}) {
  if (!expr) return true;
  const parts = expr.split(/\s+AND\s+/);
  for (const rawPart of parts) {
    const part = rawPart.trim();

    let m = /^attribute_exists\(([^)]+)\)$/.exec(part);
    if (m) {
      const attr = resolveName(m[1].trim(), names);
      if (!item || item[attr] === undefined) return false;
      continue;
    }

    m = /^attribute_not_exists\(([^)]+)\)$/.exec(part);
    if (m) {
      const attr = resolveName(m[1].trim(), names);
      if (item && item[attr] !== undefined) return false;
      continue;
    }

    m = /^([^\s]+)\s*>=\s*([^\s]+)$/.exec(part);
    if (m) {
      const attr = resolveName(m[1], names);
      const val = values[m[2]];
      if (!item || Number(item[attr]) < Number(val)) return false;
      continue;
    }

    m = /^([^\s]+)\s*=\s*([^\s]+)$/.exec(part);
    if (m) {
      const attr = resolveName(m[1], names);
      const val = values[m[2]];
      if (!item || item[attr] !== val) return false;
      continue;
    }

    m = /^([^\s]+)\s+IN\s+\(([^)]+)\)$/.exec(part);
    if (m) {
      const attr = resolveName(m[1], names);
      const allowed = m[2].split(',').map((t) => values[t.trim()]);
      if (!item || !allowed.includes(item[attr])) return false;
      continue;
    }

    throw new Error(`Unsupported ConditionExpression clause in memoryDb: ${part}`);
  }
  return true;
}

function applyUpdate(item, updateExpr, names = {}, values = {}) {
  const cleaned = updateExpr.replace(/^SET\s+/i, '');
  const assignments = cleaned.split(',').map((s) => s.trim());
  const next = clone(item) || {};

  for (const assign of assignments) {
    const dec = /^([^\s]+)\s*=\s*([^\s]+)\s*-\s*([^\s]+)$/.exec(assign);
    if (dec) {
      const target = resolveName(dec[1], names);
      const base = resolveName(dec[2], names);
      const subVal = Number(values[dec[3]]);
      next[target] = Number(next[base] || 0) - subVal;
      continue;
    }

    const eq = /^([^\s]+)\s*=\s*([^\s]+)$/.exec(assign);
    if (eq) {
      const target = resolveName(eq[1], names);
      next[target] = values[eq[2]];
      continue;
    }

    throw new Error(`Unsupported UpdateExpression clause in memoryDb: ${assign}`);
  }

  return next;
}

function createMemoryDb({ seed = true, env = process.env } = {}) {
  const tables = new Map();
  const tableNames = [
    env.USERS_TABLE || 'CareBookUsers',
    env.DOCTORS_TABLE || 'CareBookDoctors',
    env.SLOTS_TABLE || 'CareBookSlots',
    env.APPOINTMENTS_TABLE || 'CareBookAppointments',
    env.IDEMPOTENCY_TABLE || 'CareBookIdempotencyKeys',
  ];
  for (const name of tableNames) tables.set(name, new Map());

  if (seed) {
    const doctors = buildDoctors(200);
    const slots = buildSlotsForDoctors(doctors, { days: 7, doctorLimit: 200 });
    const docMap = tables.get(env.DOCTORS_TABLE || 'CareBookDoctors');
    for (const d of doctors) docMap.set(d.doctorId, d);
    const slotMap = tables.get(env.SLOTS_TABLE || 'CareBookSlots');
    for (const s of slots) slotMap.set(s.slotId, s);
  }

  function getTable(tableName) {
    if (!tables.has(tableName)) tables.set(tableName, new Map());
    return tables.get(tableName);
  }

  function makeConditionalError(name = 'ConditionalCheckFailedException') {
    const err = new Error('The conditional request failed');
    err.name = name;
    return err;
  }

  async function send(command) {
    const cmdName = command.constructor.name;
    const input = command.input || {};

    if (cmdName === 'GetCommand') {
      const pkName = getPrimaryKeyName(input.TableName, env);
      const keyVal = input.Key[pkName];
      const item = getTable(input.TableName).get(keyVal);
      return { Item: clone(item) };
    }

    if (cmdName === 'PutCommand') {
      const pkName = getPrimaryKeyName(input.TableName, env);
      const table = getTable(input.TableName);
      const keyVal = input.Item[pkName];
      const existing = table.get(keyVal);
      if (
        input.ConditionExpression &&
        !evaluateCondition(existing, input.ConditionExpression, input.ExpressionAttributeNames, input.ExpressionAttributeValues)
      ) {
        throw makeConditionalError();
      }
      table.set(keyVal, clone(input.Item));
      return {};
    }

    if (cmdName === 'UpdateCommand') {
      const pkName = getPrimaryKeyName(input.TableName, env);
      const table = getTable(input.TableName);
      const keyVal = input.Key[pkName];
      const existing = table.get(keyVal);
      if (
        input.ConditionExpression &&
        !evaluateCondition(existing, input.ConditionExpression, input.ExpressionAttributeNames, input.ExpressionAttributeValues)
      ) {
        throw makeConditionalError();
      }
      const updated = applyUpdate(
        existing || { [pkName]: keyVal },
        input.UpdateExpression,
        input.ExpressionAttributeNames,
        input.ExpressionAttributeValues
      );
      table.set(keyVal, updated);
      return { Attributes: clone(updated) };
    }

    if (cmdName === 'ScanCommand' || cmdName === 'QueryCommand') {
      const table = getTable(input.TableName);
      const pkName = getPrimaryKeyName(input.TableName, env);
      let rows = Array.from(table.values()).map(clone);

      if (cmdName === 'QueryCommand' && input.KeyConditionExpression) {
        const eq = /^([^\s]+)\s*=\s*([^\s]+)$/.exec(input.KeyConditionExpression.trim());
        if (eq) {
          const attr = resolveName(eq[1], input.ExpressionAttributeNames);
          const expected = input.ExpressionAttributeValues[eq[2]];
          rows = rows.filter((r) => r[attr] === expected);
        }
        if (input.IndexName === 'CatalogIndex' || input.IndexName === 'SpecialtyIndex') {
          rows.sort((a, b) => String(a.doctorId).localeCompare(String(b.doctorId)));
        }
        if (input.IndexName === 'PatientAppointments' || input.IndexName === 'DoctorAppointments') {
          rows.sort((a, b) =>
            input.ScanIndexForward === false
              ? String(b.createdAt).localeCompare(String(a.createdAt))
              : String(a.createdAt).localeCompare(String(b.createdAt))
          );
        }
      }

      if (input.Select === 'COUNT') {
        return { Count: rows.length, ScannedCount: rows.length };
      }

      let startIndex = 0;
      if (input.ExclusiveStartKey) {
        const cursorPk = input.ExclusiveStartKey[pkName];
        const idx = rows.findIndex((r) => r[pkName] === cursorPk);
        if (idx >= 0) startIndex = idx + 1;
      }

      const limit = input.Limit || rows.length;
      const slice = rows.slice(startIndex, startIndex + limit);
      const hasMore = startIndex + slice.length < rows.length;
      const lastItem = slice[slice.length - 1];
      let LastEvaluatedKey;
      if (hasMore && lastItem) {
        LastEvaluatedKey = { [pkName]: lastItem[pkName] };
        if (input.IndexName === 'SpecialtyIndex') LastEvaluatedKey.specialty = lastItem.specialty;
        if (input.IndexName === 'CatalogIndex') LastEvaluatedKey.catalog = lastItem.catalog;
        if (input.IndexName === 'PatientAppointments') {
          LastEvaluatedKey.patientId = lastItem.patientId;
          LastEvaluatedKey.createdAt = lastItem.createdAt;
        }
        if (input.IndexName === 'DoctorAppointments') {
          LastEvaluatedKey.doctorId = lastItem.doctorId;
          LastEvaluatedKey.createdAt = lastItem.createdAt;
        }
      }

      return { Items: slice, LastEvaluatedKey };
    }

    if (cmdName === 'TransactWriteCommand') {
      const txItems = input.TransactItems || [];
      const reasons = txItems.map(() => ({ Code: 'None' }));
      let failed = false;

      // Phase 1: Validate all conditions atomically before applying any writes.
      for (let i = 0; i < txItems.length; i += 1) {
        const entry = txItems[i];
        const op = entry.Put || entry.Update;
        const table = getTable(op.TableName);
        const pkName = getPrimaryKeyName(op.TableName, env);
        const keyVal = entry.Put ? op.Item[pkName] : op.Key[pkName];
        const existing = table.get(keyVal);

        if (
          op.ConditionExpression &&
          !evaluateCondition(existing, op.ConditionExpression, op.ExpressionAttributeNames, op.ExpressionAttributeValues)
        ) {
          reasons[i] = { Code: 'ConditionalCheckFailed' };
          failed = true;
        }
      }

      if (failed) {
        const err = new Error('Transaction cancelled, please refer cancellation reasons for specific reasons');
        err.name = 'TransactionCanceledException';
        err.CancellationReasons = reasons;
        throw err;
      }

      // Phase 2: Commit all writes.
      for (const entry of txItems) {
        if (entry.Put) {
          const table = getTable(entry.Put.TableName);
          const pkName = getPrimaryKeyName(entry.Put.TableName, env);
          table.set(entry.Put.Item[pkName], clone(entry.Put.Item));
        } else if (entry.Update) {
          const table = getTable(entry.Update.TableName);
          const pkName = getPrimaryKeyName(entry.Update.TableName, env);
          const keyVal = entry.Update.Key[pkName];
          const existing = table.get(keyVal);
          const updated = applyUpdate(
            existing || { [pkName]: keyVal },
            entry.Update.UpdateExpression,
            entry.Update.ExpressionAttributeNames,
            entry.Update.ExpressionAttributeValues
          );
          table.set(keyVal, updated);
        }
      }
      return {};
    }

    throw new Error(`Unsupported command in memoryDb: ${cmdName}`);
  }

  return { send, tables };
}

module.exports = { createMemoryDb };
