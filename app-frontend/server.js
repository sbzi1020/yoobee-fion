const http = require("http");
const fs = require("fs");
const os = require("os");

const page = fs.readFileSync(`${__dirname}/index.html`, "utf8");

// keeps the CPU busy so I can test autoscaling
function burn(ms) {
  const end = Date.now() + ms;
  while (Date.now() < end) Math.sqrt(Math.random());
}

http
  .createServer((req, res) => {
    if (req.url === "/health") return res.end("ok");
    if (req.url === "/load") {
      burn(50);
      return res.end("done");
    }
    res.setHeader("Content-Type", "text/html");
    res.end(page.replace("{{HOST}}", os.hostname()));
  })
  .listen(3000, () => console.log("frontend listening on 3000"));
