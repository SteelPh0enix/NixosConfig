_final: prev: {
  # CPython's conf.py sets html_search_scorer relative to Doc/, but sphinxHook runs
  # sphinx-build from the source root and Sphinx 9.2 opens the scorer path as-is, so
  # the python314 doc build fails looking for tools/static/search_scorer.js there.
  # Copy the file to where it is looked for; drop this once sphinx resolves the
  # scorer against the configuration directory.
  python314 = prev.python314.overrideAttrs (old: {
    passthru = old.passthru // {
      doc = old.passthru.doc.overrideAttrs (_: {
        postPatch = ''
          mkdir -p tools/static
          cp Doc/tools/static/search_scorer.js tools/static/search_scorer.js
        '';
      });
    };
  });
}
