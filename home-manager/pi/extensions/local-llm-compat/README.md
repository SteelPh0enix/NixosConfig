# local-llm-compat

Keeps pi's model catalog honest about the local inference engine behind a provider.

A `models.json` entry for a local engine is hand-written, so it drifts: `contextWindow` after a re-fit or a
re-launch, `reasoning` and the thinking fields when the engine changes, `input` when a vision projector
appears or goes away, and the whole `compat` block when a different engine answers on the same port. At
startup, and on every catalog refresh, this extension asks the server behind each configured provider what
it actually serves, classifies it as llama.cpp, gufo or crucible, and re-registers the provider with the
server's own answers.

## What it adds

Nothing you interact with — no command, no tool, no panel, and no model is ever loaded or unloaded. A catalog
refresh is enough to re-read a server, so a `--fit`, a new chat template or another engine on the port needs
no restart of pi.

## The three engines

| engine | reads | context from | thinking |
|---|---|---|---|
| llama.cpp router | `/props`, `/models`, per-model `/props?model=&autoload=false` | served `n_ctx`, else the preset's `--ctx-size`, else 128K | read out of the served chat template |
| gufo | `/v1/models` | `context_length` | top-level `reasoning_effort`, `none` for off |
| crucible | `/v1/models`, `/health` | `/health` `context` | top-level `reasoning_effort`, `none` for off |

A llama.cpp `--kv-unified` preset gives all its slots one shared KV pool, so the window is divided by the
slot count — otherwise two parallel requests would each claim the whole pool and overrun it. The pool itself
is recorded on the model (`sharedPool`), so an extension that knows how many tasks actually run can re-divide
it by that count instead. gufo and crucible give each session its own context, so nothing is divided.

## Configuration

None of its own. It reads the local providers in `~/.pi/agent/models.json`, and both shapes work:

```jsonc
// a provider you pin models on ...
"framework": { "baseUrl": "http://host:51536/v1", "api": "openai-completions", "apiKey": "none",
               "models": [{ "id": "Qwen 3.8 Flash Next", "name": "qwen-next" }] },
// ... and one that takes whatever the engine advertises
"local-router": { "baseUrl": "http://host:51537/v1", "api": "openai-completions", "apiKey": "none",
                  "models": [] }
```

With `"models": []` the presets or served ids the engine advertises become the model list, so adding a
preset server-side needs no config change.

`apiKey` may be a literal, `$NAME`, or a leading `!` whose trimmed output is the key — which is how a secret
stays out of git. Anything you write under a model's `modelOverrides` is applied on top of everything the
server said, so a model can always be pinned by hand.

## Setup gotchas

- Only providers **you** put in `models.json` are touched. The built-in `llama.cpp` provider is left alone: its
  own code already reads the server.
- A server started with a key answers 401 to everything but `/health` (llama.cpp, crucible), or needs the
  gufo-auth front door, so a provider without a working key stays exactly as `models.json` describes it.
- Detection asks `/v1/models` first: gufo's `/props` is llama-shaped, so reading `/props` first would call it
  llama.cpp. A server that is none of the three (a remote OpenAI-compatible API) is left untouched.
- A preset the router has not loaded cannot describe itself: it starts from its `--ctx-size` arg and without
  thinking. Load it, refresh the catalog once, and both fill in.
- A provider is registered whole. If the server does not offer one of the models you configured, the provider
  is left untouched rather than rewritten around the gap.
- Servers are probed at startup with a 2s budget each, in parallel; an unreachable one leaves the configuration
  as written.
- `LOCAL_LLM_COMPAT_DEBUG=1` writes one stderr line per provider: the engine, the resolved window, what was
  filled in, or why nothing was.

How the answers are read and applied: [AGENTS.md](AGENTS.md).
