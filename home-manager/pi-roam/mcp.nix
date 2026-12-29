{
  lib,
  buildNpmPackage,
  fetchurl,
}:
let
  # The published packages already contain their JavaScript. Use runtime-only
  # manifests and lockfiles so npm does not try to rebuild them from source.
  mkPackage =
    {
      pname,
      version,
      srcHash,
      npmDepsHash ? lib.fakeHash,
      forceEmptyCache ? false,
    }:
    buildNpmPackage {
      inherit
        pname
        version
        npmDepsHash
        forceEmptyCache
        ;

      src = fetchurl {
        url = "https://registry.npmjs.org/${pname}/-/${pname}-${version}.tgz";
        hash = srcHash;
      };

      postPatch = ''
        cp ${./mcp}/${pname}/package.json package.json
        cp ${./mcp}/${pname}/package-lock.json package-lock.json
      '';

      dontNpmBuild = true;
      npmRebuildFlags = [ "--ignore-scripts" ];
      # Dependency-free packages still need this directory for npm's install hook.
      preInstall = "mkdir -p node_modules";

      meta = {
        mainProgram = pname;
        platforms = [ "x86_64-linux" ];
      };
    };
in
{
  searxng-mcp = mkPackage {
    pname = "searxng-mcp";
    version = "1.1.0";
    srcHash = "sha512-RGA4GlZmVy+oQ2eY2fq2sjMnnlOKxz5P1czlv9JmoDIQez+GHy3Y2L3aLIbQG5DfDIxt/NQ8w+XezHmRnITyLQ==";
    npmDepsHash = "sha256-8otDrfN45GoQtJ/DL8ifp91g++VACmCM5Xoj9PZfxyk=";
  };

  chrome-devtools-mcp = mkPackage {
    pname = "chrome-devtools-mcp";
    version = "1.17.0";
    srcHash = "sha512-ak40ip3Q5hp9U45Dta4nKM1rmG1PhKO66JoQvR1jCdfqK8m/HWPxEhXC9LZT4VVenAUkNjkfnYCjrisX53rHPg==";
    npmDepsHash = "sha256-Wew0NyLm8zTYNmbFmWwngXLumoKzbmZwEZiXKknVpJ0=";
    forceEmptyCache = true;
  };

  pdfvision = mkPackage {
    pname = "pdfvision";
    version = "0.19.0";
    srcHash = "sha512-dkRzlDUfbcSEA1CdKiUeiZLjYMKMkUBEwSsZCJtyrhvCJcHZqasmUFmvGkxfebgk9jyO88wVA5WvbOfO+I8Sfw==";
    npmDepsHash = "sha256-yELo0632l92hR0BGUYcA3p2CkS8JMN1/5OQGtMU5v+k=";
  };
}
