const { DynamoDBClient } = require('@aws-sdk/client-dynamodb');
const { DynamoDBDocumentClient, BatchWriteCommand } = require('@aws-sdk/lib-dynamodb');
const { buildDoctors, buildSlotsForDoctors } = require('../src/seedData');

const DOCTORS_TABLE = process.env.DOCTORS_TABLE || 'CareBookDoctors';
const SLOTS_TABLE = process.env.SLOTS_TABLE || 'CareBookSlots';

async function batchWriteAll(db, tableName, items) {
  const chunkSize = 25;
  for (let i = 0; i < items.length; i += chunkSize) {
    const chunk = items.slice(i, i + chunkSize);
    let requestItems = {
      [tableName]: chunk.map((Item) => ({ PutRequest: { Item } })),
    };

    let attempt = 0;
    while (requestItems[tableName] && requestItems[tableName].length > 0 && attempt < 5) {
      const resp = await db.send(new BatchWriteCommand({ RequestItems: requestItems }));
      const unprocessed = resp.UnprocessedItems?.[tableName] || [];
      if (unprocessed.length === 0) break;
      requestItems = { [tableName]: unprocessed };
      attempt += 1;
      await new Promise((r) => setTimeout(r, 100 * attempt));
    }
  }
}

async function main() {
  const db = DynamoDBDocumentClient.from(new DynamoDBClient({}), {
    marshallOptions: { removeUndefinedValues: true },
  });

  const doctors = buildDoctors(200);
  const slots = buildSlotsForDoctors(doctors, { days: 5, doctorLimit: 200 });

  console.log(`Seeding ${doctors.length} doctors into ${DOCTORS_TABLE}...`);
  await batchWriteAll(db, DOCTORS_TABLE, doctors);

  console.log(`Seeding ${slots.length} future slots into ${SLOTS_TABLE}...`);
  await batchWriteAll(db, SLOTS_TABLE, slots);

  console.log('Seed completed successfully.');
}

main().catch((err) => {
  console.error('Seed failed:', err);
  process.exit(1);
});
