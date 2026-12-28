# OmniMind AI 3.9 RC4 — build 19

Base: the user's confirmed working archive `OmniMindAI-update-3.9-RC3.zip` (build 18). No changes to guest mode, subscriptions, adaptive memory, account schema or disabled video generation.

## Changes

- **AnyModel vision:** removed the name-based gate and the old candidate allowlist. Read `capabilities.input_modalities` / `architecture.input_modalities`, with `imageToText` as an explicit vision kind. A current attached image is sent to the selected chat endpoint, even if metadata is absent or says text-only; the gateway validates actual support. The existing bounded base64 budget and supported MIME types remain. Older images are included on known visual routes or for an explicit visual request when capability is unknown. No silent model replacement.
- **Document commands:** added the missing Russian “перенеси/перенести” and related conversion verbs. Explicit export of the preceding answer invokes the existing local document exporter before web search or LLM generation, preserving the original answer rather than asking a model to rewrite it. New document requests retain the existing Markdown/tool path for DOCX, XLSX, PPTX and PDF. This is a shared app-side command path, not a general arbitrary function-calling protocol for every model. Export preserves formula text as LaTeX; native Word equation objects are not implemented. Existing exporter layout limitations remain.
- **Actual image editing:** resolve a reference from current attachments or the ordered assistant image history (first/second/third/etc. and last); pass its original data URL to AnyModel `POST /v1/images/edits` as `images: [{image_url}]`. Explicit edits go to the selected permitted image route once, not to the conversational model. If the route refuses reference images, show an error; no unapproved paid model switching or automatic second generation. A fresh variation such as “show it from the night side” keeps the previous generation path. No guarantee of pixel-perfect preservation. A full multi-step semantic tool dispatcher and generalized recovery of failed paid jobs are outside this build.
- **Catalog and council:** provider and tariff filters in settings pickers and chat; rows identify actual gateway, exact raw route, available vision metadata and tariff. OpenRouter rates shown per million input/output tokens when known; AnyModel displays input/output coefficients. Google direct routes can now be selected in all council roles when configured; Google's unknown actual account tariff is not labeled free. Canonicalize Moonshot AI, Reka AI, ByteDance, IBM Granite, Cognitive Computations, MiniMax. Existing brand assets retained, generic icon fallback remains for brands without bundled assets.
- **Media Studio:** common six aspect ratios and common quality controls for dynamically discovered and legacy AnyModel image models. Use the provider's published quality ladder when present. Request the chosen size/quality; show a price estimate in AnyModel balance tokens when all required scale factors are available. No invented price for unknown sizes or resolution tiers. Availability and actual output dimensions are provider-dependent. No automatic retry with changed settings. `n=1`; video remains disabled.
- **Search:** distinguish community/forum pages from primary-source candidates; no first-party ranking bonus for forum posts; lower forum rank, retry when primary evidence is absent/stale, include source-type caveats in context and require actual evidence for stable release claims. This is an improvement to retrieval and model instructions, not independent fact verification of every claim. Preserve RC3's bounded search retry budget.
- **Markdown:** restore missing separator spaces at attributed-text run boundaries only when source markup indicates a separator. Added dash boundary normalization and a test simulating a parser dropping whitespace while preserving link attributes. Existing code/LaTeX rendering path kept. SwiftUI visual appearance must be checked on iPhone.
- **Performance:** retained RC2 cached snapshots and groups, lazy settings picker and async API/document work. Settings filters recalculate on explicit filter/search/catalog change. No extra paid requests for local exports. Existing paid permission toggles and route verification retained.

## Documentation checked (2026-12-28)

- https://anymodel.org/api-docs.md — `GET /v1/models`, `capabilities.input_modalities`, `architecture.input_modalities`, `billing.scales`, `GET /v1/models/info`, `POST /v1/images/generations`, `POST /v1/images/edits` JSON reference format. The docs explicitly qualify image size/quality and reference support by route. No authorized API calls or paid generation performed in this environment.

## Verification

All eleven `Tests/*/run.sh` suites passed in Linux Swift, including the new RC4 suite (41 executable fixture checks and 16 static integration checks). Legacy tests for the intentionally changed fixed vision allowlist, common FLUX settings and build number were updated to reflect the new behavior. RC2 synthetic 270-route benchmark: old algorithm 1422.264 ms; cold snapshot 5.410 ms; 10,000 cache reads 1.281 ms. Not a real device measurement. Swift parser (`swiftc -frontend -parse`) passed for all app Swift source files. Xcode/iOS SDK compilation, live AnyModel/Tavily requests, device FPS, actual edits and native document generation remain unverified here. Test mocks and syntax checks do not substitute for an iOS build.

## Device acceptance checklist

1. Cold launch and scrolling versus RC3; send a simple text request.
2. Refresh model catalog, choose Astra, send a screenshot; then choose another newly discovered visual route.
3. Ask to transfer the previous answer to Word; open attachment. Check Excel, PowerPoint, PDF, long LaTeX-rich response.
4. Generate Earth, ask for night side, then edit first version with Moon. Verify correct original reference, and if Fibo refuses edits select a supported route explicitly; verify no second automatic charge.
5. Seedream 4.5: choose 9:16/high, inspect request outcome and billing. Repeat with another compatible model if needed, not as an automatic retry.
6. In council select by provider and tariff and verify actual route in API journal. Check Google direct selection as well as AnyModel/OpenRouter.
7. Check DESI, latest stable OS, official follow-up, and community-vs-official attribution. Check bold spaces in streaming and final text.
8. Check existing login/sync, local model, Live, file attachments and disabled video.
