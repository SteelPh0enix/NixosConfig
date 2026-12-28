# hid-parser's pyproject requires flit_core<4, but nixpkgs builds it with flit-core 4,
# so the wheel build fails the dependency check. Use the flit-core 3 still packaged.
_final: prev: {
  python3Packages = prev.python3Packages.overrideScope (
    _pyFinal: pyPrev: {
      hid-parser = pyPrev.hid-parser.override { flit-core = pyPrev.flit-core_3; };
    }
  );
}
