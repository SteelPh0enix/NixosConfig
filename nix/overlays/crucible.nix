# Crucible's release server and engine plugins for gfx1151. The runtime is gufo's ROCm 10.1
# package set, the one upstream checked the release engine on; taking the whole package from that
# one set keeps its glibc, libstdc++ and HIP runtime a single snapshot.
inputs: _final: prev:
let
  version = "0.51.3";
  rocm = import inputs.gufo.inputs.nixpkgs-rocm10.outPath {
    inherit (prev.stdenv.hostPlatform) system;
  };
in
{
  crucible = rocm.stdenv.mkDerivation {
    pname = "crucible";
    inherit version;

    src = rocm.fetchFromGitHub {
      owner = "jaedync";
      repo = "crucible-strix-halo";
      tag = "v${version}";
      hash = "sha256-IJy1g/056csWh4cqzpq9fQrWS9/6hd1YD3L6x0keTvA=";
    };

    # Since 0.44.21 the server, the plugins and manifest.json come as one verified archive.
    bundle = rocm.fetchurl {
      url = "https://github.com/jaedync/crucible-strix-halo/releases/download/v${version}/crucible-v${version}-linux-x86_64-gfx1151.tar.gz";
      hash = "sha256-VXig71o6/GpbYwF5YS1bLiXnF/z+VqiwpMZ7WtWbbVU=";
    };

    nativeBuildInputs = [
      rocm.makeWrapper
      rocm.autoPatchelfHook
    ];
    buildInputs = [
      rocm.rocmPackages_10.clr
      rocm.rocmPackages_10.rocm-comgr
      rocm.rocmPackages_10.rocm-runtime
      rocm.libdrm
      rocm.elfutils
      rocm.fmt
      rocm.glog
      rocm.numactl
      rocm.zstd
      rocm.zlib
      rocm.stdenv.cc.cc.lib
    ];

    dontConfigure = true;
    dontBuild = true;
    dontStrip = true;

    installPhase = ''
      runHook preInstall
      mkdir -p $out/bin $out/lib/crucible $out/share/crucible
      tar -xzf $bundle
      install -m 755 crucible $out/bin/crucible
      install -m 755 libcrucible_flashnext.so libcrucible_qwen4.so libcrucible_nemochonk.so $out/lib/crucible/
      cp VERSION $out/share/crucible/
      makeWrapper $out/bin/crucible $out/bin/crucible-server \
        --add-flags serve \
        --set-default CRUCIBLE_ROOT "$out/share/crucible" \
        --set-default CRUCIBLE_NO_UPDATE_CHECK 1
      runHook postInstall
    '';

    meta = {
      description = "LLM inference engine for gfx1151";
      homepage = "https://github.com/jaedync/crucible-strix-halo";
      license = rocm.lib.licenses.asl20;
      platforms = [ "x86_64-linux" ];
    };
  };
}
