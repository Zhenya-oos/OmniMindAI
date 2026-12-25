# OmniMind AI — Update 3.6, Stage I

Stage I focuses on Chat Engine presentation: streaming cadence, scroll-follow behavior, and compact Markdown layout. The existing LaTeX renderer is intentionally unchanged because the supplied device screenshot confirms that formulas and formula-bearing tables currently render correctly.

## Changes

- Stream snapshots are coalesced at a 40 ms cadence (25 updates/second) and presented as complete provider snapshots. The previous progressively-halved tail reveal was removed; provider corrections are still accepted when the new snapshot is not a prefix of the displayed text.
- Automatic scroll-follow now pauses on any deliberate vertical user drag, rather than only one drag direction. It resumes when the user taps the jump-to-latest button or sends a new message.
- Removed the second, slower scroll throttle so the view follows the already-coalesced stream updates without an additional 140 ms delay.
- Markdown normalization repairs whitespace immediately before bold/italic closing markers, preserves inline code spans, removes noisy standalone horizontal-rule markers, and compresses excessive blank lines.
- Reduced excess vertical spacing in message text and added a modest top/bottom gap around tables.
- Left LaTeX parsing and rasterization untouched.

## Validation

- CloudSync tests: PASS
- Update 3.2 tests: PASS
- Update 3.3 tests: PASS
- Update 3.4 tests: PASS
- Update 3.5 tests: PASS
- Update 3.6 Stage I tests: PASS (13 checks)
- Swift frontend parse of changed Swift sources: PASS

A full iOS build and on-device scrolling/streaming test still require Xcode and a device or simulator. The project version remains 3.5.0/build 12 until all four Update 3.6 stages are complete.
