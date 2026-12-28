# Upstream v0.1.1 still hardcodes version 0.1.0 in setup.py, so the Python metadata
# check rejects the wheel. Patch the version to match the derivation's tag.
_final: prev: {
  npm-lockfile-fix = prev.npm-lockfile-fix.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace setup.py --replace-fail 'version="0.1.0"' 'version="${old.version}"'
    '';
  });
}
