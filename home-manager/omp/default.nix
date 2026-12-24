# oh-my-pi (`omp`), a pi fork, installed beside pi. It reads and writes only ~/.omp, so nothing
# here touches the ~/.pi/agent files home-manager/pi owns.
{
  disco-elysium-skills,
  lib,
  omp,
  pkgs,
  settings,
  ...
}:
let
  agentDir = ".omp/agent";
  ompBin = "${omp.packages.${pkgs.stdenv.hostPlatform.system}.default}/bin/omp";
in
{
  imports = [ omp.homeManagerModules.default ];

  programs.omp = {
    enable = true;

    # omp writes config.yml itself and this activation replaces it, so a value changed in
    # /settings reverts to one of these on the next switch.
    settings = {
      defaultThinkingLevel = "xhigh";
      modelRoles.default = "framework/Qwen 3.8 Flash Next";
      # Subagents run on the same engine - it is the only model.
      modelRoles.task = "framework/Qwen 3.8 Flash Next";
      # Vision (?q= image questions) stays on the box. The framework server holds
      # one of the two Qwen units at a time; the role names the boot-default engine
      # and the chain below names the other, so whichever is loaded answers.
      modelRoles.vision = "framework/Qwen 3.8 Flash Next";
      advisor.enabled = false;
      modelRoles.web = "web/searxng";
      searxng.endpoint = "http://${settings.searchDomain}:${toString settings.searxngPort}";
      exa.enabled = false;
      # Empty chains keep every role on this box; an explicitly named selector can still reach
      # a cloud model.
      retry.fallbackChains.default = [ ];
      retry.fallbackChains.smol = [ ];
      retry.fallbackChains.task = [ ];
      retry.fallbackChains.tiny = [ ];
      retry.fallbackChains.slow = [ ];
      retry.fallbackChains.plan = [ ];
      retry.fallbackChains.commit = [ ];
      retry.fallbackChains.memory = [ ];
      retry.fallbackChains.widget = [ ];
      # Both framework models: the walk stays on this box when a unit is down.
      retry.fallbackChains.vision = [
        "framework/Qwen 4 35B A3B"
        "framework/Mistral 5 Nano"
      ];
      retry.fallbackChains.judge = [ ];
      retry.fallbackChains.web = [ ];
      images.describeForTextModels = false;

      display.showTokenUsage = true;
      display.shimmer = "kitt";
      display.pinnedAgents = "full";
      display.subagentLivePreview = true;
      display.showTurnTime = true;
      display.cacheMissMarker = true;

      # The activation replaces config.yml, so onboarding would replay on every switch.
      startup.setupWizard = false;
      # The flake pins the revision; nix decides when omp updates, not the TUI.
      startup.checkUpdate = false;
      update.auto = false;

      composer.shape = "band";
      composer.tokenRate = true;

      statusLine.preset = "full";
      statusLine.separator = "powerline";
      statusLine.contextLine = "annotated";
      statusLine.sessionAccent = true;
      # The terminal's own background instead of the theme's.
      statusLine.transparent = true;
      statusLine.compactThinkingLevel = false;
      statusLine.showHookStatus = true;

      theme.dark = "dark-neon-noir";
      theme.light = "light-retro";
      symbolPreset = "nerd";

      tui.resizeScrollback = "append";
      tui.titleSpinner = "braille";
      tui.tight = false;
      tui.vimMode = true;
      tui.vimModeDisplay = "text";
      # keeps the selection working, and scrolling without Shift
      tui.mouse = false;
      tui.hyperlinks = "always";
      tui.completeScrollback = true;

      terminal.showProgress = true;
      readLineNumbers = true;
      personality = "pragmatic";
      treeFilterMode = "default";
      todo.eager = "preferred";
      todo.reminders = false;
      todo.midRunNudges = "off";

      task.showResolvedModelBadge = true;
      # One subagent at a time on the engine's only slot, and no side request probing it.
      task.maxConcurrency = 1;
      task.completionProbe = false;
      task.eager = "default";
      task.structured = true;
      task.enableEffort = true;
      task.enableLsp = true;
      # Isolated subagents get a worktree of their own.
      task.isolation.enabled = true;

      contextPromotion.enabled = false;
      compaction.methodOrder = [
        "remote"
        "shake"
        "soft"
        "handoff"
      ];
      # No speculative summarize: it would contend with the live session for a stream.
      compaction.asyncEnabled = false;
      compaction.idleEnabled = false;
      # omp-vcc replaces the history at 85% of the window.
      compaction.thresholdPercent = 85;
      extendedContext = true;

      edit.mode = "hashline";
      read.renderMarkdown = true;
      lsp.formatOnWrite = true;
      lsp.diagnosticsOnEdit = true;
      astGrep.enabled = true;
      checkpoint.enabled = true;
      plan.defaultOnStartup = false;
      plan.autosave = false;

      memory.backend = "hindsight";
      # One shared bank tagged per project; untagged (global) memories still recall.
      hindsight.apiUrl = "http://${settings.forgejoDomain}:${toString settings.hindsightPort}";
      hindsight.scoping = "per-project-tagged";

      # The interceptor blocks shell calls that a dedicated tool covers, and names the tool.
      bashInterceptor.enabled = true;
      # omp's stock patterns also match statements inside pipelines and `;`/`&&` chains
      # (`cmd | grep`), where the suggested tool cannot replace the shell; these narrowed
      # copies fire only on plain standalone file operations.
      bashInterceptor.patterns = builtins.fromJSON (builtins.readFile ./bash-interceptor-patterns.json);
      github.enabled = true;
      error.notify = "on";
      # No idle recap: it asks the server's only slot to restate the conversation.
      recap.enabled = false;

      # No telemetry, update, or marketplace traffic; model-list GETs remain.
      telemetry.otlpExportEnabled = false;
      # Spotlight sends tool output and conversation state to cloud.stencil.so.
      spotlight.experiment.enabled = false;
      dev.autoqa = false;
      dev.autoqaConsent = "denied";
      dev.autoqaPush.endpoint = "";
      marketplace.autoUpdate = "off";

      # An empty share.serverUrl is not a disable - it falls back to my.omp.sh - hence "none".
      collab.relayUrl = "";
      collab.autoStart = "off";
      share.serverUrl = "none";
      stream.serverUrl = "none";
      images.urls.enabled = false;
    };
  };

  # OMP-scoped env: belt-and-suspenders against a future settings change or a stray
  # OTEL_* export. OMP reads these from its own .env, so they do not leak to child shells.
  home.file."${agentDir}/.env".text = ''
    OTEL_SDK_DISABLED=true
    OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT=none
    PI_AUTO_QA=0
    PI_SPOTLIGHT_EXPERIMENT=0
  '';

  # The Hindsight tenant key reaches omp through its .env, never through Nix: read the
  # secret file at activation and replace the home-manager symlink with a private file.
  home.activation.hindsightToken = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    if [ -f "${settings.hindsightApiKeyFile}" ]; then
      env_file="$HOME/${agentDir}/.env"
      tmp="$(mktemp)"
      grep -v '^HINDSIGHT_API_TOKEN=' "$env_file" > "$tmp" || true
      printf 'HINDSIGHT_API_TOKEN=%s\n' "$(cat "${settings.hindsightApiKeyFile}")" >> "$tmp"
      rm -f "$env_file"
      install -m 600 "$tmp" "$env_file"
      rm -f "$tmp"
    fi
  '';

  # Stop the Codex client-version npm lookup; we do not use Codex. Bump with omp.
  home.sessionVariables.PI_AI_CODEX_CLIENT_VERSION = "0.172.0";

  # House rules from pi's APPEND_SYSTEM.md, read from the agent dir at every start.
  home.file."${agentDir}/APPEND_SYSTEM.md".source = ./APPEND_SYSTEM.md;
  # Model catalog; omp only reads it, so a store symlink is fine.
  home.file."${agentDir}/models.yml".source = ./models.yml;
  # Disco Elysium skills pack from the disco-elysium-skills flake input (GitHub), since a git
  # submodule is exported as an empty dir in this flake's store source. 26 de-* skills plus
  # the disco-elysium extension (per-prompt voice injection + thought cabinet) are copied into
  # the agent dir by install.sh during activation, not linked.
  home.file."${agentDir}/disco-elysium.json".source = ./disco-elysium.json;
  # omp-vcc config. The plugin writes this file itself, so declaring it here keeps the repo copy
  # authoritative.
  home.file.".omp/omp-vcc/config.json".source = ./omp-vcc-config.json;

  # omp-vcc is the omp-native port of pi-vcc: deterministic compaction with searchable history.
  home.activation.ompVccPlugin = {
    before = [ ];
    after = [ "installPackages" ];
    data = ''
      if ! ${ompBin} plugin list --json 2>/dev/null | grep -q '"name": "omp-vcc"'; then
        ${ompBin} plugin install omp-vcc || echo "omp-vcc: install failed, run 'omp plugin install omp-vcc' by hand" >&2
      fi
    '';
  };

  # linkGeneration has already removed any old home-manager links for these paths.
  home.activation.discoElysiumOmp = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run --quiet bash ${disco-elysium-skills}/install.sh omp --force
  '';
}
