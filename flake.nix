{
  description = "My NixOS configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager.url = "github:nix-community/home-manager/master";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    nix-index-database.url = "github:nix-community/nix-index-database";
    nix-index-database.inputs.nixpkgs.follows = "nixpkgs";

    ucodenix = {
      url = "github:e-tho/ucodenix";
    };

    # Deliberately unpinned: the working tree *is* the input. Literal path, and kept in sync with
    # settings.llamaCppPath, because flake input URLs are read syntactically.
    llama-cpp.url = "path:/home/steelph0enix/llama.cpp";

    nixvim = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    pi.url = "github:earendil-works/pi/stable";
    # Luciole, the Noctalia project's native Wayland file manager; not in nixpkgs. Pinned to a
    # release tag like omp, and deliberately no nixpkgs.follows: the noctalia cachix cache is
    # keyed to luciole's own nixpkgs pin, so following ours would make every build a cache miss.
    luciole.url = "github:noctalia-dev/luciole/v1.1.0";

    # oh-my-pi (`omp`), a pi fork, installed beside pi. Do not make its nixpkgs follow ours: it
    # builds against its own bun2nix/rust pin. Its rust-overlay lock trails the nightly its
    # `rust-toolchain.toml` names, so the revision is pinned too (2026-11-08) - bump it when that
    # nightly moves. No binary cache and main moves daily, so the input is pinned to a release tag
    # and `omp-update` moves it together with that rust-overlay revision.
    omp = {
      url = "github:can1357/oh-my-pi/v19.8.16";
      inputs.rust-overlay = {
        url = "github:oxalica/rust-overlay/4740c1e9f7ac4f135d7944780e1e891f5605a9cd";
        inputs.nixpkgs.follows = "omp/nixpkgs";
      };
    };

    berkeleyMono = {
      url = "path:/home/steelph0enix/nixos-nonfree/berkeley-mono";
      flake = false;
    };

    # Disco Elysium skills pack for omp and pi, pulled from GitHub: a git submodule would be an
    # empty dir in this flake's own store source. Source-only input (the repo has no
    # flake.nix); consumed as ${disco-elysium-skills}/{skills,.pi,.omp} in home-manager/{omp,pi}.
    disco-elysium-skills = {
      url = "github:SteelPh0enix/DiscoElysiumSkills";
      flake = false;
    };
  };

  outputs =
    {
      nixpkgs,
      home-manager,
      nix-index-database,
      ...
    }@inputs:
    let
      settings = import ./nix/settings.nix;
      inherit (settings) hostId;
    in
    {
      nixosConfigurations = {
        ${hostId} = nixpkgs.lib.nixosSystem {
          specialArgs = {
            inherit
              inputs
              settings
              ;
          };
          modules = [
            ./nixos/configuration.nix
            nix-index-database.nixosModules.nix-index
            home-manager.nixosModules.home-manager
            (
              { pkgs, ... }:
              {
                home-manager.backupCommand = "${pkgs.writeShellScript "home-manager-backup" ''
                  exec ${pkgs.coreutils}/bin/mv -- "$1" "$1.hmgr.backup.$(${pkgs.coreutils}/bin/date +%Y-%m-%d_%H-%M-%S)"
                ''}";
                home-manager.useGlobalPkgs = true;
                home-manager.useUserPackages = true;
                home-manager.extraSpecialArgs = inputs // {
                  inherit settings;
                };
                home-manager.users.${settings.userName} = import ./home-manager/home.nix;
              }
            )
          ];
        };
      };

      devShells.x86_64-linux.default =
        let
          pkgs = import nixpkgs {
            system = "x86_64-linux";
            config = import ./nix/nixpkgs-config.nix;
            overlays = import ./nix/overlays.nix inputs;
          };
        in
        pkgs.mkShellNoCC {
          packages = import ./nix/dev-tools.nix pkgs ++ [
            pkgs.nixd
            pkgs.nix-index
            pkgs.shellcheck
            pkgs.shfmt
            pkgs.statix
            pkgs.deadnix
          ];
        };
    };
}
