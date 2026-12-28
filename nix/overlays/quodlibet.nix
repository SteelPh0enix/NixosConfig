_final: prev: {
  # The -xine-full variant's pname carries the tag, but its dist metadata is plain
  # "quodlibet", so pythonMetadataCheckPhase can never find it. Tests pass; skip
  # only that check.
  quodlibet-xine-full = prev.quodlibet-xine-full.overrideAttrs (_: {
    dontCheckPythonMetadata = true;
  });
}
