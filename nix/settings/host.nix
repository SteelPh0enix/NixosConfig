rec {
  lanPrefix = "192.168.0.";
  lanIp = "${lanPrefix}185";
  lanSubnet = "${lanPrefix}0/24";

  searchDomain = "search.framework";
  frameworkDomain = "steelph0enix.framework";
  forgejoDomain = frameworkDomain;
  publicDomain = "steelph0enix.dev";
  clankerHost = "clanker.${publicDomain}";
  searchHost = "search.${publicDomain}";

  workgroup = "WORKGROUP";
  enableRdp = false;

  # Services bind every interface; the firewall decides who gets in.
  llmHost = "0.0.0.0";
  llmUpstreamHost = "127.0.0.1";

  # Host-facing ports chosen by this config. Standard ports (53, 139, 445) and
  # module-fixed ports (Jellyfin 8096/8920, wsdd 5357/3702) stay with their modules.
  llmPort = 51536;
  piRoamPort = 8799;
  llamaLogsPort = 51580;
  hindsightPort = 51581;
  hindsightUiPort = 51582;
  # Loopback-only port that llm-gateway proxies llmPort to; never opened in the firewall.
  llmUpstreamPort = 51537;
  forgejoPort = 6969;
  sshPort = 22137;
  adguardUiPort = 8123;
  searxngPort = 7777;
  coveragePort = 6970;
  docsPort = 6971;
  qbittorrentWebPort = 8888;
  jackettPort = 8889;
  flaresolverrPort = 8890;
  xrdpPort = 3389;
  tailscalePort = 41641;
}
