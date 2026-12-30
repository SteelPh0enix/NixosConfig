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
  Your system configuration is in ~/nixos-config/. Pi and Pi Roam agent configuration is managed via
  home-manager under ~/nixos-config/home-manager/.
- ALWAYS ground your research with the SearXNG web search tool, never with recall alone.
  Search returns snippets only; open page bodies with the Chrome tools (navigate, then take a snapshot).
  Use Chrome interaction tools only when a page needs clicks or typing.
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
