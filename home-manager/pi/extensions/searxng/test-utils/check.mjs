#!/usr/bin/env node
// Dev-only check for the searxng extension: the request it makes, the errors it maps, the page it formats and both
// renderers, all offline. `--live` adds one real search against SEARXNG_URL.
//   node test-utils/check.mjs [--live]
import { execSync } from "node:child_process";
import { copyFileSync, existsSync, mkdtempSync, realpathSync, rmSync, symlinkSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { pathToFileURL } from "node:url";

const SRC = new URL("../index.ts", import.meta.url);
let failed = 0;
const ok = (label, cond) => {
  if (!cond) failed += 1;
  console.log(`${cond ? "PASS" : "FAIL"}  ${label}`);
};

/** Where `typebox` and `pi-tui` live: pi's own node_modules, found through the pi on PATH. */
function findNodeModules() {
  if (process.env.PI_NODE_MODULES) return process.env.PI_NODE_MODULES;
  let dir;
  try {
    dir = dirname(realpathSync(execSync("command -v pi", { encoding: "utf8" }).trim()));
  } catch {
    return null;
  }
  for (; dir !== "/"; dir = dirname(dir)) {
    for (const cand of [join(dir, "node_modules"), join(dir, "lib", "pi", "node_modules")]) {
      if (existsSync(join(cand, "typebox")) && existsSync(join(cand, "@earendil-works", "pi-tui"))) return cand;
    }
  }
  return null;
}

const nodeModules = findNodeModules();
if (!nodeModules) {
  console.error("cannot run: pi's node_modules not found (set PI_NODE_MODULES)");
  process.exit(1);
}
const scratch = mkdtempSync(join(tmpdir(), "searxng-check-"));
symlinkSync(nodeModules, join(scratch, "node_modules"));
copyFileSync(SRC, join(scratch, "index.ts"));
const { default: searxng } = await import(pathToFileURL(join(scratch, "index.ts")).href);
rmSync(scratch, { recursive: true, force: true });

const realFetch = globalThis.fetch;
const tools = new Map();
searxng({ registerTool: (def) => tools.set(def.name, def) });
const tool = tools.get("web_search");
const theme = { fg: (_token, text) => text, bold: (text) => text };
const call = (params, signal, onUpdate) => tool.execute("check", params, signal, onUpdate, {});
const render = (component) => component.render(200).join("\n");

async function using(stub, fn) {
  globalThis.fetch = stub;
  try {
    return await fn();
  } finally {
    globalThis.fetch = realFetch;
  }
}

const callWith = (stub, params, signal, onUpdate) => using(stub, () => call(params, signal, onUpdate));

function okBody(payload, seen = {}) {
  return async (url, init) => {
    seen.url = String(url);
    seen.init = init;
    return { ok: true, status: 200, statusText: "OK", text: async () => JSON.stringify(payload) };
  };
}

function reply(status, statusText, body) {
  return async () => ({ ok: status >= 200 && status < 300, status, statusText, text: async () => body });
}

async function rejected(promise) {
  try {
    await promise;
    return null;
  } catch (err) {
    return err instanceof Error ? err.message : String(err);
  }
}

const pageOf = (count) => ({
  results: Array.from({ length: count }, (_, i) => ({ url: `https://r.test/${i}`, title: `R${i}`, content: `snippet ${i}` })),
});

const originalBase = process.env.SEARXNG_URL;
process.env.SEARXNG_URL = "http://searx.test:7777/";

console.log("\nrequest");
{
  const seen = {};
  const result = await callWith(okBody({ results: [{ url: "https://a.test/x", title: "A" }] }, seen), {
    query: "  nix flake  ", page: 2, categories: " news ", language: " pl ", time_range: "week",
  });
  const url = new URL(seen.url);
  ok("the request goes to /search on the configured base", url.origin === "http://searx.test:7777" && url.pathname === "/search");
  ok("the query is trimmed", url.searchParams.get("q") === "nix flake");
  ok("the page, format and categories are sent", url.searchParams.get("pageno") === "2" && url.searchParams.get("format") === "json" && url.searchParams.get("categories") === "news");
  ok("language and time_range are sent when given", url.searchParams.get("language") === "pl" && url.searchParams.get("time_range") === "week");
  ok("the call asks for JSON", seen.init.headers.Accept === "application/json");
  ok("the result is numbered", result.content[0].text.startsWith("1. "));
}
{
  const seen = {};
  await callWith(okBody({ results: [{ url: "https://a.test/x", title: "A" }] }, seen), { query: "x" });
  const url = new URL(seen.url);
  ok("page 1 and general are the defaults", url.searchParams.get("pageno") === "1" && url.searchParams.get("categories") === "general");
  ok("language and time_range stay out when not given", !url.searchParams.has("language") && !url.searchParams.has("time_range"));
}
{
  const seen = {};
  await callWith(okBody({ results: [{ url: "https://a.test/x", title: "A" }] }, seen), { query: "x", page: 99 });
  const high = new URL(seen.url).searchParams.get("pageno");
  await callWith(okBody({ results: [{ url: "https://a.test/x", title: "A" }] }, seen), { query: "x", page: 0 });
  const low = new URL(seen.url).searchParams.get("pageno");
  ok("the page is clamped to 1..10", high === "10" && low === "1");
}
{
  let called = false;
  const message = await rejected(callWith(async () => { called = true; return reply(200, "OK", "{}")(); }, { query: "   " }));
  ok("an empty query is rejected before the request", called === false && message === "Query cannot be empty");
}
{
  process.env.SEARXNG_URL = "ftp://x";
  let called = false;
  const message = await rejected(callWith(async () => { called = true; return reply(200, "OK", "{}")(); }, { query: "x" }));
  ok("a base without http(s) is rejected before the request", called === false && message?.includes("Invalid SEARXNG_URL"));
  process.env.SEARXNG_URL = "http://searx.test:7777/";
}

console.log("\ndedup and formatting");
{
  const payload = { results: [
    { url: "https://a.test/p?utm=1", title: "A" },
    { url: "https://a.test/p/?utm=1", title: "A again" },
    { title: "C title" },
    { url: "not a url", title: "D" },
    { content: "orphan" },
  ] };
  const result = await callWith(okBody(payload), { query: "x" });
  const text = result.content[0].text;
  ok("duplicate pages are dropped, title-keyed results kept", result.details.returned === 3);
  ok("the duplicate's title never appears", !text.includes("A again"));
  ok("a result with no URL and a title is kept", text.includes("2. C title"));
  ok("a malformed URL is keyed by title", text.includes("3. D") && text.includes("   not a url"));
  ok("a result with neither URL nor title is dropped", !text.includes("orphan"));
}
{
  const payload = { results: [
    { url: "https://a.test/page", title: "A title", content: "snippet text", engines: ["bing"], publishedDate: "2026-01-02T10:00:00" },
    { url: "https://b.test/no-title", content: "B snippet" },
    { url: "   ", title: "   " },
  ] };
  const text = (await callWith(okBody(payload), { query: "x" })).content[0].text;
  ok("a result prints its title, URL, snippet and meta", text.includes("1. A title") && text.includes("   https://a.test/page") && text.includes("   snippet text") && text.includes("   (via bing | published 2026-01-02)"));
  ok("a result without a title falls back to its URL", text.includes("2. https://b.test/no-title"));
  ok("a result with neither a usable title nor URL says so", text.includes("3. Untitled result"));
}
{
  const payload = { results: [{ url: "https://s.test/x", title: "S", content: "x".repeat(500) }] };
  const text = (await callWith(okBody(payload), { query: "x" })).content[0].text;
  const snippet = text.split("\n").find((line) => line.startsWith("   x"));
  ok("the snippet is cut to 400 chars with an ellipsis", snippet.length === 403 && snippet.endsWith("…"));
}
{
  const eleven = await callWith(okBody(pageOf(11)), { query: "x" });
  ok("only the first 10 results are returned", eleven.details.returned === 10 && eleven.details.possiblyMore === true);
  ok("a full page names the next one", eleven.content[0].text.includes("Page 1 is full (10 shown). Call web_search again with page=2"));
  const nine = await callWith(okBody(pageOf(9)), { query: "x" });
  ok("a short page does not claim another", nine.details.possiblyMore === false && !nine.content[0].text.includes("Page 1 is full"));
}
{
  const lastPage = await callWith(okBody(pageOf(10)), { query: "x", page: 10 });
  ok("the last page claims no next one", lastPage.details.possiblyMore === false && !lastPage.content[0].text.includes("Page 10 is full") && !lastPage.content[0].text.includes("page=11"));
  const nextToLast = await callWith(okBody(pageOf(10)), { query: "x", page: 9 });
  ok("a full page before the last still names the next one", nextToLast.details.possiblyMore === true && nextToLast.content[0].text.includes("Call web_search again with page=10"));
}
{
  const result = await callWith(okBody({ results: [] }), { query: "x" });
  ok("an empty answer says so", result.content[0].text === 'No results for "x" on page 1.');
}
{
  const payload = { results: [{ url: "https://a.test", title: "A" }], unresponsive_engines: [["google", "timeout"]] };
  const text = (await callWith(okBody(payload), { query: "x" })).content[0].text;
  ok("unresponsive engines are listed", text.includes("Unresponsive engines: google (timeout)"));
}

console.log("\nerrors");
{
  const message = await rejected(callWith(reply(403, "Forbidden", ""), { query: "x" }));
  ok("403 names search.formats and the base", message?.includes("403") && message.includes('add "json" to search.formats') && message.includes("http://searx.test:7777"));
}
{
  const message = await rejected(callWith(reply(200, "OK", "<html>"), { query: "x" }));
  ok("a non-JSON body is reported as such", message?.includes("non-JSON response") && message.includes("http://searx.test:7777"));
}
{
  const message = await rejected(callWith(reply(500, "Internal Server Error", "boom"), { query: "x" }));
  ok("an HTTP error keeps the status and body", message?.includes("SearXNG HTTP 500") && message.includes("boom"));
}
{
  const message = await rejected(callWith(async () => { throw new TypeError("fetch failed"); }, { query: "x" }));
  ok("a failed connection names the host and the variable", message?.includes("Could not reach SearXNG at http://searx.test:7777") && message.includes("fetch failed") && message.includes("SEARXNG_URL"));
}
{
  const timeout = new Error("timed out");
  timeout.name = "TimeoutError";
  const message = await rejected(callWith(async () => { throw timeout; }, { query: "x" }));
  ok("a timeout reports the 20s budget", message?.includes("timed out after 20s") && message.includes("http://searx.test:7777"));
}
{
  const stub = (_url, init) => new Promise((_resolve, reject) => {
    init.signal.addEventListener("abort", () => reject(Object.assign(new Error("aborted"), { name: "AbortError" })), { once: true });
  });
  const controller = new AbortController();
  const result = await using(stub, () => {
    const pending = call({ query: "x" }, controller.signal);
    setTimeout(() => controller.abort(), 10);
    return pending;
  });
  ok("an aborted call is a cancellation, not an error", result.details.cancelled === true && result.content[0].text === "Search cancelled.");
}
{
  const controller = new AbortController();
  controller.abort();
  let sawAborted = false;
  const stub = (_url, init) => {
    sawAborted = init.signal.aborted;
    return Promise.reject(Object.assign(new Error("aborted"), { name: "AbortError" }));
  };
  const result = await callWith(stub, { query: "x" }, controller.signal);
  ok("a signal aborted before the call cancels without a request", sawAborted === true && result.details.cancelled === true && result.content[0].text === "Search cancelled.");
}

console.log("\nprogress and renderers");
{
  const updates = [];
  await callWith(okBody({ results: [{ url: "https://a.test", title: "A" }] }), { query: "x" }, undefined, (update) => updates.push(update));
  ok("the call reports what it is searching", updates[0]?.content[0].text === 'Searching SearXNG for "x" (page 1)...');
}
{
  const text = render(tool.renderCall({ query: "hello world", page: 2 }, theme, {}));
  ok("the call shows the tool, the query and the page", text.includes("web_search") && text.includes('"hello world"') && text.includes("p2"));
}
{
  const details = { query: "x", page: 1, returned: 3, possiblyMore: true };
  const content = [{ type: "text", text: "1. A\n   https://a.test" }];
  const collapsed = render(tool.renderResult({ content, details }, { expanded: false, isPartial: false }, theme, { isError: false }));
  ok("a finished search shows how many results and the page", collapsed.includes("3 results (page 1+)"));
  const singular = render(tool.renderResult({ content, details: { ...details, returned: 1, possiblyMore: false, page: 2 } }, { expanded: false, isPartial: false }, theme, { isError: false }));
  ok("one result is singular", singular.includes("1 result (page 2)"));
  const partial = render(tool.renderResult({ content, details }, { expanded: false, isPartial: true }, theme, { isError: false }));
  ok("a partial result says it is searching", partial.includes("Searching..."));
  const cancelled = render(tool.renderResult({ content, details: { ...details, cancelled: true } }, { expanded: false, isPartial: false }, theme, { isError: false }));
  ok("a cancelled search says so", cancelled.includes("Cancelled"));
  const error = render(tool.renderResult({ content: [{ type: "text", text: "boom" }], details: undefined }, { expanded: false, isPartial: false }, theme, { isError: true }));
  ok("an error is shown as an error", error.startsWith("Error:") && error.includes("boom"));
  const expanded = render(tool.renderResult({ content: [{ type: "text", text: "the body" }], details }, { expanded: true, isPartial: false }, theme, { isError: false }));
  ok("the expanded view includes the result text", expanded.includes("the body"));
}

if (originalBase === undefined) delete process.env.SEARXNG_URL;
else process.env.SEARXNG_URL = originalBase;

if (process.argv.includes("--live")) {
  console.log("\nlive");
  const base = (process.env.SEARXNG_URL?.trim() || "http://127.0.0.1:7777").replace(/\/+$/, "");
  try {
    const result = await call({ query: "nixos" });
    const text = result.content[0].text;
    const numbered = text.split("\n").filter((line) => /^\d+\. /.test(line)).length;
    ok("the instance answers with results", result.details.returned >= 1 && result.details.returned <= 10);
    ok("every returned result is printed", numbered === result.details.returned);
    ok("the printed results carry URLs", /^   https?:\/\//m.test(text));
    ok("the page is the first one", result.details.page === 1);
    console.log(`LIVE  ${result.details.returned} results from ${base}`);
    console.log(`LIVE  ${text.split("\n")[0]}`);
  } catch (err) {
    ok(`the instance answers (${err instanceof Error ? err.message : String(err)})`, false);
  }
}

console.log(failed === 0 ? "\nall good" : `\n${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
