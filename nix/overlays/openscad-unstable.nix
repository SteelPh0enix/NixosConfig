_final: prev: {
  # openscad-unstable's checkPhase fails at this nixpkgs pin (149/2779 tests under
  # llvmpipe), so Hydra never caches it and a from-source build dies in the test
  # phase. The binary itself is fine. Drop this once nixos-unstable passes
  # 2026-12-01 (opencsg runtime libGL fix, NixOS/nixpkgs#595136).
  openscad-unstable = prev.openscad-unstable.overrideAttrs { doCheck = false; };
}
