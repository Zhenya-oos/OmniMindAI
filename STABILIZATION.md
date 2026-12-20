# Stabilization pass 1

- Fixed malformed Markdown URLs in Tavily and Hugging Face catalog/download endpoints.
- Tavily uses bearer authentication, trimmed keys, visible failure messages in all three modes, and consistent search depth.
- Live audio: track installed tap and recognition generation, validate input format, prefer on-device speech recognition where supported, surface errors, ignore stale speech callbacks, prevent reopening microphone after closing overlay.
- Local model: fix autoload ordering, guard concurrent model loads, lower Ministral sampling and simplify system prompt. GGUF template/tokenizer compatibility remains unverified; no engine replacement.
- UI: shorten model labels without changing API identifiers, collapse manual IDs in settings, remove redundant home subtitle and high-frequency voice observation from root chat view. Provider icons remain SF Symbols, not official logos. Settings remain a form, not a complete redesign.
- Serialize conversation writes to avoid older snapshots overwriting newer ones.

Validation: Swift frontend syntax parsing on Linux. No iOS SDK, Xcode, real device, API credentials or GGUF weights were available; no type-check/build/runtime or performance guarantee. Run Codemagic and test all three search modes, Live permissions/close/reopen, TTS, local cold start and multi-turn, settings persistence and chat history. Original source archive remains unchanged.

# Pass 2
- Settings hub with five separate native navigation pages, preserved controls, shorter labels and explicit key fields.
- Unified local model display names, provider-colored symbolic icons in cloud selector, full lazy cloud list instead of first eight.
- Google catalog pagination, deduplication and no invented fallback results on successful empty catalog.
- Keychain update rather than delete/reinsert; unchanged keys skipped. Stale OpenRouter verification success ignored.
- Provider marks are SF Symbols, not official logos. No new dependencies. Existing Russian-first localization remains incomplete.
- Validation: Swift frontend parse only; iOS type checking, rendering, network, audio and device tests remain outstanding.
