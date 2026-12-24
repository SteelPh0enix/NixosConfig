{
  # Digest-pinned upstream images (v1.4.1, cosign-verified against the release
  # workflow). To update: resolve the new digests, edit these two values.
  hindsightImage = "images.hindsight.ai/hindsight:1.4.1@sha256:d0d945aebef83315ed7e6347a2472849b28fb0107987dc80eef6d35dc74d3c8a";
  hindsightControlPlaneImage = "images.hindsight.ai/hindsight-control-plane:1.4.1@sha256:2916acd0ef1c4a66c5f90e7ea76427a004970a68c74f5f6cf1806b36141f3d06";

  # Fact extraction. "openai" is the OpenAI-compatible Chat Completions
  # provider against the locally hosted engines; hindsightLlmModel must equal
  # the served model name of the engine that is up, so edit it by hand when
  # the boot engine changes.
  hindsightLlmProvider = "openai";
  hindsightLlmModel = "Mistral 5 Nano";
  # The local engines run with thinking on by default; Hindsight's background
  # calls (retain extraction, consolidation) are structured tasks where the
  # thinking marathon blew the client timeout and looped retries for tens of
  # minutes per operation. Reasoning off keeps them to seconds, and the
  # raised timeout covers slow prefill on a busy engine.
  hindsightLlmReasoningEffort = "none";
  hindsightLlmTimeout = 600;

  # Changing the embedding model or provider later invalidates stored vectors
  # (dimension/model mismatch): retained memories must then be re-embedded or
  # the bank recreated. Reranker changes are safe.
  hindsightEmbeddingsProvider = "local";
  hindsightEmbeddingsLocalModel = "hindsight-ai/hs-embed-1";

  hindsightRerankerProvider = "local";
  hindsightRerankerLocalModel = "hindsight-ai/hs-rerank-1";

  # Stable across restarts; a hostname-derived id orphans claimed tasks.
  hindsightWorkerId = "hindsight-rx78fpc";
}
