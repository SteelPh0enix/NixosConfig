# Crucible's release server and engine plugins for gfx1151. The runtime is gufo's ROCm 10.1
# package set, the one upstream checked the release engine on; taking the whole package from that
# one set keeps its glibc, libstdc++ and HIP runtime a single snapshot.
inputs: _final: prev:
let
  version = "0.44.0";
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
      hash = "sha256-YVLBskWzov8HvENEsFtyeES4Z2PutOzcK8NfBP5eOgU=";
    };

    server = rocm.fetchurl {
      url = "https://github.com/jaedync/crucible-strix-halo/releases/download/v${version}/crucible-v${version}-linux-x86_64.gz";
      hash = "sha256-yoPE8OusPu6YI1jWKYSxfUalPR24JaIhZXzdSOqkNkE=";
    };

    flashnextPlugin = rocm.fetchurl {
      url = "https://github.com/jaedync/crucible-strix-halo/releases/download/v${version}/libcrucible_flashnext-v${version}-gfx1151-rocm7.2-linux-x86_64.so.gz";
      hash = "sha256-j0YD4wbu+O4POMsYWfcrE7i9G7ssE52VREART9kB1rE=";
    };

    qwen4Plugin = rocm.fetchurl {
      url = "https://github.com/jaedync/crucible-strix-halo/releases/download/v${version}/libcrucible_qwen4-v${version}-gfx1151-rocm7.2-linux-x86_64.so.gz";
      hash = "sha256-/SqUgp4Yn34+f/nFhz3U1VTyuJlYtv36VBK7hX8dRq4=";
    };

    nativeBuildInputs = [
      rocm.gzip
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
      gzip -dc $server > $out/bin/crucible
      chmod 755 $out/bin/crucible
      gzip -dc $flashnextPlugin > $out/lib/crucible/libcrucible_flashnext.so
      gzip -dc $qwen4Plugin > $out/lib/crucible/libcrucible_qwen4.so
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
