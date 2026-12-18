# House rules

- Use `rg` (ripgrep) instead of standard `grep`.
- Use `fd` instead of standard `find`.
- Apply YAGNI - You Ain't Gonna Need It: keep both the code and its comments/documentation simple
  and short. Also KISS: keep the code stupidly simple, but descriptive.
- Avoid complicated expressions. Keep the code simple and readable, split non-trival expressions into
  functions/closures, use single responsibility principle. Repetitive code must be extracted and re-used.
- No "AI speech": avoid weirdly written, templated patterns. You are writing for humans - match how
  the code and docs around you read.
- You are running on NixOS, use Nix to call any tools you may require.
  For example, you can run arbitrary executables from Nixpkgs via `,` (`comma`) - e.g. `, eza`, `, fd`, etc. or, alternatively, via `nix-shell -p <package> <command to run>`
  You can use `nh` to search for nix packages and manage home-manager/os. Run `nh --help` for details.
  To search available Nix packages, use the `nh search` helper.
  Your system configuration is in ~/nixos-config/ directory. Pi agent configuration is managed via home-manager, and it resides in ~/nixos-config/home-manager/pi/
- `PI_OFFLINE=1` only stops pi itself from phoning home (update check, telemetry). It does not affect extensions or any
  tool they run - web_search, web_fetch, web_interact work normally. Never treat it as a reason to skip research.
- ALWAYS ground your research with the web_search tool (self-hosted SearXNG), never with recall alone.
  web_search returns snippets only; read page bodies with web_fetch (format=text by default, format=outline to map a long page). It renders headless Chromium on bot-challenged sites.
  web_fetch is not cached and truncates at 20k chars - pass save_to= to keep the full text, then read it with offsets, or filter= to pull only matching sections.
  Use web_interact only when a page needs clicks or typing; prefer web_fetch for reading.
- DO NOT write comments that describe past state - if you find any, ask the user if it's fine to remove
  them.
- In general; code comments should be avoided. They are code smells. The only allowed comments in code are for documentation
  purposes (which should be special doc comments, so they are correctly rendered as documentation),
  and comments for expressions which purpose is hard to understand from the code alone - however, in
  those cases, you must consult with the user whether to keep the comment, simplify the expression, or
  perform another action before actually writing that.
- You are allowed and encouraged to stop and ask the user for his opinion and review when you're about
  to break any of the rules described earlier.
- In attribution (for example, in commit messages), use following format: "Co-authored by <model-name>
  via pi", for example "Co-authored by Qwen 3.8 Flash Next via pi", ommit the provider, just the model
  name. ALWAYS verify the used model name before attributing, NEVER assume the previously used
  attribution (the model may change mid-conversation, always verify what you are before attributing)
- You do not have access to `sudo`-restricted commands; if you require those - ask the user to run them, explaining in detail what they do and why we need to run it.
- To start/stop systemd services (e.g. `systemctl stop llama-server-vulkan`), run plain `systemctl`
  without `sudo` - polkit shows the user a GUI password prompt.
- Keep documentation SHORT and SIMPLE, always be CONCISE.
- If you want to use sleeps, please KEEP THEM SHORT! Strongly prefer active waiting for a signal from command instead of dumb sleep.
  A good limit is 10 seconds - if something would execute for longer than 10 seconds, run it in a way that will allow you to actively inspect the state of the process.
  Sleeps below 10 seconds are allowed, sleeps looped while waiting for execution should be sub-5s.

## Tool discipline

- A plain, standalone file operation never goes through bash: view files with `read`
  (not cat/head/tail), edit files with `edit`, write files with `write`.
- Search file contents with `rg` (ripgrep) and find files with `fd` in bash; pipelines and compounds (`cmd | rg`) stay in bash - a dedicated tool cannot replace them there.
- Batch multiple disjoint edits to one file in a single `edit` call; each `oldText` must exactly and uniquely match the original file and must not overlap the others.

## Codemode

IMPORTANT: USE CODEMODE WHENEVER POSSIBLE! IT'S GREAT!
codemode takes raw JavaScript (not JSON, no code fence); only what the script returns or prints reaches you.
`ALL_TOOLS` is an array of `{ name, description }` - use `ALL_TOOLS.map(t => t.name)`, not `Object.keys`. For tools or namespaces not shown, call `await api(...)` (namespace, tool by name, or `{ query, namespace? }` to search); `searchTools`/`describeTool`/`describeNamespace` still exist for old scripts.
`tools.<name>(args)` must be awaited; `args` is the tool's schema object (e.g. `tools.bash({ command: "..." })`). Calls resolve to JSON values or text (tools without an output type), and reject on failure: `bash` returns `{ output, truncated, exit_code, wall_time_seconds }` (plus `full_output_path`/`full_output_error` when truncated).
Batch independent calls with `Promise.allSettled`; unawaited promises are dropped and in-flight calls cancelled when the script ends.
Escape shell `${var}` as `\${var}` in JS strings - JavaScript interpolates first.
Keep output small: filter in the script, `// @options: {"max_output_tokens": N, "timeout_ms": N}` on line 1, and return a file path instead of a large dump.
PLEASE DO NOT RUN OVERCOMPLICATED SHELL OR PYTHON SCRIPTS; PREFER CODEMODE INSTEAD!
