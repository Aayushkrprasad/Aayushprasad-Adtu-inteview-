const { DynamoDBClient } = require('@aws-sdk/client-dynamodb');
const { DynamoDBDocumentClient } = require('@aws-sdk/lib-dynamodb');
const { S3Client } = require('@aws-sdk/client-s3');

let docClient = DynamoDBDocumentClient.from(new DynamoDBClient({}), {
  marshallOptions: { removeUndefinedValues: true },
});
let s3Client = new S3Client({});

function getDb() {
  return docClient;
}

function setDb(customDb) {
  docClient = customDb;
}

function getS3() {
  return s3Client;
}

function setS3(customS3) {
  s3Client = customS3;
}

module.exports = { getDb, setDb, getS3, setS3 };
