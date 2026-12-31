import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, resolve } from "node:path";

import {
  createTimelineHandler,
  loadTimelineConverter,
} from "./core.mjs";
import { createHttpServer } from "./server.mjs";

const rootDir = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const fixtureXml = readFileSync(resolve(rootDir, "fixtures/interests.xml"), "utf8");
const FEED_URL = "https://feed.example.test/interests";

test("wasm export converts the raw fixture into timeline JSON", async () => {
  const wasmPath = resolve(
    rootDir,
    "_build/wasm-gc/release/build/cmd/wasm/wasm.wasm",
  );
  const convert = await loadTimelineConverter(wasmPath);
  const json = JSON.parse(convert(fixtureXml, FEED_URL));
  assert.equal(json.title, "示例用户 的收藏");
  assert.equal(json.source_url, FEED_URL);
  assert.equal(json.items.length, 10);
  assert.deepEqual(
    json.items.map((item) => item.id),
    [
      "5027396685",
      "5027396524",
      "5027396398",
      "4988313182",
      "4951491351",
      "4951491188",
      "4951491124",
      "4951490961",
      "4951490879",
      "4951490794",
    ],
  );
  assert.equal(json.items[0].title, "Insufficient Postage");
  assert.equal(json.items[0].action, "听过");
  assert.equal(json.items[0].category, "music");
  assert.equal(json.items[0].rating, "推荐");
  assert.equal(json.items[0].published_at, "2026-12-31T02:10:04Z");
});

test("handler serves timeline JSON with fetched_at, CORS and cache headers", async () => {
  const handler = createTimelineHandler({
    feedUrl: FEED_URL,
    fetchImpl: async (url) => {
      assert.equal(url, FEED_URL);
      return new Response(fixtureXml, { status: 200 });
    },
    now: () => new Date("2026-12-31T02:30:00.000Z"),
  });

  const response = await handler(new Request("http://localhost/api/timeline"));
  assert.equal(response.status, 200);
  assert.match(response.headers.get("content-type"), /application\/json/);
  assert.equal(response.headers.get("access-control-allow-origin"), "*");
  assert.equal(response.headers.get("cache-control"), "public, max-age=300");
  assert.equal(response.headers.get("x-fetched-at"), "2026-12-31T02:30:00.000Z");

  const body = await response.json();
  assert.equal(body.source_url, FEED_URL);
  assert.equal(body.source.fetched_at, "2026-12-31T02:30:00.000Z");
  assert.equal(body.items.length, 10);
});

test("handler returns 502 when upstream fetch fails", async () => {
  const handler = createTimelineHandler({
    feedUrl: FEED_URL,
    fetchImpl: async () => {
      throw new Error("network down: secret internal detail");
    },
  });
  const response = await handler(new Request("http://localhost/api/timeline"));
  assert.equal(response.status, 502);
  assert.equal(response.headers.get("access-control-allow-origin"), "*");
  const body = await response.json();
  assert.equal(body.error, "upstream_feed_unavailable");
  assert.doesNotMatch(JSON.stringify(body), /secret internal detail/);
});

test("handler returns 502 when upstream returns non-2xx", async () => {
  const handler = createTimelineHandler({
    feedUrl: FEED_URL,
    fetchImpl: async () => new Response("forbidden", { status: 403 }),
  });
  const response = await handler(new Request("http://localhost/api/timeline"));
  assert.equal(response.status, 502);
  assert.equal((await response.json()).error, "upstream_feed_unavailable");
});

test("handler returns 502 when upstream is not an RSS feed", async () => {
  const handler = createTimelineHandler({
    feedUrl: FEED_URL,
    fetchImpl: async () => new Response("<html>login</html>", { status: 200 }),
  });
  const response = await handler(new Request("http://localhost/api/timeline"));
  assert.equal(response.status, 502);
  assert.equal((await response.json()).error, "invalid_feed");
});

test("http server exposes /api/timeline and index page", async () => {
  const handler = createTimelineHandler({
    feedUrl: FEED_URL,
    fetchImpl: async () => new Response(fixtureXml, { status: 200 }),
  });
  const server = createHttpServer(handler);
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  try {
    const { port } = server.address();
    const base = `http://127.0.0.1:${port}`;
    const api = await fetch(`${base}/api/timeline`);
    assert.equal(api.status, 200);
    assert.equal((await api.json()).items.length, 10);
    const page = await fetch(`${base}/`);
    assert.equal(page.status, 200);
    assert.match(await page.text(), /\/api\/timeline/);
    const missing = await fetch(`${base}/nope`);
    assert.equal(missing.status, 404);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test("handler answers CORS preflight", async () => {
  const handler = createTimelineHandler({
    feedUrl: FEED_URL,
    fetchImpl: async () => new Response(fixtureXml),
  });
  const response = await handler(
    new Request("http://localhost/api/timeline", { method: "OPTIONS" }),
  );
  assert.equal(response.status, 204);
  assert.equal(response.headers.get("access-control-allow-origin"), "*");
  assert.equal(response.headers.get("access-control-allow-methods"), "GET, OPTIONS");
});
