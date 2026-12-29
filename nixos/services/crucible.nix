# Crucible serves its packs on loopback behind llm-gateway, which owns `llmPort` and checks the
# Bearer key. One unit per pack: `settings.defaultLlmEngine` picks the one that boots, the others
# start by hand, and all of them conflict with each other and with the other engines.
{
  pkgs,
  lib,
  settings,
  ...
}:
let
  prepare = pkgs.writeShellScript "crucible-prepare" ''
    set -euo pipefail
    ${pkgs.coreutils}/bin/install -m 600 "$CREDENTIALS_DIRECTORY/api-key" "$STATE_DIRECTORY/api-key"
  '';

  mkServe =
    {
      name,
      modelPath,
      enginePath,
      servedModel,
      statePath,
      context,
      streams,
      lookup,
      prefill,
      conversationCacheMib,
    }:
    pkgs.writeShellScript "${name}-serve" ''
      set -euo pipefail
      exec ${pkgs.crucible}/bin/crucible-server \
        ${lib.escapeShellArg modelPath} \
        --engine ${enginePath} \
        --host ${settings.llmUpstreamHost} \
        --port ${toString settings.llmUpstreamPort} \
        --model-id ${lib.escapeShellArg servedModel} \
        --api-key-file "$STATE_DIRECTORY/api-key" \
        --streams ${toString streams} \
        --ctx ${toString context} \
        --lookup ${toString lookup} \
        --prefill ${toString prefill} \
        --conversation-cache-mib ${toString conversationCacheMib} \
        --host-reserve-mib 15360 \
        --state-dir ${lib.escapeShellArg statePath} \
        --state-disk-gib 200 \
        --vision \
        --clamp-max-tokens \
        --default-thinking on \
        --max-body-mib 16 \
        --systemd \
        --no-update-check
    '';

  otherEngines = [
    "gufo.service"
    "llama-server-rocm.service"
    "llama-server-vulkan.service"
  ];

  crucibleUnits = [
    "crucible"
    "crucible-qwen4"
    "crucible-mistral"
  ];

  mkUnit =
    {
      name,
      description,
      modelPath,
      enginePath,
      servedModel,
      statePath,
      context,
      streams ? settings.crucibleStreams,
      lookup ? 7,
      prefill ? 4096,
      conversationCacheMib ? 6144,
      memoryHigh ? "18G",
      extraEnvironment ? { },
    }:
    let
      peers = map (unit: "${unit}.service") (lib.remove name crucibleUnits);
      serve = mkServe {
        inherit
          name
          modelPath
          enginePath
          servedModel
          statePath
          context
          streams
          lookup
          prefill
          conversationCacheMib
          ;
      };
    in
    {
      inherit description;
      documentation = [ "https://github.com/jaedync/crucible-strix-halo" ];
      wantedBy = lib.optionals (settings.defaultLlmEngine == name) [ "multi-user.target" ];
      after = peers ++ otherEngines ++ [ "network-online.target" ];
      wants = [ "network-online.target" ];
      conflicts = peers ++ otherEngines;

      # The measured run of docs/QUICKSTART.md, step 6; each instantiation adds its own model's
      # draft tuning.
      environment = {
        # HOME moves with the state folder: llm's real home is on the root filesystem, which has no
        # room for the 200 GiB cache, and 0.38 wants the state folder changeable by `llm` or root
        # only, which the engine's own home satisfies.
        HOME = settings.crucibleHomePath;
        CRUCIBLE_PLE_HOST = "1";
        CRUCIBLE_COMPACT_STATE = "1";
        CRUCIBLE_PLE_FETCH = "1";
      }
      // extraEnvironment;

      serviceConfig = {
        Type = "notify";
        NotifyAccess = "main";
        ExecStartPre = prepare;
        ExecStart = serve;
        # systemd reads the secret as root; the copy is the file --api-key-file needs (0600, llm-owned).
        LoadCredential = "api-key:${settings.llmApiKeyFile}";
        StateDirectory = name;
        StateDirectoryMode = "0700";

        User = "llm";
        Group = "llm";
        SupplementaryGroups = [
          "video"
          "render"
        ];
        LimitMEMLOCK = "infinity";
        LimitNOFILE = 65536;
        LimitCORE = 0;

        # Only the host half is in the cgroup: weights and sessions are GTT charged to no unit.
        # The UMA fit check reads memory.max as the whole budget, weights included (Flash-Next
        # needs 92.2 GiB, Mistral 81.8 GiB), so the hard max must sit above that. The default
        # 6 GiB cache saves only above a 15 GiB reserve; 18G memory.high is the default throttle.
        MemoryHigh = memoryHigh;
        MemoryMax = "100G";
        MemorySwapMax = "0";

        WatchdogSec = 30;
        TimeoutStartSec = 1200;
        TimeoutStopSec = 120;
        Restart = "on-failure";
        RestartSec = 60;
        # 2 = bad config or bind, 78 = bad key file: a restart cannot fix either.
        RestartPreventExitStatus = [
          2
          78
        ];
        OOMPolicy = "stop";
        SyslogIdentifier = name;

        ProtectSystem = "strict";
        ProtectHome = "read-only";
        ReadWritePaths = [ statePath ];
        PrivateTmp = true;
        PrivateIPC = true;
        NoNewPrivileges = true;
        CapabilityBoundingSet = "";
        AmbientCapabilities = "";
        # AF_NETLINK stays: libc getifaddrs() while opening the listener.
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_NETLINK"
          "AF_UNIX"
        ];
        RestrictNamespaces = true;
        RestrictSUIDSGID = true;
        RestrictRealtime = true;
        LockPersonality = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectControlGroups = true;
        ProtectProc = "invisible";
        SystemCallArchitectures = "native";
        MemoryDenyWriteExecute = false; # HIP JITs device code at runtime
        UMask = "0077";
      };
    };
in
{
  # Each pack's own home and the cache that spills into it, all llm-owned: crucible 0.38 refuses a
  # state folder whose parent chain another user can change, which rules out /home/LLMs.
  # ReadWritePaths below also needs the state folders to exist before the /home mount.
  systemd.tmpfiles.rules = [
    "d ${settings.crucibleHomePath} 0700 llm llm - -"
    "d ${settings.crucibleStatePath} 0700 llm llm - -"
    "d ${settings.crucibleQwen4StatePath} 0700 llm llm - -"
    "d ${settings.crucibleMistralStatePath} 0700 llm llm - -"
  ];

  systemd.services.crucible = mkUnit {
    name = "crucible";
    description = "Crucible engine, Qwen3.8-Flash-Next EXL3 (${settings.llmUpstreamHost}:${toString settings.llmUpstreamPort})";
    modelPath = settings.crucibleModelPath;
    enginePath = "${pkgs.crucible}/lib/crucible/libcrucible_flashnext.so";
    servedModel = settings.crucibleServedModelName;
    statePath = settings.crucibleStatePath;
    context = settings.crucibleContext;
    # Flash-Next's draft head and predict-chain rows; Qwen4 and Mistral leave all three unset on purpose.
    extraEnvironment = {
      CRUCIBLE_DRAFT_HEAD = "q2";
      CRUCIBLE_DRAFT_CHAIN = "hc8,lead";
      CRUCIBLE_PF_LAUNCH_ROWS = "16384+128";
    };
  };

  systemd.services.crucible-qwen4 = mkUnit {
    name = "crucible-qwen4";
    description = "Crucible engine, Qwen4-35B-A3B EXL3 (${settings.llmUpstreamHost}:${toString settings.llmUpstreamPort})";
    modelPath = settings.crucibleQwen4ModelPath;
    enginePath = "${pkgs.crucible}/lib/crucible/libcrucible_qwen4.so";
    servedModel = settings.crucibleQwen4ServedModelName;
    statePath = settings.crucibleQwen4StatePath;
    context = settings.crucibleQwen4Context;
  };

  systemd.services.crucible-mistral = mkUnit {
    name = "crucible-mistral";
    description = "Crucible engine, Mistral 5 Nano (${settings.llmUpstreamHost}:${toString settings.llmUpstreamPort})";
    modelPath = settings.crucibleMistralModelPath;
    enginePath = "${pkgs.crucible}/lib/crucible/libcrucible_nemochonk.so";
    servedModel = settings.crucibleMistralServedModelName;
    statePath = settings.crucibleMistralStatePath;
    context = settings.crucibleMistralContext;
    streams = settings.crucibleMistralStreams;
    lookup = settings.crucibleMistralLookup;
    prefill = 16;
    conversationCacheMib = 12288;
    memoryHigh = "30G";
  };
}
