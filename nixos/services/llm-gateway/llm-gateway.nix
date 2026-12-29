{ pkgs, settings, ... }:
{
  systemd.services.llm-gateway = {
    description = "LLM API gateway (${settings.llmHost}:${toString settings.llmPort} -> ${settings.llmUpstreamHost}:${toString settings.llmUpstreamPort})";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      ExecStart = "${
        pkgs.python3.withPackages (ps: [ ps.aiohttp ])
      }/bin/python ${./gateway.py} --listen-host ${settings.llmHost} --listen-port ${toString settings.llmPort} --upstream-host ${settings.llmUpstreamHost} --upstream-port ${toString settings.llmUpstreamPort}";
      LoadCredential = [
        "keys:${settings.llmApiKeysDir}"
        "engine-key:${settings.llmApiKeyFile}"
      ];

      DynamicUser = true;
      Restart = "on-failure";
      RestartSec = 5;
      RestartPreventExitStatus = [ 78 ];

      ProtectSystem = "strict";
      ProtectHome = "read-only";
      PrivateTmp = true;
      PrivateIPC = true;
      NoNewPrivileges = true;
      CapabilityBoundingSet = "";
      AmbientCapabilities = "";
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
      MemoryDenyWriteExecute = true;
      UMask = "0077";
    };
  };
}
