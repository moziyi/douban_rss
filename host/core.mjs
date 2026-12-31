import { readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const DEFAULT_WASM_PATH = resolve(
  dirname(fileURLToPath(import.meta.url)),
  "../_build/wasm-gc/release/build/cmd/wasm/wasm.wasm",
);

const CORS_HEADERS = {
  "access-control-allow-origin": "*",
  "access-control-allow-methods": "GET, OPTIONS",
  "access-control-allow-headers": "Content-Type",
  "x-content-type-options": "nosniff",
};

/**
 * Instantiate the MoonBit wasm-gc module once. The host owns all I/O;
 * the wasm export only converts an XML string to a JSON string.
 */
export async function loadTimelineConverter(wasmPath = DEFAULT_WASM_PATH) {
  const bytes = readFileSync(wasmPath);
  const { instance } = await WebAssembly.instantiate(
    bytes,
    {},
    {
      builtins: ["js-string"],
      importedStringConstants: "_",
    },
  );
  const convert = instance.exports.rss_to_timeline;
  if (typeof convert !== "function") {
    throw new Error("wasm export rss_to_timeline is missing");
  }
  return (xml, sourceUrl) => convert(xml, sourceUrl);
}

/**
 * Resolve the configured upstream feed URL. No personal feed URL is embedded
 * in source; it must come from the caller or the FEED_URL environment variable.
 */
export function resolveFeedUrl(provided) {
  const feedUrl = provided ?? process.env.FEED_URL;
  if (!feedUrl) {
    throw new Error("FEED_URL is not configured");
  }
  try {
    const parsed = new URL(feedUrl);
    if (parsed.protocol !== "https:") {
      throw new Error("must be an https URL");
    }
  } catch (error) {
    if (error instanceof Error && error.message === "must be an https URL") {
      throw error;
    }
    throw new Error("FEED_URL must be an https URL");
  }
  return feedUrl;
}

function jsonResponse(payload, status, extraHeaders = {}) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      ...CORS_HEADERS,
      "content-type": "application/json; charset=utf-8",
      ...extraHeaders,
    },
  });
}

/**
 * Create a Fetch-style handler suitable for Node HTTP or a Workers runtime.
 * The upstream URL is fixed so callers cannot trigger SSRF.
 */
export function createTimelineHandler(options = {}) {
  const feedUrl = resolveFeedUrl(options.feedUrl);
  const fetchImpl = options.fetchImpl ?? globalThis.fetch;
  const now = options.now ?? (() => new Date());
  const cacheTtlSeconds = options.cacheTtlSeconds ?? 300;
  const convertPromise = options.convert ?? loadTimelineConverter(options.wasmPath);
  let cached = null;

  return async function handleRequest(request) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }
    if (request.method !== "GET") {
      return jsonResponse({ error: "method_not_allowed" }, 405);
    }

    try {
      const currentMs = now().getTime();
      if (cached && cached.feedUrl === feedUrl && currentMs < cached.expiresAt) {
        return new Response(cached.body, {
          status: 200,
          headers: {
            ...CORS_HEADERS,
            "content-type": "application/json; charset=utf-8",
            "cache-control": `public, max-age=${cacheTtlSeconds}`,
            "x-fetched-at": cached.fetchedAt,
            "x-cache": "HIT",
          },
        });
      }

      const upstream = await fetchImpl(feedUrl, {
        headers: {
          accept: "application/rss+xml, application/xml;q=0.9, */*;q=0.8",
          "user-agent": "douban-rss-timeline/0.1",
        },
      });
      if (!upstream.ok) {
        return jsonResponse({ error: "upstream_feed_unavailable" }, 502);
      }
      const xml = await upstream.text();
      if (!/<rss[\s>]/i.test(xml)) {
        return jsonResponse({ error: "invalid_feed" }, 502);
      }

      const convert = await convertPromise;
      const timeline = JSON.parse(convert(xml, feedUrl));
      if (!Array.isArray(timeline.items) || timeline.items.length === 0) {
        return jsonResponse({ error: "invalid_feed" }, 502);
      }

      const fetchedAt = now().toISOString();
      timeline.source = {
        title: timeline.title,
        url: feedUrl,
        fetched_at: fetchedAt,
      };
      const body = JSON.stringify(timeline);
      cached = {
        feedUrl,
        body,
        fetchedAt,
        expiresAt: currentMs + cacheTtlSeconds * 1000,
      };
      return new Response(body, {
        status: 200,
        headers: {
          ...CORS_HEADERS,
          "content-type": "application/json; charset=utf-8",
          "cache-control": `public, max-age=${cacheTtlSeconds}`,
          "x-fetched-at": fetchedAt,
          "x-cache": "MISS",
        },
      });
    } catch {
      return jsonResponse({ error: "upstream_feed_unavailable" }, 502);
    }
  };
}
