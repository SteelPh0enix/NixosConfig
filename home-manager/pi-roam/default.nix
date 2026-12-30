{ pkgs, ... }:
let
  piRoam = pkgs.callPackage ./package.nix { };
  mcp = pkgs.callPackage ./mcp.nix { };
  env = "${pkgs.coreutils}/bin/env";

  mcpConfig = {
    mcpServers = {
      searxng = {
        command = env;
        args = [
          "SEARXNG_SERVER_URL=https://search.steelph0enix.dev/"
          "SEARXNG_MODE=json"
          "${mcp."searxng-mcp"}/bin/searxng-mcp"
        ];
      };
      chrome = {
        command = env;
        args = [
          "CHROME_DEVTOOLS_MCP_NO_USAGE_STATISTICS=1"
          "CHROME_DEVTOOLS_MCP_NO_UPDATE_CHECKS=1"
          "${mcp."chrome-devtools-mcp"}/bin/chrome-devtools-mcp"
          "--headless"
          "--isolated"
          "--executablePath=${pkgs.ungoogled-chromium}/bin/chromium"
          "--no-usage-statistics"
          "--no-performance-crux"
        ];
      };
      pdfvision = {
        command = "${mcp.pdfvision}/bin/pdfvision";
        args = [ "mcp" ];
        # No cwd: Pi Roam starts stdio servers in its home folder.
      };
    };
  };

  mcpConfigFile = pkgs.writeText "pi-roam-mcp.json" (builtins.toJSON mcpConfig);

  # Pi Roam reads models.json from its own config folder, not ~/.pi/agent. Reuse the
  # standalone pi catalog's PC provider, but leave the framework providers alone: the
  # Pi Roam framework provider was made in the UI and importing another one would duplicate it.
  piRoamModelsFile = pkgs.writeText "pi-roam-models.json" (
    builtins.toJSON {
      providers = {
        "llama-pc" = (builtins.fromJSON (builtins.readFile ../pi/models.json)).providers."llama-pc";
      };
    }
  );
in
{
  home.packages = [
    piRoam
    mcp."searxng-mcp"
    mcp."chrome-devtools-mcp"
    mcp.pdfvision
  ];

  home.file = {
    # Global prompt for every Pi Roam session; the standalone append file also has
    # offline and codemode sections that do not belong here.
    ".config/pi/AGENTS.md".source = ./GLOBAL_SYSTEM.md;
    ".config/pi/server/default/mcp.json".source = mcpConfigFile;
    # Pi Roam's live-read provider catalog; the source remains in home-manager/pi/models.json.
    ".config/pi/server/default/models.json".source = piRoamModelsFile;
  };
}
