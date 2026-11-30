# local-llm-compat internals

For whoever changes the probing and the re-registration. [README.md](README.md) stops at what a user has to
set up; this is how each engine's answers become pi catalog entries.

## Classifying the server

Per configured provider, at startup and on every catalog refresh:

1. `GET /v1/models` (with the provider's key). A top-level `crucible_version`, or an entry with
   `owned_by: "crucible"`, means crucible; an entry with `owned_by: "gufo"` means gufo.
2. Otherwise `GET /props`. A llama.cpp router answers with `role: "router"`, `model_alias` or
   `chat_template_caps`; anything else is left alone.

`/v1/models` comes first because gufo's `/props` is llama-shaped (`model_alias`), so a props-first probe would
misclassify it. A server that answers neither shape (a remote OpenAI-compatible API, a wrong key) keeps the
`models.json` entry exactly as written.

## What is read

| Engine | Read | Used for |
|---|---|---|
| llama.cpp | `GET /props` | whether it is a llama.cpp server, `models_autoload` |
| llama.cpp | `GET /models` | `contextWindow` from `meta.n_ctx` or the preset's `--ctx-size` arg, `input` from `architecture.input_modalities`, instance ids, aliases, `status.value`, and the `--parallel` / `--kv-unified` launch args |
| llama.cpp | `GET /props?model=X&autoload=false`, loaded or sleeping instances only | served `n_ctx`, `total_slots`, vision, the thinking switch and the effort variable the template declares, the effort values it accepts, `chat_template_caps.supports_reasoning_effort` and `supports_preserve_reasoning` |
| gufo | `GET /v1/models` | ids, `context_length`, `input` from `architecture.input_modalities` |
| crucible | `GET /v1/models` | ids, and `crucible_version` for classification |
| crucible | `GET /health` (no key needed) | `context` as the window, `sessions` as the slot count |

The per-model llama.cpp read carries `autoload=false`: a probe must never load a model on a router that keeps
one preset resident. gufo and crucible serve one resident model, so `/v1/models` and `/health` load nothing.

## What is applied

| Server says | Applied |
|---|---|
| served `n_ctx`, else the preset's `--ctx-size`, else pi's 128K default; with `--kv-unified` and more than one slot, divided by the slot count | `contextWindow`, and `maxTokens` clamped down to it |
| `--kv-unified` with more than one slot | `sharedPool: { pool, slots }` on the registered model, so a concurrent-session extension can re-divide the pool by the tasks actually running |
| gufo `context_length`; crucible `/health` `context` | `contextWindow`, and `maxTokens` clamped down to it |
| vision projector present / absent (llama.cpp, gufo) | `input` `["text", "image"]` / `["text"]` |
| any thinking switch, effort, or thinking tags of its own (llama.cpp) | `reasoning: true`, otherwise `false` |
| template emits thinking tags but reads no variable about it (LFM2.5) | `reasoning: true`, no thinking format, `thinkingLevelMap` left as `models.json` gave it - only `off` means anything to it |
| template declares its own variables (a switch such as `enable_thinking` or `thinking`, or a `*_reasoning_effort`) | `compat.thinkingFormat: "chat-template"` with `chatTemplateKwargs` carrying the switch and, when the template names the values it accepts, the effort too; `preserve_thinking` only when the template declares it |
| template only reads OpenAI's `reasoning_effort` | `supportsReasoningEffort: true` and a `thinkingLevelMap` over the efforts the template names, others marked null |
| gufo or crucible | `supportsReasoningEffort: true`, top-level `reasoning_effort` (both accept `none`), `thinkingLevelMap.off: "none"`; a hand-written `thinkingFormat`/`chatTemplateKwargs` is removed |
| `modelOverrides` | applied last, so a hand-written value always beats what was probed |

Compat per engine, as pi's `openai-completions` compat fields:

| | `supportsStore` | `supportsDeveloperRole` | `supportsStrictMode` | `supportsUsageInStreaming` | `maxTokensField` | `supportsLongCacheRetention` |
|---|---|---|---|---|---|---|
| llama.cpp | false | false | false | true | `max_tokens` | false |
| gufo | false | true | true | true | `max_tokens` | false |
| crucible | false | false | true | true | `max_tokens` | false |

## Providers with no models

Only presets pi can actually route are registered for a llama.cpp router: a loaded or sleeping instance, or a
cold one when the router reports `models_autoload`. Presets that can only answer with vectors (`--embeddings`
or `--pooling` in their launch args) are left out. gufo and crucible list only what they serve.

A `--kv-unified` preset gives all its slots one shared KV pool, so `-c` is the pool, not a per-request window:
the window is divided by the slot count or two parallel requests would each claim the whole pool and together
overrun it. `--no-kv-unified` keeps one cache per slot, so the window is left whole. The slot count comes from
`total_slots` when the instance answers, and from `--parallel` when it is still cold.

A cold preset cannot report its template or its served context, so it starts from its `--ctx-size` arg (pi's
128K default when the preset passes none) and without thinking. gufo and crucible report their one model up
front.

## Things that bite

- Effort levels are only claimed when the template can take them: a template that validates its effort (most
  Qwen ones: `xhigh`/`medium`/`low`) 500s on `high`, and pi sends `thinkingLevelMap[level] ?? level`.
- Switch and effort names come out of the template's own jinja expressions, ignoring its comments and strings.
  A template that switches thinking under a name never seen before still works; one that only mentions
  thinking in prose is read as having no switch.
- Registering a provider replaces its whole model list, which is why one configured model missing from the
  server means the provider is left alone entirely rather than partially rebuilt.
- The built-in `llama.cpp` provider is skipped so its classifier models survive.
- gufo refuses unknown request fields, and its thinking switch is not llama.cpp's top-level one: the derived
  compat sends top-level `reasoning_effort` instead, so a hand-written `thinkingFormat: "qwen"` is removed.
- Crucible refuses every request field outside its allow-list, which is why its compat is derived rather than
  hand-written; its `/health` is the only route that answers without the key.
- `modelOverrides` is applied last, so a hand-written value always beats what was probed.

## Files

| file | what it holds |
|---|---|
| `index.ts` | everything: classify the server, probe what answers, apply the answers, register the provider, `refreshModels` |
| `test-utils/check.mjs` | offline check against fake llama.cpp, gufo and crucible servers; `--live` adds the real crucible |

`LOCAL_LLM_COMPAT_DEBUG=1` writes one stderr line per provider: the engine, the resolved window, what was
filled in, or why nothing was.
