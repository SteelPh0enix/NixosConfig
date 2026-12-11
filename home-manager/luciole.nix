{ luciole, ... }:
{
  # gvfs is already enabled system-wide (nixos/services.nix), which trash and network
  # locations need.
  imports = [ luciole.homeModules.default ];

  programs.luciole.enable = true;
}
