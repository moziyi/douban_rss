import { createServer } from "node:http";
import { readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { createTimelineHandler, resolveFeedUrl } from "./core.mjs";

const HTML_PATH = resolve(dirname(fileURLToPath(import.meta.url)), "index.html");

export function createHttpServer(handler) {
  return createServer(async (req, res) => {
    try {
      const host = req.headers.host ?? "localhost";
      const url = new URL(req.url ?? "/", `http://${host}`);
      if (url.pathname === "/" || url.pathname === "/index.html") {
        res.writeHead(200, { "content-type": "text/html; charset=utf-8" });
        res.end(readFileSync(HTML_PATH));
        return;
      }
      if (url.pathname !== "/api/timeline") {
        res.writeHead(404, { "content-type": "application/json; charset=utf-8" });
        res.end(JSON.stringify({ error: "not_found" }));
        return;
      }
      const response = await handler(
        new Request(`http://${host}${url.pathname}`, { method: req.method }),
      );
      res.writeHead(response.status, Object.fromEntries(response.headers.entries()));
      res.end(Buffer.from(await response.arrayBuffer()));
    } catch {
      res.writeHead(500, { "content-type": "application/json; charset=utf-8" });
      res.end(JSON.stringify({ error: "internal_error" }));
    }
  });
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const port = Number(process.env.PORT ?? 8787);
  const bind = process.env.HOST ?? "127.0.0.1";
  let feedUrl;
  try {
    feedUrl = resolveFeedUrl(process.env.FEED_URL);
  } catch (error) {
    console.error(`Configuration error: ${error.message}. Set FEED_URL in the environment before starting.`);
    process.exit(1);
  }
  const handler = createTimelineHandler({ feedUrl });
  const server = createHttpServer(handler);
  server.listen(port, bind, () => {
    console.log(`douban-rss timeline API listening on http://${bind}:${port}/api/timeline`);
  });
}
