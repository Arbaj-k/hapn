import http from "node:http";

let lastMessage = null;
const server = http.createServer(async (request, response) => {
  if (request.method === "POST" && request.url === "/emails") {
    const chunks = [];
    for await (const chunk of request) chunks.push(chunk);
    try {
      lastMessage = JSON.parse(Buffer.concat(chunks).toString("utf8"));
      response.writeHead(200, { "content-type": "application/json" });
      response.end(JSON.stringify({ id: "mock-resend-message-id" }));
    } catch {
      response.writeHead(400);
      response.end("invalid JSON");
    }
    return;
  }
  if (request.method === "GET" && request.url === "/last") {
    response.writeHead(lastMessage ? 200 : 404, { "content-type": "application/json" });
    response.end(JSON.stringify(lastMessage || { error: "no email captured" }));
    return;
  }
  response.writeHead(404);
  response.end("not found");
});
server.listen(8080, "0.0.0.0");
