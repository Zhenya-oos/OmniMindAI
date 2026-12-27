# Update 3.9 RC2 — Performance & Stability

Version 3.9.0, build 17. Based on build 16 (3.9), not a rollback to 3.8.

## Diagnosed bottleneck

In build 16, `chatTextModels` filtered `loadedChatModels` and, for every OpenRouter model, called `councilTextModels`. The latter rebuilt and filtered the merged catalog and performed linear membership checks again. It was effectively cubic in the number of OpenRouter routes in the worst case, on `AppViewModel`'s MainActor. Model-picker rendering and cloud sends called the expensive property more than once. Settings also constructed three large nested menus and repeated branding/regex computations. This establishes a concrete CPU bottleneck; it does not establish that it was the sole source of all device-wide delays.

## Changes

- `ChatCatalogSnapshot` constructs the loaded, eligible chat, and eligible council lists in one bounded linear pass, with Set membership. The cache is lazy and invalidated only by changes to source lists, connection-key presence or the OpenRouter paid-chat permission. Multiple changes before the next read coalesce. No stale list is retained after a relevant setting changes.
- Model grouping is cached by tier and council eligibility; formatted model names use a bounded, memory-pressure-evictable NSCache. Chat picker search filters existing groups rather than reclassifying the entire catalog. Local files are only enumerated when the local tab is used.
- Settings chat/council model selection now opens a two-level manufacturer/model sheet on demand with lazy List rows, instead of prebuilding hundreds of native menu entries for each role. Manual IDs remain available. Image model picker remains unchanged in behavior.
- OpenRouter catalog network parsing/filtering no longer runs in the service's MainActor-isolated method. Initial automatic refresh uses a utility-priority task and yields before starting. The 10-minute route freshness check and paid-route protection are unchanged.
- The user message and sending state are set before yielding to the UI executor. Image context extraction examines only the recent bounded window that the intent policy actually uses. Natural-language image routing, /image, search and Markdown fixes are retained. The yield is not a guarantee of a rendered frame or instantaneous provider response.
- No new feature, payment policy, storage migration or change to API keys. Video remains disabled. No guest-mode, subscription or memory 2.0 work.
- Both CI configurations now execute Update39 and Update39RC2 regression tests as well as previous portable suites. Version/build values updated consistently in both workflows, project.yml and Info.plist. Use the existing update-3.9 branch.

## Validation performed in Linux/Swift

- Update32: 13; Update33: 25; Update34: 15; Update35: 23; Update36: 49; Update36RC2: 56; Update38: 60 policy + 11 static checks; Update39: 36. All passed (288 checks total).
- CloudSync portable test passed (>32 MB binary objects, pagination, migration, retry, redundant write avoidance, two-device delta and tombstones).
- RC2: 16 combinations of API availability and billing permission, legacy parity and membership, 270-route synthetic benchmark, cache invalidation/coalescing, route removal and 10,000 cached reads without a rebuild. 10,038 assertions passed, including repeated-read assertions. Static integration checks passed.
- Synthetic 270-route catalog on the Linux test runner, optimized Swift: old algorithm 1034.754 ms, new cold snapshot 3.446 ms, 10,000 cache reads together 1.080 ms. These are isolated catalog measurements, not iPhone startup times or FPS. Timing varies by environment.
- Swift syntax parse of all app Swift source passed. YAML and plist parsing passed.

## Device acceptance still required

Xcode/SwiftUI type checking, actual compilation, iOS launch time, main-thread profiling and on-device interaction latency have NOT been measured here. No live provider calls or paid generation were made. Run on the same iPhone/account/settings as build 16, without clearing app data: measure cold launch, navigate chat/settings/model selector before any network request, scroll and type, send a plain greeting with search disabled, check vendor counts/selection and role pickers, then verify web search and natural-language image generation. If stalls remain, profile Time Profiler / Hangs on the actual device; consider storage/cloud-sync and SwiftUI view invalidations separately. Do not treat Linux benchmark as a guarantee of UI performance.
