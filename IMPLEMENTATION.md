# Implementation and validation record

## Scope and environment

Implemented the core FileTriage flow from the product brief: select → scan → review/edit → approve → journaled move → review recovery. The brief's research, proposed pricing, recruitment, publishing, and later release phases were treated as context rather than instructions to perform external actions.

Development host: Windows, PowerShell, Python 3.12. No `swift` or `xcodebuild` executable is installed. **The native app has not been compiled, launched, visually inspected, signed, or tested on a Mac in this session.** The checked-in XCTest suite has not been executed here. Do not treat portable syntax checks as native validation.

Deployment target: **macOS 14.0**. Swift package tools version: **5.9**. Swift language mode: **5**. The UI uses macOS 14 APIs such as `ContentUnavailableView`, `onKeyPress`, and the two-value `onChange` callback. This target must be verified against the installed stable Xcode SDK on a Mac. There are no fetched Swift dependencies.

## Structure

| Area | Files | Responsibility |
| --- | --- | --- |
| Folder access | `Sources/App/FolderAccess.swift` | Persist/resolve security-scoped bookmarks, renew stale data, balance leases |
| Scan | `Sources/Core/Scanner.swift` | Background actor, metadata snapshots, cancellation, exclusions, bounded 100,000-entry scan |
| Rules | `Sources/Core/RuleEngine.swift` | Pure deterministic proposals, path validation, conservative case/Unicode collision checks |
| Filesystem | `Sources/Core/SafeFileSystem.swift` | Identity checks, local-volume checks, descriptor-relative traversal, SHA-256, exclusive rename |
| Journal | `Sources/Core/OperationJournal.swift` | SQLite WAL, FULL synchronous commits, atomic current-state/event persistence |
| Apply/recovery | `Sources/Core/OperationEngine.swift` | Intent/outcome protocol, safe undo, restart reconciliation, fault checkpoints |
| Review and history | `Sources/App/*View.swift`, `AppModel.swift` | Three-column UI, plan editing, progress, per-file outcomes, recovery preview, Quick Look |
| Exports | `Sources/Core/CSVExport.swift` | Quoted CSV, formula-prefix neutralization, plan/result exports |
| Build | `Package.swift`, `FileTriage.xcodeproj` | Swift package tests and native application target |

## Mutation protocol

1. Revalidate the selected roots and source metadata. Reject invalid paths, existing destinations, and unsupported volumes.
2. Hash the source in bounded chunks; verify metadata before and after hashing.
3. Commit intent with original/destination paths, root identities, file identity, rule, plan ID, and digest.
4. Traverse parent directories with `openat` + `O_NOFOLLOW`. Use `renameatx_np(..., RENAME_EXCL)`. There is no copy/delete fallback. Source and destination device IDs must match.
5. Verify the destination against the recorded identity and digest, then commit the outcome. A journal failure halts the batch.
6. For recovery, confirm the original path is empty and the organized file matches the recorded identity, metadata, and digest. Commit undo intent, reverse the exclusive rename, verify, and commit the recovery outcome.
7. On launch or explicit reconciliation, inspect unresolved entries with currently available grants. A unique matching file at the destination becomes organized; a unique matching file at the source becomes not moved or recovered, depending on the interrupted action. Ambiguous entries require review. No move is replayed automatically.

The journal retains an append-only event table in addition to each operation's current state. Blocked undo attempts remain in the operation's recovery history. Reapplying the same completed plan is rejected, including after undo. A new scan creates a new plan.

## Permissions and entitlements

The Xcode target enables App Sandbox and Hardened Runtime. Entitlements:

- `com.apple.security.app-sandbox`
- `com.apple.security.files.user-selected.read-write`
- `com.apple.security.files.bookmarks.app-scope`

There are no network-client, network-server, automation, Full Disk Access, or broad home-directory entitlements. The Open/Save panels are the user permission boundary. Security scope is held throughout scans, batches, recovery checks, and Quick Look, then released. A denied ACL still produces a file-level failure.

## Validation performed on Windows

- All 14 Swift files, including tests and package manifest, parsed with the tree-sitter Swift grammar without syntax errors.
- Xcode source membership, object references, shared scheme XML, and configuration plists checked successfully.
- Original app icon generated in all ten macOS catalog sizes.
- Disposable fixture generator run successfully for the checked-in sample set: 20 numbered documents, one Unicode document, an image, and exclusion fixtures.

These checks do not verify symbol availability, Swift type inference, actor-isolation diagnostics, linking, app rendering, sandbox access, or actual file operations. `bash Scripts/verify.sh` is the native verification entry point.

## Native test suite supplied

The XCTest suite covers Unicode round trips and reopened journals; existing/dangling-link destinations; source changes; edited destination content with restored size and timestamp; occupied original paths; symlink parents; hidden/package/link exclusions; case-folded proposal collisions; path traversal; rule precedence; CSV formula escaping; deselected rows; journal-open failure; locked files; permission loss; replaced roots; cancellation; and replay prevention.

The interruption matrix injects failures at eight move/undo boundaries, at operation positions 1, 50, and 100 in a 100-file batch. A fresh engine reconciles each fixture and checks that every unique payload exists at exactly one location. This models process interruption through exceptions; real kill/power-loss testing is still required.

An opt-in 10,000-file benchmark is supplied and skipped by default. No speed, memory, or cancellation-latency result is claimed yet.

## Known limits and open risks

- Native compilation, SDK availability, visual layout, and signed sandbox behavior remain unverified on this Windows host.
- File identity uses device/inode/birth time, with size/mtime and SHA-256 for content. Extended attributes and ACL changes are not a full filesystem snapshot.
- There is no filesystem transaction spanning other processes. Concurrent ancestor-directory relocation or malicious path replacement needs further adversarial testing. Post-move inconsistencies stop at “Needs review”; the app does not attempt an unverified rollback.
- Large directories are enumerated one directory at a time. Cancellation is checked between entries and hash chunks, but an individual filesystem/provider call can block. Scans have a 100,000-entry limit; the metadata list remains in memory.
- SHA-256 verification reads file content locally and can take time for large files. iCloud metadata and Darwin `SF_DATALESS` flags exclude recognized placeholders. Third-party File Provider behavior and changes between metadata checks need signed-device validation.
- Directory fsync is best effort. SQLite commits use FULL synchronization, but a sudden power loss is not a backup guarantee. Validate on APFS/HFS+ and reject filesystems that do not advertise exclusive renaming.
- Empty destination directories remain after cancelled/failed moves or recovery. The app never removes directories or user files.
- Root relocation is not supported for recovery. The original folder identity and recorded path must be available. Lost access can be regranted from the operation inspector.
- CSV export neutralizes cells beginning with common spreadsheet formula prefixes; exported full paths still disclose local file names to anyone receiving the CSV.
- This build does not implement OCR, scheduling, saved custom rules, duplicates, Finder integration, analytics, or alternative distribution. Those are follow-up product/release features, not nonfunctional placeholders.
- CSV export is the Pro feature. `ProStore` uses StoreKit 2 to fetch the configured non-consumable, validate current entitlements and transaction updates, handle a restore request, and finish only verified transactions after entitlement state is refreshed. Core scans, proposals, moves, recovery, and local history remain available without payment.
- `PrivacyInfo.xcprivacy` declares no tracking or collected data. It declares `3B52.1` for file metadata accessed only in folders the person selected, and `CA92.1` for app-local `UserDefaults` keys used to persist folder-grant identifiers. This reflects the shipped source only; update it and App Store Connect privacy answers if analytics, accounts, support tooling, or networking are added.

## Signed-build and release checklist

- [ ] On a named Mac, run `bash Scripts/verify.sh`; fix compiler, SDK, and test failures before using real data.
- [ ] Build and launch with a real development signing team; confirm sandbox entitlements with `codesign -d --entitlements :-`.
- [ ] Run sample scan/apply/recovery; quit/relaunch between stages; inspect SQLite outcomes and event records.
- [ ] Test stale bookmarks, revocation/regrant, denied file and parent ACLs, external drive removal, cloud placeholders, case-sensitive and case-insensitive volumes.
- [ ] Run actual process-kill batches around journal boundaries; verify every fixture payload and no overwritten destinations. Test power-loss recovery separately.
- [ ] Record 10,000-file scan wall time, peak memory, hardware/OS, and cancellation delay. Profile large-file hashes and startup reconciliation.
- [ ] Inspect light/dark appearance, window resizing, long Unicode paths, Quick Look, keyboard-only flows, and VoiceOver on hardware.
- [ ] Validate that document content never leaves the process/device using network monitoring. The app has no networking code or network entitlement.
- [ ] Register an organization-owned bundle ID; replace the placeholder `com.filetriage.app` and keep the StoreKit product identifier synchronized in `Info.plist`, App Store Connect, and the test fixture.
- [ ] Create the `com.filetriage.app.pro.unlock` non-consumable in App Store Connect with final pricing, localizations, tax/banking agreements, review screenshot, and metadata. The local `.storekit` price is test-only.
- [ ] Run StoreKit Testing in Xcode: first purchase, already-owned purchase, cancelled purchase, pending purchase, failure, no-purchase restore, restore, revoked/refunded purchase, app relaunch, and transaction updates while the app is open. Repeat the meaningful cases with a Sandbox Apple Account.
- [ ] Publish a privacy policy at a stable URL, link to it from an easily accessible in-app location and App Store Connect, and complete App Privacy responses. For this exact build, confirm that files, paths, bookmarks, and purchase state remain on-device and that no data is collected or tracked.
- [ ] Increment the public version/build, choose the storefronts and availability, create the App Store screenshots and product description, then submit the app and its in-app purchase together for App Review.
- [ ] For Developer ID distribution, archive, sign, notarize, staple, and test Gatekeeper on a clean Mac. For App Store distribution, complete provisioning and review requirements.

## Primary API references consulted

- [Apple: accessing files from the macOS App Sandbox](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox)
- [Apple: URL resource values](https://developer.apple.com/documentation/foundation/urlresourcevalues)
- [Apple: exclusive rename volume support](https://developer.apple.com/documentation/foundation/urlresourcevalues/volumesupportsexclusiverenaming)
- [Apple Darwin: exclusive rename declarations](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/stdio.h)
- [Apple Darwin: file flags, including dataless objects](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/stat.h)
- [Apple: SwiftUI Table](https://developer.apple.com/documentation/swiftui/table)
- [Apple: Quick Look preview](https://developer.apple.com/documentation/swiftui/view/quicklookpreview(_:in:))
