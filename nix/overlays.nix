# Overlays shared by the system (`nixpkgs.overlays`) and the flake devShell.
inputs: [
  inputs.llama-cpp.overlays.default
  (import ./overlays/llama-cpp.nix)
  (import ./overlays/crucible.nix inputs)
  # gufo ships packages, not an overlay; expose its release build as pkgs.gufo.
  (final: _prev: {
    gufo = inputs.gufo.packages.${final.system}.release;
  })
  (import ./overlays/ltrace.nix)
  (import ./overlays/pymediainfo.nix)
  (import ./overlays/python314-doc.nix)
  (import ./overlays/quodlibet.nix)
]
