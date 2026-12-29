# Local LLM dependency for OmniMind 3.9 RC5

This package derives from [eastriverlee/LLM.swift](https://github.com/eastriverlee/LLM.swift/tree/1d42188d5238ce4b9d25958f5444713b83d5e045) under the MIT license. It includes the Swift runtime and its companion C++ chat wrapper. The app uses the runtime API. The source-generation macros, SwiftSyntax dependency, upstream tests and examples are omitted. The Generatable protocol is retained. The original LLM license and notices for the included llama.cpp and nlohmann/json code accompany this package.

- SPM downloads the official ggml-org/llama.cpp b11556 XCFramework and checks its SHA-256 digest. The binary and the model weights are excluded from the app source archive.
- Updated both llama_sampler_init_penalties calls for the five-argument API, enabled all vocabulary end-of-generation markers, deferred embeddings to the embedding path and guarded invalid token counts. The engine is initialized before loading weights. CPU threads are capped at four.
- GenerationLimit.swift checks only sampled tokens. Safety limits for the text path are 1,536 sampled tokens, 180 seconds checked between steps and sustained periodic repetition. A blocking native call may return after the time limit. No prompt or answer logging in the default postprocessor.
- The package requires the local path Vendor/LLM in all build configurations. Do not mix the headers or binaries from the original LLM.swift main dependency into the same app.
- Model compatibility reference: [Bonsai 2 9B GGUF](https://huggingface.co/prism-ml/Ternary-Bonsai-2-9B-gguf#use-upstream-llamacpp). The app only adds text support for Q2_0. Its image path still targets Gemma 3 4B.
