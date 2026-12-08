# FileTriage for macOS

A native SwiftUI app that turns a messy local folder into a reviewable plan, then records each approved move and offers conditional recovery. Everything runs locally. No account, server, external packages, or API keys are needed by the app.

## Run on a Mac

1. Use macOS 14 or later and Xcode with a macOS 14+ SDK (Xcode 15 or later).
2. Open `FileTriage.xcodeproj`, select the **FileTriage** scheme and **My Mac**.
3. Select your signing team under **Signing & Capabilities**, then run with **⌘R**.
4. Click **Try with sample files**. The app creates a fresh disposable inbox with 20 documents and one image, then previews the document moves.
5. Review the proposed paths, edit a destination in the right pane, and uncheck any files you want to keep in place.
6. Click **Review & organize**, confirm the batch, and use **History → Review recovery** to return eligible files to their original locations.

The checked-in project is self-contained. It does not require XcodeGen, CocoaPods, or a project generation step. The application icon is included.

For a quick unsandboxed developer launch, `swift run FileTriage` also uses the same sources. This is not a substitute for testing the signed, sandboxed app bundle.

## Verify

From this `macOS` directory on a Mac:

```sh
bash Scripts/verify.sh
```

This runs the Swift package XCTest suite and builds the unsigned Xcode app. The tests live in the Swift package; the app's Xcode scheme is for building and running the UI.

Individual commands:

```sh
swift test
xcodebuild -project FileTriage.xcodeproj -scheme FileTriage \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO build
```

An optional 10,000-file benchmark prints scan duration and OS/CPU information. Record the Mac model and peak memory separately with Instruments or `/usr/bin/time -l`:

```sh
FILETRIAGE_BENCHMARK=1 /usr/bin/time -l swift test \
  --filter FileTriageCoreTests.testOptionalTenThousandFileBenchmark
```

Portable source checks can run on Windows:

```sh
python Scripts/check_sources.py
```

This validates project references, plists, scheme XML, and Swift grammar if `tree-sitter` and `tree-sitter-swift` are installed. It does **not** type-check Swift, execute the app, or run XCTest. See `IMPLEMENTATION.md` for the actual validation status.

## Live demo video workflow

The manual GitHub Actions workflow **Generate macOS live demo video** runs on a GitHub-hosted macOS 27 virtual machine by default, builds an unsigned Debug app, launches it, drives visible SwiftUI controls, records the screen, converts it to H.264 MP4, and uploads the MP4, MOV, screenshots, and environment manifest as artifacts. Run it from **Actions → Generate macOS live demo video → Run workflow** with a duration between 30 and 180 seconds; 80 seconds is the default.

The scripted flow attempts sample creation, plan review, move confirmation, History, recovery, and the Pro offer. It uses synthetic files only. Inspect every checkpoint and the MP4 before using them. The workflow fails if the automation errors, but it is not physical-Mac QA and it does not demonstrate a successful purchase.

Apple specifically requested a recording from a physical Mac for this review. A GitHub-hosted virtual machine does not satisfy that request. Send this recording only with an accurate explanation of its origin and ask App Review whether they will accept it, or arrange access to a physical Mac for the requested recording. The signed app is built separately by `.github/workflows/mac-app-store.yml`.

## Included

- Three-pane native workspace, light/dark appearance, resizable columns, keyboard selection, and labeled controls.
- Persistent source/destination folder bookmarks with explicit permission restoration.
- Cancellable recursive metadata scans with scope exclusions and per-file notices.
- Documents by type, screenshot filenames by UTC modification month, and project filename keywords.
- Exact rule explanations; editable relative paths and names; per-file inclusion; collision checks.
- Same-volume, exclusive rename operations with an SQLite write-ahead journal and state transition events.
- SHA-256 content verification for moves and recovery; no automatic overwrite or deletion path.
- Persistent searchable/filterable history, recovery conflict previews, and interrupted-operation reconciliation.
- Quick Look, generated sample files, fixture-backed safety tests, and a one-time StoreKit 2 Pro unlock for CSV exports.

## Scope

Select ordinary local folders on the same volume. The filesystem must support exclusive renaming. The app excludes symlinks, aliases, packages, hidden files, hard-linked files, locked files, and cloud placeholders it can identify. Nested destination folders are skipped during scanning. Destination directories may be created; undo leaves empty directories in place.

Only files with a matching template become proposals. Screenshots use filename patterns, not image recognition. Project keywords are comma-separated and matched in order against filenames. Package-based documents, including some Pages/Numbers/Keynote documents, are excluded.

Recovery is conditional: the moved file must still have its recorded identity, size, modification timestamp, and content digest, and the original path must be empty. Recovery is not a backup. Files changed outside FileTriage are preserved and reported for review.

OCR, background schedules, saved custom rules, duplicate grouping, Finder extensions, analytics, and alternative distribution are not part of this build. The core scanning, planning, organizing, and conditional recovery features are available without a purchase. A verified, restorable, one-time **FileTriage Pro** purchase unlocks CSV export of plans and filtered history.

## FileTriage Pro

FileTriage Pro is a non-consumable Mac App Store purchase. The app verifies the transaction with StoreKit 2 before enabling CSV export; no account, license key, or external checkout is required. Select **FileTriage Pro** from the toolbar or app menu to purchase or restore a previous purchase. The local `Configuration/FileTriage.storekit` fixture is only for Xcode testing; create the matching `com.filetriage.app.pro.unlock` non-consumable product in App Store Connect before release.

## Sample fixtures and project maintenance

`Fixtures/Starter/Inbox` contains synthetic documents, a screenshot, a hidden file, and a package exclusion fixture. Choose `Inbox` as the source and a fresh destination folder. Copy the fixture folder before experimenting if you want to retain the checked-in samples.

Create a fresh fixture set without modifying an existing one:

```sh
python Scripts/make_fixtures.py Fixtures/Generated/session-1 --count 100
```

After adding/removing Swift source files, regenerate the checked-in Xcode project:

```sh
python Scripts/generate_project.py
```

Icon regeneration alone requires Pillow: `python Scripts/make_icon.py`. None of the Python tooling ships in the app.

## Data and shortcuts

The app stores `operations.sqlite` (plus SQLite WAL/SHM files), `folder-grants.json`, and disposable samples in its Application Support `FileTriage` directory. For signed sandbox builds, that directory is inside the app container. Bookmarks, paths, and journal records remain local; they contain filenames and should be treated as personal data. Keep all SQLite files together if backing up the journal while the app is running.

| Action | Shortcut |
| --- | --- |
| Choose source | ⌘O |
| Choose destination | ⇧⌘O |
| Scan again | ⌘R |
| Review included moves | ⌘Return |
| Preview highlighted file | Space |
| Review recovery in History | ⌘Z |
| Export CSV | ⇧⌘E |
| Cancel work | ⌘. |

No files move merely by opening the app, scanning, editing a plan, or reconciling history.
