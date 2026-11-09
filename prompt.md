# FileTriage — macOS build plan and implementation prompt

Research cutoff: **19 September 2026**. Working title. Proposed opportunity: a native local-folder organizer that makes every change understandable and recoverable. Demand confidence: medium-high for the problem; medium for this product's ability to win customers.

## 1. Product brief

Build FileTriage for freelancers, researchers, and small-business operators who regularly accumulate downloaded PDFs, screenshots, and project files. The first customer has hundreds or thousands of files, wants help sorting them, and is uncomfortable giving an opaque assistant control over the filesystem.

Job: **When my Downloads or project inbox becomes messy, show me a sensible plan, let me edit it, and let me recover any change.**

The differentiator to validate is faster setup plus visible recovery. Local processing and a preview alone are not unique. Start with local folders on the same volume; NAS support is a later product decision.

## 2. Market and demand evidence

| Evidence | Interpretation | Product implication |
| --- | --- | --- |
| A July 8, 2026 request asks about folder organizers, nested folders, and modification-date rules; replies emphasize dry runs and change logs. [User discussion](https://www.reddit.com/r/macapps/comments/1uqf1og/app_request_auto_organizing_files/) | Concrete workflow interest; some comments may be promotional. | Make preview, explainable rules, pause, and recovery core features. |
| A July 10, 2026 user describes thousands of disorganized NAS files and requests type/date sorting and true duplicate detection. [User discussion](https://www.reddit.com/r/macapps/comments/1usgq72/looking_for_an_app_to_organize_files/) | Evidence of a larger adjacent problem, not proof a local-only MVP solves it. | Interview separately about NAS; do not silently promise network-drive reliability. |
| Hazel advertises folder monitoring, rules, renaming, tagging, and subfolder sorting. [Noodlesoft](https://www.noodlesoft.com/) | A mature incumbent already serves the broad job. | Benchmark setup time and recovery usability against it. |
| An April 2026 developer post advertises an offline organizer with review-before-move. [Floxtop developer post](https://www.reddit.com/r/macapps/comments/1sn8zev/floxtop_19_offline_file_organizer_for_macos/) | Competitive supply, not independent proof of demand or sales. | Do not market privacy or AI as an exclusive invention. |

Opportunity hypothesis: users with simple recurring cleanup needs may prefer three understandable templates and a durable operation history to constructing a complex automation system. The hypothesis fails if existing products already feel equally easy to the target users.

## 3. MVP and exclusions

**P0:** select an input folder and destination; scan metadata; preview grouping by type/date and user keywords; edit proposed names and folders; approve selected changes; retain an audit journal; undo eligible operations; search/filter the journal; export the proposed plan and results as CSV.

Ship three templates: screenshots by month, documents by type, and project folders by user-defined keywords. Show the exact matching rule for every proposal. Offer local OCR for selected PDFs/images after the safe move engine works; low-confidence text must not silently rename files.

**P1:** saved rules, opt-in scheduled runs, exact-duplicate grouping, Finder integration, and optional content-based suggestions.

**Excluded:** automatic deletion, system cleanup, cloud AI, drive-wide scans, Photos-library internals, arbitrary scripts, semantic duplicate deletion, and NAS/cross-volume moves. Do not enter app bundles, symlink targets, or package contents by default. Skip cloud placeholders until the user explicitly downloads them.

## 4. Native UX and main flows

Use a three-column Mac layout: sources/templates, proposed operations, and file preview with the explanation. Support keyboard navigation, multi-selection, Quick Look where supported, undo commands, VoiceOver, and resizable panes.

1. Choose folder → see scope and exclusions → scan without changing files.
2. Choose template → review old path/new path and rule → edit or deselect rows.
3. Apply → show per-file outcome and progress → retain journal even after restart.
4. Open history → preview recovery conflicts → undo safe entries; surface blocked entries individually.

First success target: preview and safely organize 20 files in under three minutes. This is a usability target, not a measured result. Empty states include a disposable sample folder. Permission loss, destination conflicts, locked files, and interrupted batches must show actionable recovery.

## 5. Architecture and data model

Use Swift, SwiftUI with AppKit bridges, Foundation file APIs, a local SQLite operation store, and a background actor for scanning. No backend or account is required. A tentative minimum of macOS 14 is a product choice; verify every selected API against the installed stable SDK.

Use user-selected folder permissions and persisted security-scoped bookmarks; resolve stale grants and balance access lifetimes. Do not assume sandbox permission defeats filesystem ACLs. [Apple sandbox file access](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox?changes=_4)

Modules: `FolderAccess`, `Scanner`, `RuleEngine`, `PlanReview`, `OperationJournal`, `Recovery`, `Licensing`. Keep planning pure and separate from execution. AI is unnecessary for P0. If introduced later, it may propose structured actions only; the deterministic validator enforces scope.

| Entity | Essential fields |
| --- | --- |
| FolderGrant | UUID, bookmark, display path, last validation, exclusions |
| FileSnapshot | resource identifier, relative path, size, modified time, type, optional digest |
| Rule | UUID, version, conditions, destination template, enabled |
| Plan | UUID, source snapshot, rule version, creation time, state |
| Operation | UUID, original/destination path, identity, preconditions, state, error, timestamps |
| RecoveryAttempt | operation UUID, observed current identity, conflict reason, outcome |

Persist intent before each move and outcome afterward. On restart, reconcile interrupted operations with actual file identity; do not blindly replay. Revalidate that the source is unchanged, destination is within the granted scope, and destination is absent. Never overwrite on a name collision. Reverse operations only when identity and destination checks pass; undo is conditional, not a filesystem snapshot or backup guarantee.

## 6. Build sequence

Estimated MVP: **6–8 engineering weeks**, after validation, with part-time design/QA.

1. Week 1: observe five cleanup sessions; prototype review/history; build permission and filesystem fixture harness. Gate: users understand every proposed move.
2. Weeks 2–3: scan, deterministic rules, editable plans, collision handling, journaled moves, and restart reconciliation. Gate: fault-injection fixtures preserve all content.
3. Weeks 4–5: recovery UI, CSV export, keyboard/accessibility, bounded background processing. Gate: real folder usability tests pass without unexplained changes.
4. Weeks 6–8: StoreKit non-consumable unlock, onboarding, signed sandbox build, beta profiling, review materials. Cut optional OCR if it threatens reliability.

## 7. Acceptance tests and release gate

- Interrupted 100-file batches recover to a documented state without lost or overwritten files; test interruption before and after each journal transition.
- Rename collisions, Unicode names, case-insensitive paths, permission revocation, symlinks, changed sources, and locked files produce per-item outcomes.
- After external edits, undo refuses unsafe replacements and preserves both user data and the audit trail.
- On a named baseline Mac, a 10,000-entry metadata scan remains cancellable and interactive; record wall time, peak memory, and hardware. Proposed cancellation target: under one second between IO operations.
- Network monitoring shows no document upload. Export remains available after a trial ends.
- Purchase, restore, refund/revocation, offline launch, VoiceOver, and keyboard-only core flows pass on a signed build.

Do not release unattended automation before recovery behavior has passed the same fault tests as manual batches.

## 8. Pricing, validation, and launch

Test a **US$24.99–39.99 one-time unlock** after a free preview and limited applied operations. These are proposed price points, not competitor prices. Avoid recurring infrastructure costs in the core product.

Recruit 12 qualified users through permitted Mac communities and existing personal networks. Observe cleanup using their current tool, then the prototype. Proceed if at least eight finish safely without explanation, six choose it for a second cleanup, and four express concrete willingness to purchase at the tested price. Stated willingness is weaker than a paid beta; run the latter before scaling. Stop or narrow scope if most demand is NAS-only.

Measure activation as an approved batch with accessible recovery history; measure four-week retention as a second deliberate cleanup. Optional analytics should record counts and durations only, never filenames, paths, or document contents. Compare recovery completion and setup time against Hazel, rather than claiming to be the only safe organizer.

## 9. Instructions to the builder

Implement this plan in vertical slices. First inspect repository instructions and the available macOS toolchain. Record deployment-target decisions, entitlement needs, and open risks in `IMPLEMENTATION.md`. Build a working fixture-backed scan → preview → apply → recover flow before visual polish or OCR. Use synthetic files for destructive-operation tests. Deliver source, project configuration, a reproducible test command, sample fixtures, a signed-build checklist, and a clear list of checks that still require physical hardware or credentials. Do not claim device validation from a Windows-only environment. Publishing and outreach are separate launch actions, not part of this planning document.
