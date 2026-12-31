import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

import { createTimelineHandler } from "./core.mjs";

const rootDir = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const TEST_FEED = "https://feed.example.test/interests";
const sampleXml =
  "<rss><channel><title>Sample</title><item><title>看过示例</title></item></channel></rss>";

function collectTextFiles(dir, out = []) {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.name === "_build" || entry.name === ".git" || entry.name === ".mooncakes") {
      continue;
    }
    const path = resolve(dir, entry.name);
    if (entry.isDirectory()) {
      collectTextFiles(path, out);
    } else if (/\.(md|mbt|mjs|mbti|xml|json|html|mod|pkg|example)$/.test(entry.name)) {
      out.push(path);
    }
  }
  return out;
}

test("feed URL is required from options or FEED_URL, with no hardcoded default", () => {
  const original = process.env.FEED_URL;
  delete process.env.FEED_URL;
  try {
    assert.throws(
      () => createTimelineHandler(),
      /FEED_URL is not configured/,
    );
  } finally {
    if (original === undefined) {
      delete process.env.FEED_URL;
    } else {
      process.env.FEED_URL = original;
    }
  }
});

test("FEED_URL environment variable configures the upstream feed", async () => {
  const original = process.env.FEED_URL;
  let requested = null;
  process.env.FEED_URL = TEST_FEED;
  try {
    const handler = createTimelineHandler({
      fetchImpl: async (url) => {
        requested = url;
        return new Response(sampleXml, { status: 200 });
      },
    });
    const response = await handler(new Request("http://localhost/api/timeline"));
    assert.equal(response.status, 200);
    assert.equal(requested, TEST_FEED);
    assert.equal((await response.json()).source_url, TEST_FEED);
  } finally {
    if (original === undefined) {
      delete process.env.FEED_URL;
    } else {
      process.env.FEED_URL = original;
    }
  }
});

test("non-HTTPS feed URL is rejected at configuration time", () => {
  assert.throws(
    () => createTimelineHandler({ feedUrl: "http://127.0.0.1:9999/internal" }),
    /must be an https URL/,
  );
});

test("real personal feed address does not appear in docs, code or fixtures", () => {
  for (const path of collectTextFiles(rootDir)) {
    const content = readFileSync(path, "utf8");
    assert.doesNotMatch(
      content,
      /douban\.com\/feed\/people|douban\.com\/people\/[a-z0-9_-]+/i,
      `personal feed identifier leaked in ${path}`,
    );
  }
});
