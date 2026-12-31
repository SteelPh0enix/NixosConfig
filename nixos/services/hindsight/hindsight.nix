# Hindsight agent-memory server (https://hindsight.ai/oss/) from the pinned
# upstream image, served by the `llm` account's rootless Docker daemon, like
# the llama-server-rocm unit. All tunables live in nix/settings/hindsight.nix.
{
  config,
  pkgs,
  settings,
  ...
}:
let
  llm = config.users.users.llm;
  uid = toString llm.uid;
  compose = "${./docker-compose.yml}";

  start = pkgs.writeShellScript "hindsight-up" ''
    set -euo pipefail
    # systemd reads the secrets as root; the copies land in StateDirectory, which
    # rootlesskit does not copy up.
    install -m 600 "$CREDENTIALS_DIRECTORY/llm-api-key" "$STATE_DIRECTORY/llm-api-key"
    install -m 600 "$CREDENTIALS_DIRECTORY/hindsight-api-key" "$STATE_DIRECTORY/hindsight-api-key"
    export HINDSIGHT_LLM_API_KEY="$(cat "$STATE_DIRECTORY/llm-api-key")"
    export HINDSIGHT_TENANT_API_KEY="$(cat "$STATE_DIRECTORY/hindsight-api-key")"
    # user@<uid> pulls the daemon in; wait for its socket.
    for _ in $(seq 1 60); do
      if [ -S "/run/user/${uid}/docker.sock" ]; then break; fi
      sleep 1
    done
    ${pkgs.docker}/bin/docker compose -p hindsight -f ${compose} pull
    exec ${pkgs.docker}/bin/docker compose -p hindsight -f ${compose} up --remove-orphans
  '';
in
{
  systemd.services.hindsight = {
    description = "Hindsight agent memory server (${settings.lanIp}:${toString settings.hindsightPort})";
    documentation = [ "https://hindsight.ai/oss/" ];
    wantedBy = [ "multi-user.target" ];
    after = [
      "network-online.target"
      "user@${uid}.service"
    ];
    wants = [ "network-online.target" ];
    requires = [ "user@${uid}.service" ];
    path = [ pkgs.coreutils ];

    environment = {
      DOCKER_HOST = "unix:///run/user/${uid}/docker.sock";
      XDG_RUNTIME_DIR = "/run/user/${uid}";
      HOME = llm.home;
      HINDSIGHT_IMAGE = settings.hindsightImage;
      HINDSIGHT_CONTROL_PLANE_IMAGE = settings.hindsightControlPlaneImage;
      HINDSIGHT_BIND_IP = settings.lanIp;
      HINDSIGHT_PORT = toString settings.hindsightPort;
      HINDSIGHT_UI_PORT = toString settings.hindsightUiPort;
      HINDSIGHT_LLM_PROVIDER = settings.hindsightLlmProvider;
      HINDSIGHT_LLM_MODEL = settings.hindsightLlmModel;
      HINDSIGHT_API_LLM_REASONING_EFFORT = settings.hindsightLlmReasoningEffort;
      HINDSIGHT_API_LLM_TIMEOUT = toString settings.hindsightLlmTimeout;
      # Not host-gateway: in rootless Docker that resolves to the bridge gateway
      # IP, which the host firewall refuses (the bridge is not a trusted
      # interface). The LAN IP arrives via the open llmPort rule instead.
      HINDSIGHT_LLM_BASE_URL = "http://${settings.lanIp}:${toString settings.llmPort}/v1";
      HINDSIGHT_EMBEDDINGS_PROVIDER = settings.hindsightEmbeddingsProvider;
      HINDSIGHT_EMBEDDINGS_LOCAL_MODEL = settings.hindsightEmbeddingsLocalModel;
      HINDSIGHT_RERANKER_PROVIDER = settings.hindsightRerankerProvider;
      HINDSIGHT_RERANKER_LOCAL_MODEL = settings.hindsightRerankerLocalModel;
      HINDSIGHT_API_WORKER_ID = settings.hindsightWorkerId;
      HINDSIGHT_API_TENANT_EXTENSION = "hindsight_api.extensions.builtin.tenant:ApiKeyTenantExtension";
    };

    serviceConfig = {
      ExecStart = start;
      # 75s matches stop_grace_period in the compose file: the worker needs up to
      # 60s to hand claimed tasks back before the container is SIGKILLed.
      ExecStop = "${pkgs.docker}/bin/docker compose -p hindsight -f ${compose} down --remove-orphans --timeout 75";
      LoadCredential = [
        "llm-api-key:${settings.llmApiKeysDir}/hindsight"
        "hindsight-api-key:${settings.hindsightApiKeyFile}"
      ];
      StateDirectory = "hindsight";
      StateDirectoryMode = "0700";
      User = llm.name;
      Group = "llm";
      Restart = "on-failure";
      RestartSec = 10;
      TimeoutStopSec = 120;
    };
  };
}
