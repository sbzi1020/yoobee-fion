const http = require("http");
const os = require("os");
const { randomUUID } = require("crypto");
const { DynamoDBClient, PutItemCommand, ScanCommand } = require("@aws-sdk/client-dynamodb");
const { S3Client, GetObjectCommand } = require("@aws-sdk/client-s3");

const { TABLE_NAME, ASSETS_BUCKET } = process.env;
const db = new DynamoDBClient({});
const s3 = new S3Client({});

function burn(ms) {
  const end = Date.now() + ms;
  while (Date.now() < end) Math.sqrt(Math.random());
}

function send(res, status, body) {
  res.writeHead(status, { "Content-Type": "application/json" });
  res.end(JSON.stringify(body));
}

async function handle(req, res) {
  const url = new URL(req.url, "http://localhost");

  if (url.pathname === "/health") return send(res, 200, { status: "ok" });

  if (url.pathname === "/load") {
    burn(50);
    return send(res, 200, { done: true });
  }

  if (url.pathname === "/transactions" && req.method === "POST") {
    const amount = Number(url.searchParams.get("amount") || 1);
    if (!Number.isFinite(amount)) return send(res, 400, { error: "amount must be a number" });
    const item = { id: randomUUID(), amount, createdAt: new Date().toISOString() };
    await db.send(
      new PutItemCommand({
        TableName: TABLE_NAME,
        Item: { id: { S: item.id }, amount: { N: String(item.amount) }, createdAt: { S: item.createdAt } },
      })
    );
    return send(res, 201, item);
  }

  if (url.pathname === "/transactions") {
    const out = await db.send(new ScanCommand({ TableName: TABLE_NAME, Limit: 20 }));
    const items = out.Items.map((i) => ({ id: i.id.S, amount: Number(i.amount.N), createdAt: i.createdAt.S }));
    return send(res, 200, items);
  }

  if (url.pathname === "/asset") {
    const out = await s3.send(new GetObjectCommand({ Bucket: ASSETS_BUCKET, Key: "welcome.txt" }));
    return send(res, 200, { content: await out.Body.transformToString() });
  }

  if (url.pathname === "/") return send(res, 200, { service: "backend", release: "version 1", task: os.hostname() });

  return send(res, 404, { error: "not found" });
}

http
  .createServer((req, res) => {
    handle(req, res).catch((err) => {
      console.error(err);
      send(res, 500, { error: "internal error" });
    });
  })
  .listen(3000, () => console.log("backend listening on 3000"));
