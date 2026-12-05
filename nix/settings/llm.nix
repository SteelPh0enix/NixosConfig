{ llamaModelsPath, crucibleHomePath }:
{
  # The units that share llmPort; they conflict, so only one is up at a time. Each engine names the
  # units it needs: gufo is unreachable without the caddy front door that owns llmPort.
  llmEngineUnits = {
    crucible = [ "crucible" ];
    crucible-qwen4 = [ "crucible-qwen4" ];
    gufo = [
      "gufo-auth"
      "gufo"
    ];
    llama-server-rocm = [ "llama-server-rocm" ];
    llama-server-vulkan = [ "llama-server-vulkan" ];
  };
  # The unit that boots with the system; the others start by hand.
  defaultLlmEngine = "crucible";

  # Models kept resident at once.
  llamaModelsMax = 1;

  # The Qwen3.8-Flash-Next target and its shared MTP sidecar, under llamaModelsPath so the
  # `llm` account can read them.
  gufoModelPath = "${llamaModelsPath}/models/qwen/3.8-Flash-Next/UD-Q4_K_XL/Qwen3.8-Flash-Next-UD-Q4_K_XL-00001-of-00004.gguf";
  gufoMtpPath = "${llamaModelsPath}/models/qwen/3.8-Flash-Next/UD-Q4_K_XL/MTP/mtp-Qwen3.8-Flash-Next-shared-Q8_0.gguf";
  gufoServedModelName = "Qwen 3.8 Flash Next";
  gufoContext = 262144;
  # One session: the main agent and a subagent queue on the same slot.
  gufoSessions = 1;
  # Gufo sizes the continuation cache from free RAM once at startup and never re-checks it.
  gufoCacheRamBytes = 4 * 1024 * 1024 * 1024;
  # A stalled generation exits as device_lost so systemd restarts the engine.
  gufoStallTimeoutMs = 120000;

  llamaRocmImage = "llama-rocm-10.1-strix-llama";
  llamaRocmContainerPort = 44444;

  # Crucible's packs and the conversation caches they spill to, all under its own home (see
  # paths.nix) because the engine runs as `llm`. The two units conflict and share llmPort, so the
  # pack that is not loaded just waits on disk.
  crucibleModelPath = "${crucibleHomePath}/models/qwen/3.8-Flash-Next/EXL3-4.05bpw_h6_ng6";
  crucibleStatePath = "${crucibleHomePath}/crucible-states";
  # The model id pi and omp pin for the framework endpoint while this unit is up.
  crucibleServedModelName = "Qwen 3.8 Flash Next";
  # Context per slot: Flash-Next keeps its native 262144, Qwen4 takes half of its 1M.
  crucibleContext = 262144;
  crucibleQwen4Context = 524288;
  crucibleQwen4ModelPath = "${crucibleHomePath}/models/qwen/4-35B-A3B/EXL3-5.05bpw";
  crucibleQwen4StatePath = "${crucibleHomePath}/crucible-qwen4-states";
  # The model id pi and omp pin for the framework endpoint while Qwen4 is up.
  crucibleQwen4ServedModelName = "Qwen 4 35B A3B";

  # Parallel sessions each Crucible unit serves at once (`--streams`). Measured 2026-11-25 with both
  # Flash-Next slots full (~250k tokens each): GTT peak 94.7 of 124 GiB, no OOM, so 2 fits; the
  # 2026-11-15 OOM was a second slot on top of GTT a killed predecessor still held. Flash-Next is the
  # tight one, Qwen4's pack and KV are smaller. Upstream measured 4, but 3 would not fit.
  crucibleStreams = 2;
}
