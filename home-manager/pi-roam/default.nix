{
  lib,
  pkgs,
  settings,
  ...
}:
let
  piRoam = pkgs.callPackage ./package.nix { };
  mcp = pkgs.callPackage ./mcp.nix { };
  env = "${pkgs.coreutils}/bin/env";
  piModels = builtins.fromJSON (builtins.readFile ../pi/models.json);
  frameworkModels = pkgs.writeText "pi-roam-models.json" (
    builtins.toJSON {
      providers = lib.filterAttrs (name: _: lib.hasPrefix "framework" name) piModels.providers;
    }
  );

  piConfig = pkgs.writeText "pi-roam-pi.json" (
    builtins.toJSON {
      kinds = {
        "pi.sessions.defaults".value.model = {
          provider = {
            thing = "pi.providers.compatible:framework-mistral";
          };
          model = "Mistral 5 Nano";
          thinking = "xhigh";
        };
      };
      plugins = {
        sources = [
          "git:github.com/kmlaborat/condensed-milk-pi-vcc@a60088f73fe150a5252330f395de20f72b562504"
        ];
      };
    }
  );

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
    ".config/pi/server/default/models.json".source = frameworkModels;
    ".config/pi/server/default/pi.json".source = piConfig;
  };

  home.activation.piRoamConfigTrust = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    chmod g-w "$HOME/.config"
  '';

  systemd.user.services.pi-roam = {
    Unit = {
      Description = "Pi Roam server";
    };
    Service = {
      Type = "simple";
      ExecStart = "${lib.getExe piRoam} server --host 127.0.0.1 --port ${toString settings.piRoamPort} --public-host ${settings.frameworkDomain}";
      Restart = "on-failure";
      RestartSec = 2;
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
  };
}
