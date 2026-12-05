# Changelog

## 0.6.0 - 2026-12-05

- Reorganized the menu bar main panel so the timeline starts at the top with sticky day headers, moving runtime metrics, pending summary backlog status, and quick toggles into a status pill popover, with a clearer footer ("Reports / Usage / Select" plus a "More" menu).
- Added an actionable attention banner when background collection is stopped, input listening fails, collection stalls, or model requests fail, with direct actions to start recording, open permissions, view logs, or inspect usage.
- Kept single-click instant copy on timeline rows without double-click delay, added range selection in multi-select mode ("Select to here" on hover/context menu or Shift+click), moved summary deletion to the bottom of details, and added an inline undo bar.
- Moved settings into a standalone window (`⌘,`) with a grouped sidebar ("Recording / Summary / General") and unsaved-change indicators and switch confirmation; updated embedded permissions to hide the unused Done button and show semantic status icons.
- Fixed weekly report navigation to step by week and show the week range, formatted the report date picker with zero-padded dates (`yyyy MM dd`) and a graphical calendar popover, consolidated report exports and AI material into a "More" menu, pinned usage filters, and unified task labels and typography tokens.

## 0.5.1 - 2026-12-01

- Keep text edits associated with the correct focused control and preserve numbered lines in multiline accessibility text used for summaries.
- Render timeline and trash rows as needed, keep live window updates local to the activity card, and reduce repeated work when refreshing history or pruning event segments.
- Add accessibility labels for toolbar commands and the menu bar status. Make timeline summaries accessible for expanding, editing, and selecting.
- Stop manual daily or weekly report generation from the report panel and keep previously saved reports available.
- Show service address errors next to the field, open the relevant editor when saving fails, and give clearer file errors and permission setup guidance.

## 0.5.0 - 2026-11-25

- Configure an endpoint once and share its credentials across model configurations.
- Choose one primary and fallback for all summaries, or save named templates with per-task models and one shared fallback. The Allocation tab shows the selected template’s assignments before saving.
- When continuing an activity on the timeline, keep its existing task even if the model also supplies a conflicting task link.
- Remember the last selected task template when switching allocation modes, and align native model controls without an unexpected disclosure animation.
- Show recent activity first, then fill in earlier history in the background. Load model usage when opening the usage panel.

## 0.4.2 - 2026-11-23

### Ten-minute summaries
- Prioritize confirmed edits, targeted actions, and the interface changes that follow them in compact material. Skip superseded drafts and use the remaining space for representative content from distinct pages. The timeline evidence budget stays the same.
- Full material keeps more detail from long replies and browsing sequences. Compact material uses less model input while retaining evidence of key actions and outcomes.

### Reports and exports
- Refresh daily activity exports from a single index scan. Daily and weekly report checks read only summaries in the requested period and reuse event timestamps for sealed segments. Exported Markdown retains its format and ordering.
- In a local benchmark with 2,218 synthetic summaries across 43 days, the same exports took 4.00 seconds instead of 69.22 seconds. All 43 files matched byte for byte.

The Apple Silicon package is ad-hoc signed and is not notarized. See the [installation guide](https://github.com/Chesszyh/ComputerHistory-release/blob/main/docs/distribution.md).

## 0.4.1 - 2026-11-19

- Load saved daily and weekly reports when switching dates. Prepare activity material on demand for copying or export. Remove the date field stepper and keep day navigation and direct date editing.
- Prepare ten-minute summary material separately for the primary and fallback models. Split full inputs after a context limit rejection and reuse completed batches on retry.
- Mark periods omitted because of context limits in daily and weekly reports and summarize the remaining sources. Generate reports for different dates independently.
- Add late memories from yesterday to their original timeline date. Remove the retired six-hour summary option from the usage filter.

## 0.4.0 - 2026-11-18

### Collection and privacy
- Stopping collection seals the current recording segment and ends the summary and backup jobs started by the supervisor. Supervised jobs also exit if the supervisor is forcibly terminated.
- Pause window and control content capture while macOS Secure Input is on. Skip password fields before reading their values.
- Fix a race between the recording pause switch and requests to generate summaries immediately. Improve Accessibility timeouts and keep snapshots and input tied to the correct window.

### Timeline and summaries
- Record away periods from system sleep through full wake. Hide summaries with no clear evidence of activity and merge compatible adjacent away periods.
- After a model explicitly rejects a ten-minute summary request for exceeding its context limit, background jobs skip identical requests to that model. Transient failures can still be retried.
- Check spending against an index grouped by request date and currency, avoiding repeated reads of historical request bodies. Fallback models and retries with a larger output allowance also respect spending limits.
- Allow model groups to be deleted. Tasks that referred to a deleted group use the primary group.

### Removed features
- Remove six-hour summary generation, its settings, and the historical model comparison view. Existing ten-minute memories, daily and weekly reports, and raw event records remain usable.

## 0.3.4 - 2026-11-04

### Menubar visual and interaction refinements
- Introduce a unified 8pt grid design token system (DesignTokens) with structured typography scales and semantic color hierarchies for light and dark modes.
- Restructure timeline entries into discrete continuous-corner cards with subtle borders, clearer away-period delineation, and an upgraded live activity container.
- Add hover action bars to timeline cards for quick summary copying and in-place editing, with responsive feedback badges.
- Add previous day, next day, and "Today" shortcut navigation to report date pickers.
- Standardize settings panel layouts with unified card styling, monospaced prompt editing, and native application icons in list selectors.
- Reuse static date formatters to eliminate hot-path memory allocation jitter during scroll rendering.

## 0.3.3 - 2026-11-03

### Model efficiency and configuration
- Deduplicate repeated long text in complete event material with reusable text fragments, preserve changed interface text and source references, and avoid sending the same body again in application statistics.
- Reuse unchanged group summaries across batch revisions, with cache invalidation for material, prompt, model and generation settings. Explicit recalculation generates fresh results.
- Add per-task model groups, reasoning effort and output budgets in settings. Keep credentials independent and preserve the existing primary/fallback behavior when no task overrides are configured.
- Put existing task context before new grouping material to improve stable request prefixes without requiring provider-specific cache parameters.
- Support complete-material input and configurable output budgets, retry length-truncated requests once with a larger budget, and record top-level or nested reasoning usage.

### Sleep and failure handling
- Defer generation during system sleep or while the laptop lid is closed; interrupt affected requests without starting fallback calls or reporting a model outage, and resume queued work after wake.
- Reject malformed JSON locally in ownership and group-summary requests and try the configured fallback while retaining per-attempt usage.
- Keep failed memories out of grouping, continuation and overview material. Preserve usable summaries when replacement generation fails.

### Validation
- Add synthetic regressions for sleep transitions, in-flight cancellation, independent task routing, cache reuse, malformed-output fallback and complete-text evidence.
- Add an explicit-input model comparison tool that records outputs and usage separately from formal memories and timelines.

## 0.3.2 - 2026-10-28

### Collection responsiveness
- Observe keyboard and mouse events with a passive system listener so a busy collector runloop does not hold up input delivery to other apps. Read full Accessibility trees in the background with one snapshot in flight.
- Retain one-second sampling and the existing node limit. Optimize unchanged identities and localized edits, and use exact matching with bounded memory for large lists instead of expanding simple updates into full-tree rewrites.
- Fix WeChat auto-scrolling and flicker by retaining static text values while skipping empty child queries that trigger scrolling.
- Drain directory-scan temporary objects after each supervisor iteration to prevent memory accumulation during long-running collection.

### Recording accuracy and validation
- Recheck application, window, and URL before accepting snapshots; invalidate pending results across pause/resume, configuration changes, away transitions, and stop/restart. Timestamp snapshots at completion to preserve event and segment order.
- Keep session mutations on the main actor under Swift 6 concurrency checking. Add regressions for asynchronous lifecycles, segment boundaries, exact large-list diffs, supervisor memory, and input delivery while the collector runloop is blocked.
- In a local synthetic benchmark, changing one text value among 3,000 siblings reduced diff time from about 34.6 ms to 0.96 ms with the same two-line result. Removing the first of 2,100 siblings and adding a new last item took about 1.15 ms while retaining 2,099 matches. Local trials covered scrolling, Chinese text input, and an idle WeChat window.

## 0.3.1 - 2026-10-27

The Apple Silicon package uses ad-hoc signing and is not notarized. See the [installation guide](https://github.com/Chesszyh/ComputerHistory-release/blob/main/docs/distribution.md) for first launch and permissions.

- Separate activity ownership from summary writing, retain task returns as distinct appearances, and preserve completed generation stages during retries.
- Allow editing final timeline titles and summaries, associating or separating tasks, and splitting grouped fragments while keeping source evidence read-only.
- Record browsing scrolls, report unavailable input coverage separately from passive activity, and avoid flushing exposed input method composition as committed text.
- Package a macOS app with first-run permission guidance and an independent credential helper retained across ordinary upgrades.
- Preserve authorized helpers when upgrading ad-hoc signed packages and reseal the updated app.
- Keep the standalone setup window at its intended size, allow long messages to scroll, and preserve access to its footer actions.
- Open the installed app from the launcher and document app upgrades, credential recovery, and standalone window verification.


## 0.3.0 - 2026-10-26

### Timeline and summaries
- Offer fixed ten-minute and continuous-task modes, summary editing, and copying selections across pages.
- Keep top-level start times unique and intervals ordered without overlaps. Fold simultaneous or intersecting activities while preserving their summaries, sources, edits, and copying.
- Group steps serving the same goal and retain distinct goals. Show brief checks, conversations, leisure, and work equally instead of demoting them to an “other activities” category.
- Label extended passive interface observations as “No clear activity” without asking the model to invent a task. Preserve the observations and combine adjoining passive periods.
- Use system input idle time to distinguish unlocked inactivity from locking or sleep, with explicit transitions on resumed input, pause, and stop.
- Refine activity prompts to preserve concrete objects, discussion points, observed results, source details, and attributed claims.

- Resolve full source identities for restarted segments, correct pending-memory counts, and fill missing or failed report dependencies automatically. Preserve usable summaries and wait for active memory writers.

### Interface and performance
- Refine folded activities, the current-window card, away records, and the trash view.
- Update the last-write label every second without increasing disk polling; clarify request accounting and custom prompt updates.
- Keep paginated history scroll height current on macOS 15.
- Avoid publishing unchanged content versions, model health, and backup state; reuse timeline date formatters and keep historical caches valid during ongoing away periods.
- Stop polling the current window in the menu bar while recording is paused; reuse segment timestamp parsing and reduce index file-attribute overhead while retaining atomic-replacement detection.
- Add regression coverage for passive interfaces, stale merged caches, generated intervals, copy/delete behavior, and native refreshes.

### Releases
- Support alpha, beta, and rc candidates without replacing the latest stable release.

## 0.2.4 - 2026-10-23

### Features
- Choose fixed ten-minute summaries or adjacent-task continuity, then recalculate today's summaries, all summaries, or keep the existing cache.
- Edit summary titles and content in fixed mode, retain manual changes across regeneration, and restore automatic text when needed.
- Select multiple summaries across pages and copy only the selected activities with explicit dates and times.

### Fixes & Improvements
- Keep a single timeline without overlapping activity intervals; separate task returns and activities interrupted by time away from the computer.
- Preserve activity content when splitting older merged summaries, validate contiguous source attribution, and retain existing summaries when a daily rebuild fails or is cancelled.
- Move logs into the collapsed runtime section and make the trash a matching icon in the left footer.
- Keep background Keychain access quiet and provide an explicit authorization command for saved model credentials.

## 0.2.3 - 2026-10-22

### Features
- Add a user-directory installer with a stable executable location, login-item updates, upgrade rollback, and data-preserving uninstall.
- Add a portable, read-only activity recall Skill for querying local summaries and evidence from other coding agents.

### Fixes & Improvements
- Require HTTPS for remote model endpoints by default, retain loopback HTTP, and support explicit per-model consent for remote HTTP. Apply the same checks to model catalogs and reject automatic model-request redirects.
- Check observation policy before reading interaction targets, validate clicked application and window identity, and retain text and interface baselines correctly after write failures.
- Validate narrative source references and preserve source-backed evidence when rendering activity summaries.
- Preserve complete release verification while testing both development and public branches; document first launch, permissions, upgrades, and uninstall for direct downloads.

## 0.2.2 - 2026-10-20

### Features
- Add daily and weekly reports, Markdown/TXT export, and optional private GitHub backups.
- Save reusable model groups and select primary and fallback groups independently; retain each group's credentials in macOS Keychain.
- Fetch available model names and advertised reasoning levels from model services, with manual entry when metadata is unavailable. A blank reasoning level uses the service default.
- Delete individual timeline summaries and manage them in a persistent trash with restore and permanent removal controls.
- Optionally read the local ActivityWatch service for current window, URL, and active/idle observations. Preserve source metadata and apply collection filters without importing earlier history.

### Fixes & Improvements
- Write new event, log, request, and derived-record timestamps in the current system time zone with an explicit offset, while continuing to read legacy dates and retaining stable segment identifiers.
- Reconnect document accessibility after application launches, retry providers that are still starting, and periodically check the connection.
- Replace ambiguous OCR application icons with functional checkboxes and keep disabled entries available for re-enabling. Browser toolbar text no longer prevents OCR fallback.
- Add per-request model fallback, bounded request deadlines, and independent report scheduling so longer reports do not delay recent summaries.
- Add optional persistent local signing hooks for source builds. Downloaded release binaries remain ad hoc signed and are not notarized.

## 0.2.1 - 2026-10-17

### Fixes & Improvements
- **Release Verification**: The menu usage regression test now locates the request group header from the list document instead of fixed window coordinates. The released tree passes both menu panel tests on Apple Silicon; v0.2.1 also ran the remaining checks on Intel CI. Later releases publish Apple Silicon builds only.
- **Documentation**: Corrected the 0.2.0 notes for OCR screen-recording permission, configurable settings fields, and prompt customization.

## 0.2.0 - 2026-10-17

### Features
- **Local OCR Window Reading**: Extract readable text from inaccessible application windows (Electron apps, custom canvases, etc.) on-device with Apple's Vision framework. Requires Screen Recording permission because the window image is captured locally with ScreenCaptureKit; screenshots are not saved.
- **Native Model and Collector Settings**: In-app configuration pane for model API keys (stored in macOS Keychain), base URL, model name, reasoning effort, pricing and budgets, an optional comparison model, and collector application/domain filters. Collector settings apply while running; model settings apply to the next generation task.
- **Custom Activity Summaries**: Customize the 10-minute, 6-hour, and narrative prompts with draft validation and persistence.
- **Redesigned Usage Dashboard**: Modern metrics overview card highlighting estimated token spend, Prompt/Completion throughput ratio, and request statuses with expandable group comparisons.

### Fixes & Improvements
- **Menubar Navigation**: Standardized secondary view headers with pill back buttons and centered titles; isolated timeline day group rendering to prevent layout jitter.
- **Comprehensive Test Suite**: Expanded to 221 tests, including OCR window text, configuration drafts, and view hierarchy wiring coverage.

## 0.1.0 - 2026-10-16

### Features
- Initial public release of ComputerHistory for macOS (Apple Silicon and Intel).
- Local activity tracking, memory summaries, DeepSeek/custom model support, and menu bar timeline viewer.
