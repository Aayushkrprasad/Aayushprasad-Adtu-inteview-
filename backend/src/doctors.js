const { DynamoDBClient } = require('@aws-sdk/client-dynamodb');
const { DynamoDBDocumentClient, ScanCommand } = require('@aws-sdk/lib-dynamodb');
const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));
exports.list = async (event) => {
  const q = (event.queryStringParameters?.q || '').toLowerCase();
  const result = await db.send(new ScanCommand({ TableName: process.env.DOCTORS_TABLE, Limit: 50 }));
  const doctors = (result.Items || []).filter(d => !q || `${d.name} ${d.specialty}`.toLowerCase().includes(q));
  return { statusCode: 200, headers: { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*' }, body: JSON.stringify({ items: doctors, lastKey: result.LastEvaluatedKey || null }) };
};
