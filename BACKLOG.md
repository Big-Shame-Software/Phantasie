# Phantasie backlog

Format statusque-backlog/1. Facts only, no ranking.

## [task] rel-identity: Identity settings are the BSS ones {status: done, closed: 2026-11-26, area: Release, tags: release}
Bundle IDs io.github.big-shame-software.<App>, empty DEVELOPMENT_TEAM, ad hoc signing, N©! copyright line, Unlicense LICENSE. Not copied from a private project.
Source: bss-release SKILL.md §A

## [task] rel-repo: Repo uses the bot identity and pre-push hook {status: done, closed: 2026-11-26, area: Release, tags: release}
Repo-local user.name, user.email, commit.gpgsign=false; bss-check.sh --install-hook done.
Source: bss-release SKILL.md §A

## [task] rel-sanitize: Source, fixtures, comments and sample data sanitized {status: done, closed: 2026-11-26, area: Release, tags: release}
No personal names, paths, real data or private notes (Spikes/, notes, PROJECT_STATUS). Sample data only.
Source: bss-release SKILL.md §B.2

## [task] rel-backlog: Backlog is clear for release {status: done, closed: 2026-11-26, area: Release, tags: release}
No open blocker or major bug; every UNVERIFIED item verified, failed, or open with a reason; no untracked or stale code markers; private backlog and .statusque are not in the repo.
Source: StatusQué docs/BACKLOG-FORMAT.md

## [task] rel-brand: Brand checklist passed {status: done, closed: 2026-11-26, area: Release, tags: release}
Shelf confirmed and registered, icon, About window with the N©! line, empty states, bss-brand §12.
Icon variants were added; see icon-variants.
Source: bss-brand

## [task] rel-version: Version bumped and changelog written {status: done, closed: 2026-11-26, area: Release, tags: release}
MARKETING_VERSION and build number, CHANGELOG.md entry, no Unreleased section left behind.
Source: bss-version

## [task] rel-tests: Tests pass in Debug {status: done, closed: 2026-11-26, area: Release, tags: release}
All unit tests green, no new warnings.
Source: bss-release SKILL.md §B.5

## [task] rel-build: Release build from a neutral path {status: done, closed: 2026-11-26, area: Release, tags: release}
Built under /Users/Shared/bss-release, ad hoc signed, coverage off; bss-check.sh --app on the .app is clean (no username in the binary).
Source: bss-release SKILL.md §B.5

## [task] rel-screens: Screenshots taken with shot.sh {status: done, closed: 2026-11-26, area: Release, tags: release}
Window only, sample data, ICC profile stripped from all art.
0.1.0 shows the empty window, captured by window id; no sample data is on screen.
Source: bss-release SKILL.md §B.6

## [task] rel-readme: README written in the standard order {status: done, closed: 2026-11-26, area: Release, tags: release}
Source only, requirements, what it doesn't do yet, how to help (issues only), credits and AI disclosure, versioning line, N©! footer. No invented facts; no [TODO: confirm] left.
Source: bss-release SKILL.md §B.7

## [task] rel-commit: One bot commit in UTC {status: done, closed: 2026-11-26, area: Release, tags: release}
TZ=UTC git commit. Lightweight tag vX.Y.Z only.
Source: bss-release SKILL.md §B.8

## [task] rel-gate: bss-check.sh --push is clean {status: done, closed: 2026-11-26, area: Release, tags: release}
The identity gate passes with no findings (source, settings, git, built app).
Source: bss-release SKILL.md §B.9

## [task] rel-push: Owner approved the push; gh user is big-shame-bot {status: done, closed: 2026-11-26, area: Release, tags: release}
Public action: ask first.
Source: bss-release SKILL.md §B.10

## [task] rel-org: Org profile updated if the app list changed {status: done, closed: 2026-11-26, area: Release, tags: release}
BigShame/org-profile, gated too.
Source: bss-release SKILL.md §B.11

## [task] icon-variants: Dark and tinted app icon variants {status: done, closed: 2026-11-26, area: brand}
The icon is a single .icns.
Source: CHANGELOG.md § Known issues

## [task] test-deprecations: Move test decoding off deprecated AVAssetReader calls {status: done, closed: 2026-11-26, area: tests}
startReading, copyNextSampleBuffer and add(_:) warn on macOS 27.
Source: swift build output

## [task] aac-settings: Explicit AAC bitrate and sample rate {area: export}
The soundtrack uses Apple's M4A preset.
Source: Documentation/ARCHITECTURE.md

## [task] full-validation: Full decode, timestamp, audio and colour validation of output {area: export}
Validation reads track metadata only.
Source: Documentation/ARCHITECTURE.md

## [task] unverified-long-song: Measure memory and performance on long recordings {area: export, tags: unverified}
Open for 0.1.0: stated as a known issue.
Unverified: needs timed full-length runs with memory measurement; stated as a known issue.
Source: Documentation/VERIFICATION.md

## [task] unverified-interface: Check field entry, sheet sizing, light mode and the quit prompt by hand {area: app, tags: unverified}
The quit prompt is new in 0.1.0 and has no automated test.
Unverified: needs a person driving the interface; only the main and About windows were looked at.
Source: Documentation/VERIFICATION.md

## [task] unverified-quality: Judge sync, colour and artistic quality over complete recordings {area: art, tags: unverified}
Open for 0.1.0: stated as a known issue.
Unverified: needs a person watching and listening to complete videos.
Source: Documentation/VERIFICATION.md

## [task] unverified-qr-phone: Scan the QR code from a screen with a phone {area: export, tags: unverified}
Unverified: needs a phone and a person; decoding was checked in software only.
Source: Documentation/VERIFICATION.md

## [idea] batch-shortcuts: Batch export and Shortcuts {area: app}
Source: README.md § What it doesn't do yet

## [idea] artwork-preview: Preview the artwork before export {area: app}
Source: README.md § What it doesn't do yet
