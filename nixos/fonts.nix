{ pkgs, ... }:
{
  fonts = {
    enableDefaultPackages = true;
    packages = with pkgs; [
      material-design-icons

      font-awesome
      corefonts

      nerd-fonts.symbols-only
      nerd-fonts.monaspice
      nerd-fonts.fira-code
      nerd-fonts.jetbrains-mono
    ];
  };
}
