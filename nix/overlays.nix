# Overlays shared by the system (`nixpkgs.overlays`) and the flake devShell.
inputs: [
  inputs.llama-cpp.overlays.default
  (import ./overlays/flashpoint.nix)
  (import ./overlays/hid-parser.nix)
  (import ./overlays/llama-cpp.nix)
  (import ./overlays/ltrace.nix)
  (import ./overlays/npm-lockfile-fix.nix)
  (import ./overlays/openscad-unstable.nix)
  (import ./overlays/pymediainfo.nix)
  (import ./overlays/quodlibet.nix)
]
