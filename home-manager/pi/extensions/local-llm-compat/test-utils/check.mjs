#!/usr/bin/env node
// Dev-only check: runs the extension against a fake llama.cpp router, gufo and crucible, and with --live against
// the real crucible on 51536. `node test-utils/check.mjs [--port 39461] [--node-modules DIR] [--live URL]
// [--live-request]`. The plain run talks only to 127.0.0.1; --live-request sends three tiny requests.
import { execSync } from "node:child_process";
import { existsSync } from "node:fs";
import { mkdir, mkdtemp, readFile, rm, symlink, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const argv = process.argv.slice(2);
const arg = (name, fallback) => (argv.includes(`--${name}`) ? argv[argv.indexOf(`--${name}`) + 1] : fallback);
const port = Number(arg("port", "39461"));
const live = arg("live")?.replace(/\/+$/, "");
const liveRequest = argv.includes("--live-request");

let failed = 0;
const ok = (label, condition) => {
  console.log(`${condition ? "ok  " : "FAIL"} ${label}`);
  if (!condition) failed += 1;
};

// pi's package tree; Node's ESM resolver ignores NODE_PATH, so the extension is copied next to a node_modules link.
const piBin = execSync('readlink -f "$(command -v pi)"', { encoding: "utf8", shell: "/bin/sh" }).trim();
const nodeModules = arg("node-modules") ?? join(dirname(dirname(piBin)), "lib/pi/node_modules");
if (!existsSync(join(nodeModules, "@earendil-works", "pi-coding-agent"))) {
  console.error(`no pi package under ${nodeModules}; pass --node-modules DIR`);
  process.exit(2);
}

const repoModels = JSON.parse(await readFile(fileURLToPath(new URL("../../../models.json", import.meta.url)), "utf8"));
const framework = repoModels.providers.framework;
const base = (name) => `http://127.0.0.1:${port}/${name}/v1`;

// Fake engines. /crucible is unused under --live, which points that provider at the real endpoint instead.
const send = (res, body, status = 200) => (res.writeHead(status, { "content-type": "application/json" }), res.end(JSON.stringify(body)));
const server = createServer((req, res) => {
  const url = req.url ?? "";
  if (url.startsWith("/llama/v1/models"))
    return send(res, { object: "list", data: [{ id: "qwen", object: "model", owned_by: "llama-server" }] });
  if (url.startsWith("/llama/props")) {
    if (url.includes("model=qwen"))
      return send(res, {
        chat_template: "{%- if enable_thinking %}x{%- endif %}",
        chat_template_caps: {},
        default_generation_settings: { n_ctx: 131072 },
        total_slots: 2,
        modalities: { vision: false },
      });
    return send(res, { role: "router", models_autoload: true, chat_template_caps: {} });
  }
  if (url.startsWith("/llama/models"))
    return send(res, {
      object: "list",
      data: [
        {
          id: "qwen",
          aliases: ["qwen-alias"],
          status: { value: "loaded", args: ["--kv-unified", "-np", "2", "-c", "131072"] },
          meta: { n_ctx: 131072 },
          architecture: { input_modalities: ["text"] },
        },
      ],
    });
  if (url.startsWith("/gufo/v1/models"))
    return send(res, {
      object: "list",
      data: [
        {
          id: "Qwen 3.8 Flash Next",
          object: "model",
          owned_by: "gufo",
          context_length: 262144,
          architecture: { input_modalities: ["text", "image"] },
        },
      ],
    });
  if (url.startsWith("/gufo/props"))
    return send(res, { error: { message: "'model' query parameter is required", code: "missing_model" } }, 400);
  if (url.startsWith("/crucible/v1/models"))
    return send(res, {
      object: "list",
      crucible_version: "0.40.0",
      data: [{ id: "Qwen 3.8 Flash Next", object: "model", owned_by: "crucible" }],
    });
  if (url.startsWith("/crucible/health")) return send(res, { status: "ok", sessions: 2, context: 262144 });
  res.writeHead(404);
  res.end("{}");
});
await new Promise((resolve) => server.listen(port, "127.0.0.1", resolve));

// The fixture agent dir: three local providers, one that is none of the engines, and the framework model verbatim
// so the crucible assertions read the same declaration pi uses.
const work = await mkdtemp(join(tmpdir(), "local-llm-compat-"));
const agent = join(work, "agent");
await mkdir(agent, { recursive: true });
await mkdir(join(work, "ext"), { recursive: true });
await symlink(nodeModules, join(work, "node_modules"), "dir");
await writeFile(
  join(agent, "models.json"),
  JSON.stringify({
    providers: {
      llama: { baseUrl: base("llama"), api: "openai-completions", models: [] },
      gufo: { baseUrl: base("gufo"), api: "openai-completions", apiKey: "k", models: framework.models },
      crucible: {
        baseUrl: live ?? base("crucible"),
        api: "openai-completions",
        apiKey: live ? framework.apiKey : "k",
        models: framework.models,
      },
      nope: { baseUrl: base("nope"), api: "openai-completions", models: [{ id: "nope-model" }] },
    },
  }),
);
const source = await readFile(fileURLToPath(new URL("../index.ts", import.meta.url)), "utf8");
await writeFile(join(work, "ext", "index.ts"), source);
process.env.PI_CODING_AGENT_DIR = agent;

const extension = await import(pathToFileURL(join(work, "ext", "index.ts")).href);
const registered = new Map();
await extension.default({ registerProvider: (name, config) => registered.set(name, config) });

const modelOf = (provider) => registered.get(provider)?.models?.[0];
const compatOf = (provider) => modelOf(provider)?.compat ?? {};
const thinking = (provider) => {
  const compat = compatOf(provider);
  return (
    compat.supportsReasoningEffort === true &&
    compat.thinkingFormat === undefined &&
    compat.chatTemplateKwargs === undefined &&
    compatOf(provider).supportsStore === false &&
    modelOf(provider)?.thinkingLevelMap?.off === "none"
  );
};

console.log("\ncrucible");
ok("the served id is registered", modelOf("crucible")?.id === "Qwen 3.8 Flash Next");
ok("context is the health window", modelOf("crucible")?.contextWindow === 262144);
ok("maxTokens stays clamped to the configured value", modelOf("crucible")?.maxTokens === 32768);
ok("reasoning stays on", modelOf("crucible")?.reasoning === true);
ok("no developer role", compatOf("crucible").supportsDeveloperRole === false);
ok("strict tools allowed", compatOf("crucible").supportsStrictMode === true);
ok("top-level reasoning_effort, none for off", thinking("crucible"));
ok("the configured vision input survives", JSON.stringify(modelOf("crucible")?.input) === JSON.stringify(["text", "image"]));
ok("the configured effort map survives", modelOf("crucible")?.thinkingLevelMap?.high === "xhigh");

console.log("\ngufo");
ok("context is context_length", modelOf("gufo")?.contextWindow === 262144);
ok("vision comes from input_modalities", JSON.stringify(modelOf("gufo")?.input) === JSON.stringify(["text", "image"]));
ok("developer role allowed", compatOf("gufo").supportsDeveloperRole === true);
ok("strict tools allowed", compatOf("gufo").supportsStrictMode === true);
ok("top-level reasoning_effort, none for off", thinking("gufo"));

console.log("\nllama.cpp");
ok("a discovered preset is registered", modelOf("llama")?.id === "qwen");
ok("a --kv-unified window is divided by the slots", modelOf("llama")?.contextWindow === 65536);
ok("the pool is recorded for the subagents extension", JSON.stringify(modelOf("llama")?.sharedPool) === JSON.stringify({ pool: 131072, slots: 2 }));
ok("no developer role", compatOf("llama").supportsDeveloperRole === false);
ok("thinking comes from the chat template", compatOf("llama").thinkingFormat === "chat-template");
ok("the template switch is the kwarg", JSON.stringify(compatOf("llama").chatTemplateKwargs) === JSON.stringify({ enable_thinking: { $var: "thinking.enabled" } }));

console.log("\nother servers");
ok("a server that is none of the engines is left untouched", !registered.has("nope"));

if (live) {
  console.log("\nlive crucible");
  ok("the real window is the health context", modelOf("crucible")?.contextWindow === 262144);
  ok("the real served id is registered", modelOf("crucible")?.id === "Qwen 3.8 Flash Next");
}

if (liveRequest) {
  const key = extension.expandValue(framework.apiKey);
  const headers = { "content-type": "application/json", authorization: `Bearer ${key}` };
  const post = (body) => fetch(`${live}/chat/completions`, { method: "POST", headers, body: JSON.stringify(body) });
  const message = [{ role: "user", content: "ping" }];

  console.log("\nlive requests");
  const on = await post({
    model: "Qwen 3.8 Flash Next",
    messages: message,
    max_tokens: 32,
    temperature: 0,
    stream: true,
    stream_options: { include_usage: true },
    store: false,
    reasoning_effort: "xhigh",
  });
  const stream = await on.text();
  ok("thinking-on body accepted", on.status === 200);
  ok("the stream ends with usage and timings", stream.includes('"timings"') && stream.includes("data: [DONE]"));

  const off = await post({
    model: "Qwen 3.8 Flash Next",
    messages: message,
    max_tokens: 32,
    temperature: 0,
    stream: false,
    store: false,
    reasoning_effort: "none",
  });
  ok("thinking-off body accepted", off.status === 200);

  const developer = await post({
    model: "Qwen 3.8 Flash Next",
    messages: [{ role: "developer", content: "x" }, ...message],
    max_tokens: 8,
    stream: false,
  });
  ok("the developer role is refused", developer.status === 400);
}

server.close();
await rm(work, { recursive: true, force: true });
console.log(failed === 0 ? "\nall checks passed" : `\n${failed} check(s) failed`);
process.exit(failed === 0 ? 0 : 1);
