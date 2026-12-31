import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

import { createTimelineHandler } from "./core.mjs";

const rootDir = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const FEED_URL = "https://feed.example.test/interests";

test("caller cannot redirect the upstream feed URL (SSRF)", async () => {
  let requested = null;
  const handler = createTimelineHandler({
    feedUrl: FEED_URL,
    fetchImpl: async (url) => {
      requested = url;
      return new Response(
        "<rss><channel><title>T</title><item><title>看过X</title></item></channel></rss>",
        { status: 200 },
      );
    },
  });
  const target = "http://127.0.0.1:9999/internal?secret=1";
  const response = await handler(
    new Request(`http://localhost/api/timeline?feedUrl=${encodeURIComponent(target)}`),
  );
  assert.equal(response.status, 200);
  assert.equal(requested, FEED_URL);
});

test("hostile RSS content is preserved as plain JSON data with nosniff", async () => {
  const hostile =
    "<rss><channel><title>Bad &lt;script&gt;</title><item><title>看过&lt;img src=x onerror=alert(1)&gt;</title>" +
    "<link>https://movie.douban.com/subject/1/</link></item></channel></rss>";
  const handler = createTimelineHandler({
    feedUrl: FEED_URL,
    fetchImpl: async () => new Response(hostile, { status: 200 }),
  });
  const response = await handler(new Request("http://localhost/api/timeline"));
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("x-content-type-options"), "nosniff");
  const body = await response.json();
  assert.equal(body.title, "Bad <script>");
  assert.equal(body.items[0].title, "<img src=x onerror=alert(1)>");
});

test("demo page builds DOM nodes without innerHTML or eval", () => {
  const html = readFileSync(resolve(rootDir, "host/index.html"), "utf8");
  assert.doesNotMatch(html, /innerHTML|outerHTML|document\.write|\beval\s*\(/);
  assert.match(html, /textContent/);
});
