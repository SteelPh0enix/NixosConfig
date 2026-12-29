{
  autoPatchelfHook,
  fetchurl,
  lib,
  stdenv,
}:
let
  build = "202612251826";

  buildTarball = fetchurl {
    url = "https://dl.earendil.com/pi-roam/stable/files/pi-roam-202612251826.tar.gz";
    hash = "sha256-tpoNGNhXdlMx3YtADPGiAruUoZi/QPevSfEzmAGEbQk=";
  };

  nodeTarball = fetchurl {
    url = "https://dl.earendil.com/pi-roam/stable/files/node-v26.15.1-esbuild-0.28.2-linux-x64-atomic-5d56a4356945d72d0279f4c3.tar.gz";
    hash = "sha256-XVakNWlF1y0CefTDY5EDo5PdfRl1C92wAzI54ppUyL8=";
  };

  piEnvTarball = fetchurl {
    url = "https://dl.earendil.com/pi-roam/stable/files/pi-env-1.12.0-build.202612251826-linux-x64.tar.gz";
    hash = "sha256-UJDtl3qz8ZBIpnVF7awYi1dK8/dNPi0D7uAsHkX6lx0=";
  };
in
stdenv.mkDerivation {
  pname = "pi-roam";
  version = build;

  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [ stdenv.cc.cc.lib ];

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/node $out/pi-env
    tar -xzf ${buildTarball} -C $out
    tar -xzf ${nodeTarball} -C $out/node
    tar -xzf ${piEnvTarball} -C $out/pi-env
    runHook postInstall
  '';

  meta = {
    description = "Pi Roam: shared space to craft software with agents";
    homepage = "https://pi.dev/roam";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
    mainProgram = "pi-roam";
  };
}
