// The llama.cpp server behind pi's model: where it lives, whether it is one at all, and the two endpoints the
// footer reads. Nothing here knows about pi's request; `state.ts` decides what to do with what comes back.

import { homedir } from "node:os";
import { readFileSync } from "node:fs";
import { execSync } from "node:child_process";
import { join } from "node:path";
import { debug } from "./debug.ts";

export type Slot = {
  id?: number;
  n_ctx?: number;
  is_processing?: boolean;
  /** The size of the slot's whole KV (`prompt.tokens.size()`): cached prefix, what it has batched and what it has
   * generated — never the size of the prompt being processed, which is why the prompt total comes from the stream. */
  n_prompt_tokens?: number;
  n_prompt_tokens_processed?: number;
  n_prompt_tokens_cache?: number;
  next_token?: { n_decoded?: number }[];
};

export type Timings = {
  cache_n?: number;
  prompt_n?: number;
  prompt_per_second?: number;
  predicted_n?: number;
  predicted_per_second?: number;
  draft_n?: number;
  draft_n_accepted?: number;
};

export type Metrics = {
  deferred?: number;
  processing?: number;
  busy?: number;
  accepted?: number;
  drafted?: number;
  nmax?: number;
};

const PROBE_TIMEOUT_MS = 1500;

/** Per-request timeout for the `/slots` and `/metrics` polls; the probe has its own, PROBE_TIMEOUT_MS. */
const FETCH_TIMEOUT_MS = 1500;

/**
 * Waits between the asks of one `/props` round. A root whose round ends without an answer is left unknown until the
 * next round, which `probeRoot` starts afresh on a new session or a model switch.
 */
const PROBE_WAITS_MS = [2000, 5000, 15000, 30000, 60000];

/** `root|instance`, which is what both /metrics caches and the measured speeds are kept under. */
export const keyOf = (r: { root: string; instance: string }): string => `${r.root}|${r.instance}`;

/**
 * The server root behind an inference baseUrl, `/v1` stripped. The same helper sits in ../local-llm-compat/index.ts:
 * the two extensions are installed side by side but never import each other, so a change to how that root is found
 * belongs in both.
 */
export function serverRoot(baseUrl: string): string | undefined {
  try {
    const url = new URL(baseUrl);
    if (url.protocol !== "http:" && url.protocol !== "https:") return undefined;
    url.pathname = url.pathname.replace(/\/+$/, "").replace(/\/v1$/, "");
    url.search = "";
    url.hash = "";
    return url.toString().replace(/\/$/, "");
  } catch {
    return undefined;
  }
}

/** Which machine this is, short enough for a detail cell: `pc:51536`, `local:51536`. */
export const shortHost = (root: string): string => {
  try {
    const url = new URL(root);
    const loopback = ["localhost", "127.0.0.1", "0.0.0.0", "::1"].includes(url.hostname);
    const name = loopback ? "local" : (url.hostname.split(".").at(-1) ?? url.hostname);
    return url.port ? `${name}:${url.port}` : name;
  } catch {
    return root;
  }
};

/**
 * llama.cpp answers 401 for everything but `/health` once it runs with `--api-key`, so the three reads below need the
 * key pi sends: models.json keeps it next to the provider's baseUrl, and its absence means an open server. The same
 * helper sits in ../local-llm-compat/index.ts, so a change to where the key comes from belongs in both.
 */
/**
 * How models.json spells a value: `$NAME` or `${NAME}` is that variable of the environment, a leading `!` runs the
 * rest in a shell and its trimmed stdout is the value - pi reads keys the same way, which is what lets the secret
 * stay in a file outside git - and anything else is the value itself.
 */
function expandValue(raw: string): string {
  if (raw.startsWith("!")) {
    try {
      return execSync(raw.slice(1), { encoding: "utf8", timeout: 5000, stdio: ["ignore", "pipe", "ignore"] }).trim();
    } catch {
      return "";
    }
  }
  const found = /^\$(?:\{(\w+)\}|(\w+))$/.exec(raw);
  const name = found?.[1] ?? found?.[2];
  return name === undefined ? raw : process.env[name] ?? "";
}

let keys: Map<string, string> | undefined;

function configuredKeys(): Map<string, string> {
  if (keys) return keys;
  keys = new Map();
  try {
    const dir = process.env.PI_CODING_AGENT_DIR ?? join(homedir(), ".pi", "agent");
    const text = readFileSync(join(dir, "models.json"), "utf8").replace(/^\uFEFF/, "");
    const providers = JSON.parse(text).providers as Record<string, { baseUrl?: string; apiKey?: string; models?: { baseUrl?: string }[] }> | undefined;
    for (const provider of Object.values(providers ?? {})) {
      const root = serverRoot(provider.baseUrl ?? provider.models?.[0]?.baseUrl ?? "");
      const key = expandValue(provider.apiKey ?? "");
      if (root && key) keys.set(root, key);
    }
  } catch (error) {
    debug(`models.json unreadable: ${error instanceof Error ? error.message : String(error)}`);
  }
  return keys;
}

function authFor(url: string): Record<string, string> | undefined {
  const found = [...configuredKeys()].find(([root]) => url.startsWith(`${root}/`));
  return found ? { authorization: `Bearer ${found[1]}` } : undefined;
}

/** Settled "is this a llama.cpp-compatible server" answers; unknown roots are treated as one. */
const llamaRoots = new Map<string, boolean>();
const probing = new Set<string>();

type PropsShape = { role?: string; model_alias?: string; chat_template_caps?: unknown };

const looksLikeLlama = (props: PropsShape): boolean =>
  props.role === "router" || typeof props.model_alias === "string" || props.chat_template_caps !== undefined;

/**
 * gufo is not llama.cpp, but it serves llama.cpp's `/slots`, `/metrics` and `prompt_progress`/`timings`, so the
 * footer works against it. Its `/props` is a stub that demands a `?model=` and carries none of the fields above,
 * so it names itself in `/v1/models` instead (`owned_by: "gufo"`) — the one place the probe looks when `/props`
 * did not answer. `undefined` means the model list did not answer, which is not an answer about the server.
 */
async function looksLikeGufo(root: string): Promise<boolean | undefined> {
  try {
    const url = `${root}/v1/models`;
    const response = await fetch(url, { headers: authFor(url), signal: AbortSignal.timeout(PROBE_TIMEOUT_MS) });
    if (!response.ok) return false;
    const body = (await response.json()) as { data?: { owned_by?: string }[] };
    return body.data?.some((model) => model.owned_by === "gufo") ?? false;
  } catch {
    return undefined;
  }
}

/**
 * One /props per server, off the request path: it decides polling, timings injection and whether to take the footer
 * at all. An answer - either way - is settled for good. A request that gets no usable reply says nothing about what
 * the server is (a stalled DNS lookup, a router still loading, a proxy's empty 200), so nothing is kept from it and
 * the question is asked again after a wait; while it is outstanding the root is unknown, which holds everything but
 * the probe itself back. Only a server that answers stops being asked.
 */
export function probeRoot(root: string, onAnswer: (answer: boolean) => void): void {
  if (llamaRoots.has(root) || probing.has(root)) return;
  const ask = (waits: number[]): void => {
    probing.add(root);
    const url = `${root}/props`;
    fetch(url, { headers: authFor(url), signal: AbortSignal.timeout(PROBE_TIMEOUT_MS) })
      .then(async (response): Promise<boolean> => {
        if (response.ok) {
          const props = (await response.json()) as PropsShape;
          return looksLikeLlama(props);
        }
        // gufo answers /props without a ?model= with 400 missing_model and is compatible; a server that answered
        // with a body and no llama.cpp field is something else, and is not asked again.
        const gufo = await looksLikeGufo(root);
        if (gufo === undefined) throw new Error("/v1/models did not answer");
        return gufo;
      })
      .then((answer) => {
        probing.delete(root);
        llamaRoots.set(root, answer);
        debug(`${root}: llama.cpp=${answer}`);
        onAnswer(answer);
      })
      .catch((error: unknown) => {
        const [wait, ...rest] = waits;
        const why = error instanceof Error ? error.message : String(error);
        if (wait === undefined) {
          // Out of asks: the root stays unknown, and the next session or model switch starts a fresh round.
          probing.delete(root);
          return void debug(`${root}: no answer (${why}), left unknown`);
        }
        debug(`${root}: no answer (${why}), asking again in ${wait / 1000}s`);
        // Unreferenced, so a retry still owed never keeps pi running a moment past what it was asked to do.
        (setTimeout(ask, wait, rest) as { unref?: () => void }).unref?.();
      });
  };
  ask(PROBE_WAITS_MS);
}

export const isLlama = (root: string | undefined): boolean => (root === undefined ? false : llamaRoots.get(root) ?? true);

/**
 * Whether the `/props` probe has answered *yes* for this root. Until it has, nothing but the probe itself goes out:
 * a model that is not served by llama.cpp would otherwise have `/slots` and `/metrics` asked of it — of some
 * third-party API, at worst — while the one request that would say so is still on its way.
 */
export const isKnownLlama = (root: string): boolean => llamaRoots.get(root) === true;

export async function fetchSlots(root: string, instance: string): Promise<Slot[] | undefined> {
  try {
    const url = `${root}/slots?${new URLSearchParams({ model: instance })}`;
    const response = await fetch(url, { headers: authFor(url), signal: AbortSignal.timeout(FETCH_TIMEOUT_MS) });
    if (!response.ok) return undefined;
    return (await response.json()) as Slot[];
  } catch (error) {
    debug(`/slots: ${error instanceof Error ? error.message : String(error)}`);
    return undefined;
  }
}

/** The slot carrying our request: a processing one, else the busiest. Exact only with --parallel 1. */
export function pickSlot(slots: Slot[]): Slot | undefined {
  if (slots.length === 0) return undefined;
  return slots.find((slot) => slot.is_processing) ?? slots.reduce((a, b) => ((b.n_prompt_tokens ?? 0) > (a.n_prompt_tokens ?? 0) ? b : a));
}

/** Optional per-instance metrics; `false` means this server has no /metrics endpoint at all. */
export const metricsSupport = new Map<string, boolean>();

function parseMetrics(text: string): Metrics {
  const value = (name: string): number | undefined => {
    const found = new RegExp(`^llamacpp:${name} (\\S+)$`, "m").exec(text);
    return found ? Number(found[1]) : undefined;
  };
  return {
    deferred: value("requests_deferred"),
    processing: value("requests_processing"),
    busy: value("n_busy_slots_per_decode"),
    accepted: value("spec_decode_num_accepted_tokens_total"),
    drafted: value("spec_decode_num_draft_tokens_total"),
    nmax: value("n_tokens_max"),
  };
}

/**
 * autoload=false is required: on a router /metrics is proxied per model and a plain read would load the
 * instance. The rate gauges are not read at all, since every scrape resets the buckets behind them.
 */
async function fetchMetrics(root: string, instance: string): Promise<Metrics | "off" | undefined> {
  try {
    const url = `${root}/metrics?${new URLSearchParams({ model: instance, autoload: "false" })}`;
    const response = await fetch(url, { headers: authFor(url), signal: AbortSignal.timeout(FETCH_TIMEOUT_MS) });
    if (response.ok) return parseMetrics(await response.text());
    // 501 "Start it with --metrics" is the only answer that means there is no /metrics; anything else, including a
    // router refusing to speak for an instance that is not loaded, is worth asking about again.
    return response.status === 501 && /does not support metrics/i.test(await response.text()) ? "off" : undefined;
  } catch {
    return undefined;
  }
}

/** The last scrape per server+instance, so a request whose first scrape is late or lost does not show a row of dashes. */
export const metricsShown = new Map<string, Metrics>();

let scraping = false;

/** One scrape at a time; `undefined` means there is nothing new to show, `false` support means never again. */
export async function scrapeMetrics(root: string, instance: string): Promise<Metrics | undefined> {
  const key = keyOf({ root, instance });
  if (scraping || metricsSupport.get(key) === false) return undefined;
  scraping = true;
  try {
    const result = await fetchMetrics(root, instance);
    if (result === "off") {
      metricsSupport.set(key, false);
      debug(`${key}: no /metrics`);
      return undefined;
    }
    if (!result) return undefined; // cold instance or a hiccup: ask again next time
    metricsSupport.set(key, true);
    metricsShown.set(key, result);
    return result;
  } finally {
    scraping = false;
  }
}
