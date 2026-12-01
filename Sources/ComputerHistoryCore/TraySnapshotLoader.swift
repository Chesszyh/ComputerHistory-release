import Foundation

public struct TrayTimelineItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var timestamp: Date
    public var title: String
    public var summary: String
    public var apps: [String]
    public var isNarrative: Bool
    public var memoryFiles: [URL]
    public var coveredCount: Int
    public var eventCount: Int?
    public var endTimestamp: Date
    public var isAway: Bool = false
    public var manualEdit: Bool? = nil
    public var sourceActivities: [String: [Int]]? = nil
    public var sourceSteps: [String: [Int]]? = nil
    public var sourceIncidental: [String: [Int]]? = nil
    public var sharesSourcePeriod: Bool? = nil
    public var children: [TrayTimelineItem]? = nil
    public var noClearActivity: Bool? = nil
    public var sourceRevisions: [String: String]? = nil
    public var taskID: String? = nil
    public var taskTitle: String? = nil
    var isPreferredTimelineTitle: Bool? = nil
    public var leafItems: [TrayTimelineItem] { children?.flatMap(\.leafItems) ?? [self] }
    public var incidentalCount: Int { sourceIncidental?.values.reduce(0) { $0 + $1.count } ?? 0 }
    var isPassive: Bool { !isAway && (noClearActivity == true || title == ActivityEvidence.noActivityTitle) }
    public var isIncidentalOnly: Bool {
        guard let activities = sourceActivities, !activities.isEmpty else { return false }
        return activities.allSatisfy { name, numbers in Set(numbers).isSubset(of: sourceIncidental?[name] ?? []) }
    }
    public var deletionID: String { (isNarrative ? "narrative:" : "memory:") + id }
    public var hasDetail: Bool { !memoryFiles.isEmpty }
}

public struct TrayTimelineGroup: Sendable, Equatable {
    public var day: String
    public var items: [TrayTimelineItem]
    public init(day: String, items: [TrayTimelineItem]) { self.day = day; self.items = items }
}

public struct TraySnapshot: Sendable {
    public var status: CollectorStatus
    public var control: CollectorControl
    public var groups: [TrayTimelineGroup]
    public var contentVersion: Int
    public var timelineMode: SummarySettings.TimelineMode
    public var deletedSummaries: [TimelineDeletions.Record]
    /// 本轮实际读取的事件字节与解析的记忆数，用于固定数据性能验证。
    public var eventBytesRead: Int
    public var memoriesParsed: Int
    public var invalidCorrections: Int = 0
}

/// 独立 actor 提供串行磁盘执行边界；快照只携带展示字段，不携带历史正文。
public actor TraySnapshotLoader {
    private typealias Stamp = FileStamp
    private struct EventFile {
        var url: URL
        var stamp: Stamp
        var firstEventAt: Date?
        var endedAt: Date?
    }
    private struct Counter {
        var stamp: Stamp
        var offset: UInt64
        var newlines: Int
        var trailing: Bool
        var count: Int { newlines + (trailing ? 1 : 0) }
    }
    private struct DirectoryListing {
        var directory: URL
        var stamp: Stamp
        var entries: [URL]
    }
    private struct SegmentMetadata {
        var stamp: Stamp
        var value: EventStreamMetadata?
        var eventCount: Int?
    }
    private var counters: [URL: Counter] = [:]
    private var segmentMetadata: [URL: SegmentMetadata] = [:]
    private var segmentListing: DirectoryListing?
    private var memoryListing: DirectoryListing?
    private var memories: [URL: (stamp: Stamp, metadata: Stamp?, entry: MemoryIndex.Entry?)] = [:]
    private var narrativeStamp: Stamp?
    private var narrative = ActivityNarrative()
    private var previousTimelineEntries: [TimelineSource] = []
    private var previousNarrative: [ActivityNarrative.Item] = []
    private var previousDeletions = TimelineDeletions()
    private var previousAway = AwayPeriods()
    private var previousBlockedAwayGaps: Set<ClosedRange<Date>> = []
    private var interactionsByFile: [URL: (stamp: Stamp, times: [Date]?)] = [:]
    private var previousTimeZone: TimeZone?
    private var previousEdits = TimelineEdits()
    private var previousCorrections = TimelineCorrections()
    private var previousRecentSince: Date?
    private var previousTimelineMode: SummarySettings.TimelineMode?
    private var groups: [TrayTimelineGroup] = []
    private var deletedSummaries: [TimelineDeletions.Record] = []
    private var contentVersion = 0

    private struct TimelineSource: Equatable {
        var url: URL
        var date: Date
        var firstEventAt: Date?
        var endedAt: Date?
        var endReason: String?
        var title: String
        var summary: String
        var apps: [String]
        var activityFragmentCount: Int?
    }

    public init() {}

    private static func activityPresentation(_ entry: MemoryIndex.Entry) -> MemoryIndex.Entry {
        if entry.generationFailed {
            var result = entry
            result.title = entry.activityTitle
            result.summary = entry.activitySummary
            result.activityFragmentCount = 0
            return result
        }
        if entry.inputListeningDegraded {
            var result = entry
            result.title = ActivityEvidence.inputDegradedTitle
            result.summary = ActivityEvidence.inputDegradedSummary
            result.activityFragmentCount = 1
            return result
        }
        if entry.noClearActivity {
            var result = entry
            result.title = ActivityEvidence.noActivityTitle
            result.summary = ActivityEvidence.noActivitySummary
            result.activityFragmentCount = 1
            return result
        }
        let activity = entry.sections.filter { ["本次活动", "整体走向", "延续的工作线"].contains($0.heading) }
            .map(\.content).joined(separator: "\n\n")
        guard !activity.isEmpty else { return entry }
        var result = entry
        result.activityFragmentCount = ActivityFragment.fragments(in: entry).count
        result.summary = String(ActivityExport.formatted(activity, format: "txt").prefix(1800))
        if let first = activity.split(separator: "\n").first,
           let heading = first.range(of: #"^(?:[-*] )?\*\*[^*]+\*\*"#, options: .regularExpression) {
            result.title = ActivityFragment.title(String(first[heading]).replacingOccurrences(of: #"^[-*] "#, with: "", options: .regularExpression)
                .replacingOccurrences(of: "**", with: ""))
        }
        return result
    }

    private func stamp(_ url: URL) -> Stamp? { FileStamp(url) }

    private static func list(_ directory: URL, fileExtension: String? = nil,
                             cached: inout DirectoryListing?) throws -> [URL] {
        let current = FileStamp(directory)
        if let cached, cached.directory == directory, cached.stamp == current { return cached.entries }
        cached = nil
        let entries = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        let matching = fileExtension.map { suffix in entries.filter { $0.pathExtension == suffix } } ?? entries
        if let current { cached = .init(directory: directory, stamp: current, entries: matching) }
        return matching
    }

    private func metadata(in directory: URL) -> SegmentMetadata? {
        let file = directory.appendingPathComponent("metadata.json")
        guard let current = FileStamp(file, followsSymlinks: true) else {
            segmentMetadata[directory] = nil
            return nil
        }
        if let cached = segmentMetadata[directory], cached.stamp == current { return cached }
        let data = try? Data(contentsOf: file)
        let value = data.flatMap { try? EventStreamJSON.makeDecoder().decode(EventStreamMetadata.self, from: $0) }
        // Older segments may contain only the event count.
        let count = value?.eventCount ?? data.flatMap {
            ((try? JSONSerialization.jsonObject(with: $0)) as? [String: Any])?["eventCount"] as? Int
        }
        let entry = SegmentMetadata(stamp: current, value: value, eventCount: count.flatMap { $0 >= 0 ? $0 : nil })
        if data != nil { segmentMetadata[directory] = entry }
        return entry
    }

    private var indicatorAwayStamp: Stamp?
    private var indicatorAwayReason: AwayPeriods.Reason?
    private var indicatorSegmentRoot: URL?
    private var indicatorSegmentStamp: Stamp?
    private var newestSegmentDirectories: [URL] = []

    /// 图标只需要最近一段的写入时间。同一时间窗重启可留下多个带后缀的段。
    public func indicatorStatus(root: URL) -> CollectorStatus {
        var status = CollectorStatus.empty(root: root)
        status.process = CollectorStatus.readProcess(root: root, fileManager: .default)
        guard status.process.running else { return status }
        let directory = root.appendingPathComponent("segments")
        let directories = (try? Self.list(directory, cached: &segmentListing)) ?? []
        let current = segmentListing?.stamp
        if indicatorSegmentRoot != root || current == nil || current != indicatorSegmentStamp {
            let buckets = directories.compactMap { url in
                SegmentClock.date(fromSegmentID: url.lastPathComponent).map { ($0, url) }
            }
            let latest = buckets.map(\.0).max()
            newestSegmentDirectories = buckets.filter { $0.0 == latest }.map(\.1)
            indicatorSegmentRoot = root
            indicatorSegmentStamp = current
        }
        status.data.lastWriteAt = newestSegmentDirectories.compactMap { dir in
            let url = EventArchive.eventsURL(in: dir)
            if url.pathExtension == "gz",
               let ended = metadata(in: dir)?.value?.endedAt { return ended }
            return stamp(url)?.modified
        }.max()
        let awayStamp = stamp(root.appendingPathComponent("away.json"))
        if awayStamp != indicatorAwayStamp {
            let away = AwayPeriods.load(root: root)
            indicatorAwayReason = away.startedAt.map { _ in away.startedReason ?? .locked }
            indicatorAwayStamp = awayStamp
        }
        status.awayReason = indicatorAwayReason
        status.inputListening = InputListeningStatus.load(root: root)
        return status
    }

    public func load(root: URL, timeZone: TimeZone = .current, recentSince: Date? = nil) -> TraySnapshot {
        let fm = FileManager.default
        var bytesRead = 0, parsed = 0
        let segmentsDirectory = root.appendingPathComponent("segments")
        var incomplete = false
        let dirs: [URL]
        do {
            dirs = try Self.list(segmentsDirectory, cached: &segmentListing)
        } catch {
            dirs = []
            incomplete = fm.fileExists(atPath: segmentsDirectory.path)
        }
        var events = 0, bytes = 0, count = 0
        var sealed: [String] = []
        var earliest: Date?, latest: Date?, lastWrite: Date?
        var seen: Set<URL> = []
        var eventFilesByBucket: [Date: [EventFile]] = [:]
        for dir in dirs {
            let url = EventArchive.eventsURL(in: dir)
            guard let current = stamp(url) else {
                if SegmentClock.date(fromSegmentID: dir.lastPathComponent) != nil { incomplete = true }
                continue
            }
            seen.insert(url)
            count += 1
            bytes += Int(current.size)
            let manifest = metadata(in: dir)
            let metadata = manifest?.value
            if metadata?.damagedLines != nil { incomplete = true }
            let written = url.pathExtension == "gz" ? (metadata?.endedAt ?? current.modified) : current.modified
            lastWrite = max(lastWrite ?? written, written)
            if let date = SegmentClock.date(fromSegmentID: dir.lastPathComponent) {
                eventFilesByBucket[date, default: []].append(.init(
                    url: url, stamp: current, firstEventAt: metadata?.firstEventAt, endedAt: metadata?.endedAt))
                earliest = min(earliest ?? date, date)
                latest = max(latest ?? date, date)
            }
            if let manifest {
                sealed.append(dir.lastPathComponent)
                if let value = manifest.eventCount {
                    counters[url] = nil
                    events += value
                    continue
                }
            }
            if url.pathExtension == "gz" {
                if let cached = counters[url], cached.stamp == current { events += cached.count }
                else if let counted = CollectorStatus.countLines(at: url) {
                    counters[url] = Counter(stamp: current, offset: current.size, newlines: counted, trailing: false)
                    events += counted
                } else { incomplete = true }
                continue
            }
            if let cached = counters[url], cached.stamp == current {
                events += cached.count
                continue
            }
            var counter = counters[url]
            // 追加仅在同一文件且尺寸增长时复用游标；截断、替换、同尺寸重写重新计数。
            if counter == nil || counter!.stamp.inode != current.inode || current.size <= counter!.offset {
                counter = Counter(stamp: current, offset: 0, newlines: 0, trailing: false)
            }
            do {
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                try handle.seek(toOffset: counter!.offset)
                while counter!.offset < current.size {
                    let amount = min(UInt64(1 << 20), current.size - counter!.offset)
                    guard let data = try handle.read(upToCount: Int(amount)), !data.isEmpty else {
                        throw CocoaError(.fileReadUnknown)
                    }
                    bytesRead += data.count
                    counter!.offset += UInt64(data.count)
                    counter!.newlines += data.reduce(0) { $0 + ($1 == 10 ? 1 : 0) }
                    counter!.trailing = data.last != 10
                }
                counter!.stamp = current
                counters[url] = counter
                events += counter!.count
            } catch { incomplete = true; counters[url] = nil }
        }
        counters = counters.filter { seen.contains($0.key) }
        let knownSegments = Set(dirs)
        segmentMetadata = segmentMetadata.filter { knownSegments.contains($0.key) }
        let listedFiles = (try? Self.list(root.appendingPathComponent("memories"), fileExtension: "md", cached: &memoryListing)) ?? []
        let nStamp = stamp(ActivityNarrative.fileURL(root: root))
        let narrativeChanged = nStamp != narrativeStamp
        if narrativeChanged {
            narrative = ActivityNarrative.load(root: root)
            narrativeStamp = nStamp
        }

        let deletions = (try? TimelineDeletions.load(root: root)) ?? previousDeletions
        let corrections = (try? TimelineCorrections.load(root: root)) ?? previousCorrections
        let restored = deletions.restoredItems.filter { item in recentSince.map { item.endTimestamp >= $0 } ?? true }
        let cutoff = recentSince.map { SegmentClock.segmentID(for: SegmentClock.alignedStart(for: $0)) }
        var selectedNarrative = narrative
        var files = listedFiles
        if let recentSince, let cutoff {
            // Corrections can link recent items to older sources that still determine their task identity.
            let correctedSources = Set(corrections.entries.flatMap { $0.groups.flatMap { $0.map(\.memory) } })
            selectedNarrative.items = narrative.items.filter { item in
                item.timestamp >= recentSince || item.sourceMemories.contains {
                    String($0.prefix(20)) >= cutoff || correctedSources.contains($0)
                }
            }
            let dependencies = Set(selectedNarrative.items.flatMap(\.sourceMemories))
                .union(restored.flatMap { $0.memoryFiles.map(\.lastPathComponent) })
                .union(correctedSources)
            files = listedFiles.filter { dependencies.contains($0.lastPathComponent) || String($0.lastPathComponent.prefix(20)) >= cutoff }
        }
        let fileSet = Set(listedFiles)
        let removedMemories = memories.keys.contains { !fileSet.contains($0) }
        if removedMemories { memories = memories.filter { fileSet.contains($0.key) } }
        for file in files {
            guard let current = stamp(file) else { memories[file] = nil; continue }
            let metadata = memories[file]?.entry.flatMap {
                stamp(root.appendingPathComponent("segments/\($0.sourceSegmentID)/metadata.json"))
            }
            if memories[file]?.stamp == current, memories[file]?.metadata == metadata { continue }
            parsed += 1
            var entry = MemoryIndex.parse(fileURL: file).map(Self.activityPresentation)
            entry?.body = ""
            entry?.sections = []
            memories[file] = (current, entry.flatMap {
                stamp(root.appendingPathComponent("segments/\($0.sourceSegmentID)/metadata.json"))
            }, entry)
        }
        let index = MemoryIndex(entries: files.compactMap { memories[$0]?.entry }.sorted { $0.startedAt > $1.startedAt })
        if parsed > 0 || removedMemories || narrativeChanged || previousRecentSince != recentSince { contentVersion += 1 }
        let sources = index.entries.map { TimelineSource(url: $0.fileURL, date: $0.startedAt, firstEventAt: $0.firstEventAt, endedAt: $0.endedAt, endReason: $0.endReason,
                                           title: $0.title, summary: $0.summary, apps: $0.applications, activityFragmentCount: $0.activityFragmentCount) }
        let away = AwayPeriods.load(root: root)
        var visibleAway = away
        if let recentSince {
            visibleAway.periods = away.periods.filter { $0.end >= recentSince.addingTimeInterval(-Self.awayGapTolerance) }
        }
        let (blockedAwayGaps, interactionBytes) = blockedGaps(away: visibleAway, eventFilesByBucket: eventFilesByBucket)
        bytesRead += interactionBytes
        let awayChanged = away != previousAway || blockedAwayGaps != previousBlockedAwayGaps
        let mode = (try? SummarySettings.load(root: root))?.timelineMode ?? previousTimelineMode ?? .continuous
        let edits = (try? TimelineEdits.load(root: root)) ?? previousEdits
        if edits != previousEdits || corrections != previousCorrections { contentVersion += 1 }
        if awayChanged || deletions != previousDeletions { contentVersion += 1 }
        if edits != previousEdits || corrections != previousCorrections || deletions != previousDeletions || awayChanged || sources != previousTimelineEntries || selectedNarrative.items != previousNarrative || previousTimeZone != timeZone || previousTimelineMode != mode || previousRecentSince != recentSince {
            if previousTimelineMode != mode { contentVersion += 1 }
            var displayNarrative = selectedNarrative
            let lookup = Dictionary(uniqueKeysWithValues: index.entries.map { ($0.id, $0) })
            // Split placeholders have aliases but no revisions. Their frontmatter statistics are
            // not an activity summary; keep completed model narratives untouched.
            for i in displayNarrative.items.indices where displayNarrative.items[i].sourceRevisions == nil
                && !(displayNarrative.items[i].previousIDs ?? []).isEmpty {
                let entries = displayNarrative.items[i].sourceMemories.compactMap { lookup[$0] }
                guard let first = entries.first, entries.count == displayNarrative.items[i].sourceMemories.count else { continue }
                displayNarrative.items[i].title = first.title
                displayNarrative.items[i].summary = entries.map(\.summary)
                    .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: "\n\n")
            }
            if mode == .continuous {
                displayNarrative = corrections.applying(to: displayNarrative, index: index, away: away)
            }
            displayNarrative = displayNarrative.separatingAwayPeriods(index: index, away: away, mode: mode)
            let allGroups = Self.timeline(index: index, narrative: displayNarrative, away: away, restored: restored, timeZone: timeZone, mode: mode)
            deletedSummaries = deletions.trashEntries(candidates: allGroups.flatMap(\.items))
            let aliases = Dictionary(displayNarrative.items.map { ($0.id, $0.previousIDs ?? []) }, uniquingKeysWith: { first, _ in first })
            groups = allGroups.compactMap { group in
                var items = group.items.filter { item in
                    !deletions.ids.contains(item.deletionID)
                        && !(aliases[item.id] ?? []).contains { deletions.ids.contains("narrative:" + $0) }
                }
                if let recentSince { items = items.filter { $0.endTimestamp >= recentSince } }
                items = items.map { edits.applying(to: $0, mode: mode, index: index) }
                return items.isEmpty ? nil : TrayTimelineGroup(day: group.day, items: items)
            }
            groups = Self.displayGroups(items: groups.flatMap(\.items), periods: visibleAway.periods,
                                        blockedGaps: blockedAwayGaps, timeZone: timeZone)
            previousCorrections = corrections
            previousEdits = edits
            previousDeletions = deletions
            previousTimelineEntries = sources
            previousNarrative = selectedNarrative.items
            previousRecentSince = recentSince
            previousTimeZone = timeZone
            previousTimelineMode = mode
            previousAway = away
            previousBlockedAwayGaps = blockedAwayGaps
        }
        let data = CollectorStatus.DataStats(segmentCount: count, eventCount: events,
                    eventCountIncomplete: incomplete, bytes: bytes, earliest: earliest, latest: latest,
                    lastWriteAt: lastWrite, sealedSegmentIDs: sealed)
        let status = CollectorStatus(process: CollectorStatus.readProcess(root: root, fileManager: fm), data: data,
                     memories: CollectorStatus.memoryStats(index: index, data: data), rootDirectory: root,
                     awayReason: away.startedAt.map { _ in away.startedReason ?? .locked },
                     inputListening: InputListeningStatus.load(root: root))
        var displayed = Self.addingOpenAway(to: groups, away: visibleAway, blockedGaps: blockedAwayGaps, timeZone: timeZone)
        if let recentSince {
            displayed = displayed.compactMap { group in
                let items = group.items.filter { $0.endTimestamp >= recentSince }
                return items.isEmpty ? nil : TrayTimelineGroup(day: group.day, items: items)
            }
        }
        return TraySnapshot(status: status, control: CollectorControl.load(root: root),
                            groups: displayed,
                            contentVersion: contentVersion, timelineMode: mode, deletedSummaries: deletedSummaries, eventBytesRead: bytesRead, memoriesParsed: parsed, invalidCorrections: corrections.invalidCount(index: index))
    }

    private static let awayGapTolerance: TimeInterval = 60

    private func blockedGaps(away: AwayPeriods, eventFilesByBucket: [Date: [EventFile]])
        -> (Set<ClosedRange<Date>>, Int) {
        var boundaries = away.periods.filter { $0.end >= $0.start }
        if let start = away.startedAt { boundaries.append(.init(start: start, end: start)) }
        var end = Date.distantPast
        var blocked: Set<ClosedRange<Date>> = []
        var bytes = 0
        var usedFiles: Set<URL> = []
        for period in boundaries.sorted(by: { $0.start < $1.start }) {
            if period.start > end, period.start.timeIntervalSince(end) <= Self.awayGapTolerance {
                let gap = end...period.start
                // Historical event timestamps can round down even when away boundaries keep subseconds.
                let recordedGap = Date(timeIntervalSince1970: floor(end.timeIntervalSince1970))...period.start
                let buckets = Set([SegmentClock.alignedStart(for: end), SegmentClock.alignedStart(for: period.start)])
                for bucket in buckets {
                    for file in eventFilesByBucket[bucket] ?? [] {
                        // Legacy sealed metadata can round down to the second.
                        if let end = file.endedAt, end.addingTimeInterval(1) < gap.lowerBound { continue }
                        if let first = file.firstEventAt, first > gap.upperBound { continue }
                        usedFiles.insert(file.url)
                        if interactionsByFile[file.url]?.stamp != file.stamp {
                            let events = try? EventArchive.readEvents(at: file.url)
                            let times = events?.filter(ActivityEvidence.isMeaningfulInteraction).map(\.timestamp)
                            interactionsByFile[file.url] = (file.stamp, times)
                            bytes += Int(file.stamp.size)
                        }
                        if interactionsByFile[file.url]?.times?.contains(where: recordedGap.contains) != false {
                            blocked.insert(gap)
                        }
                    }
                }
            }
            end = max(end, period.end)
        }
        interactionsByFile = interactionsByFile.filter { usedFiles.contains($0.key) }
        return (blocked, bytes)
    }

    private static func addingOpenAway(to groups: [TrayTimelineGroup], away: AwayPeriods,
                                       blockedGaps: Set<ClosedRange<Date>>, timeZone: TimeZone) -> [TrayTimelineGroup] {
        let now = Date()
        guard let start = away.startedAt, now.timeIntervalSince(start) >= 60 else { return groups }
        // The visible endpoint changes by the minute; it must not invalidate historical sources.
        let minute = Date(timeIntervalSince1970: floor(now.timeIntervalSince1970 / 60) * 60)
        let open = AwayPeriods.Period(start: start, end: max(start.addingTimeInterval(60), minute),
                                     reason: away.startedReason)
        let activities = groups.flatMap(\.items).flatMap(\.leafItems).filter { !$0.isAway }
        return displayGroups(items: activities, periods: away.periods + [open], blockedGaps: blockedGaps, timeZone: timeZone)
    }

    private static func displayGroups(items: [TrayTimelineItem], periods: [AwayPeriods.Period],
                                      blockedGaps: Set<ClosedRange<Date>>, timeZone: TimeZone) -> [TrayTimelineGroup] {
        let activities = items.filter { !$0.isPassive }
        var merged: [(start: Date, end: Date, reasons: Set<AwayPeriods.Reason>)] = []
        for period in periods.filter({ $0.end >= $0.start }).sorted(by: { $0.start < $1.start }) {
            let reason = period.reason ?? .locked
            if let last = merged.last,
               period.start.timeIntervalSince(last.end) <= awayGapTolerance {
                let canBridge = period.start <= last.end || (
                    !blockedGaps.contains(last.end...period.start)
                    && !activities.contains { $0.timestamp <= period.start && $0.endTimestamp >= last.start }
                )
                if canBridge {
                    merged[merged.count - 1].end = max(last.end, period.end)
                    merged[merged.count - 1].reasons.insert(reason)
                    continue
                }
            }
            merged.append((period.start, period.end, [reason]))
        }
        let awayItems = merged.filter { $0.end.timeIntervalSince($0.start) >= 60 }.map { period in
            let locked = period.reasons.contains(.locked)
            let summary = period.reasons.count > 1 ? "长时间无操作、锁屏或休眠"
                : (locked ? AwayPeriods.Reason.locked : .idle).summary
            return TrayTimelineItem(id: "away-\(period.start.timeIntervalSince1970)", timestamp: period.start,
                title: locked ? "离开电脑" : "用户离开电脑", summary: summary, apps: [],
                isNarrative: false, memoryFiles: [], coveredCount: 1, eventCount: nil,
                endTimestamp: period.end, isAway: true)
        }
        let cards = TimelineLayout.cards(activities + awayItems)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        let days = Dictionary(grouping: cards, by: { formatter.string(from: $0.timestamp) })
        return days.keys.sorted(by: >).map { .init(day: $0, items: days[$0]!) }
    }

    private static func timeline(index: MemoryIndex, narrative: ActivityNarrative, away: AwayPeriods, restored: [TrayTimelineItem],
                                 timeZone: TimeZone, mode: SummarySettings.TimelineMode) -> [TrayTimelineGroup] {
        let lookup = Dictionary(uniqueKeysWithValues: index.entries.map { ($0.id, $0) })
        var covered = Set(restored.filter { item in
            item.isNarrative && !item.memoryFiles.contains { lookup[$0.lastPathComponent]?.generationFailed == true }
        }.flatMap { $0.memoryFiles.map(\.lastPathComponent) })
        var byDay: [String: [TrayTimelineItem]] = [:]
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.timeZone = timeZone
        date.dateFormat = "yyyy-MM-dd"
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.timeZone = TimeZone(secondsFromGMT: 0)
        stamp.dateFormat = "yyyy-MM-dd'T'HH-mm-ss'Z'"
        var narrativeIDs: Set<String> = []
        func appendNarrative(_ item: ActivityNarrative.Item) {
            guard !item.sourceMemories.contains(where: { lookup[$0]?.generationFailed == true }) else { return }
            guard item.apps != ["com.apple.loginwindow"], narrativeIDs.insert(item.id).inserted else { return }
            let noClearActivity = !item.sourceMemories.isEmpty && item.sourceMemories.allSatisfy { lookup[$0]?.noClearActivity == true }
            var title = noClearActivity ? ActivityEvidence.noActivityTitle : ActivityFragment.title(item.title)
            if title == "期间的其他活动" {
                let fragment = item.sourceMemories.compactMap { name in
                    lookup[name].flatMap { MemoryIndex.parse(fileURL: $0.fileURL) }.flatMap { entry in
                        ActivityFragment.fragments(in: entry).first { item.sourceActivities?[name]?.contains($0.number) == true }
                    }
                }.first
                if let fragment {
                    let parts = fragment.text.components(separatedBy: "**")
                    title = ActivityFragment.title(parts.count >= 3 ? parts[1] : fragment.text)
                }
            }
            byDay[date.string(from: item.timestamp), default: []].append(TrayTimelineItem(
                id: item.id, timestamp: item.timestamp, title: title,
                summary: noClearActivity ? ActivityEvidence.noActivitySummary : item.summary,
                apps: item.apps, isNarrative: true, memoryFiles: item.sourceMemories.compactMap { lookup[$0]?.fileURL },
                coveredCount: max(1, item.sourceMemories.count), eventCount: nil,
                endTimestamp: max(item.timestamp, item.sourceMemories.compactMap { name in
                    lookup[name].map { away.activityEnd(for: $0) } ?? stamp.date(from: String(name.prefix(20)))
                }.max() ?? item.timestamp), sourceActivities: item.sourceActivities,
                sourceSteps: item.sourceSteps, sourceIncidental: nil,
                sharesSourcePeriod: item.sourceActivities?.contains { name, numbers in
                    lookup[name].map { numbers.count < ActivityFragment.count(in: $0) } ?? false
                }, noClearActivity: noClearActivity ? true : nil, sourceRevisions: Dictionary(uniqueKeysWithValues: item.sourceMemories.compactMap { name in lookup[name].map { (name, $0.revision) } }),
                taskID: item.taskID, taskTitle: item.taskTitle, isPreferredTimelineTitle: item.isPreferredTimelineTitle))
        }
        for item in narrative.items {
            guard !item.sourceMemories.contains(where: { lookup[$0]?.generationFailed == true }) else { continue }
            covered.formUnion(item.sourceMemories)
            appendNarrative(item)
        }
        for entry in index.entries where entry.granularity == "10min" && !covered.contains(entry.id) && entry.applications != ["com.apple.loginwindow"] {
            let start = away.activityStart(for: entry)
            byDay[date.string(from: start), default: []].append(TrayTimelineItem(
                id: entry.id, timestamp: start, title: entry.title, summary: entry.summary,
                apps: entry.applications, isNarrative: false, memoryFiles: [entry.fileURL],
                coveredCount: 1, eventCount: nil, endTimestamp: away.activityEnd(for: entry),
                noClearActivity: entry.noClearActivity ? true : nil))
        }
        let existingIDs = Set(byDay.values.flatMap { $0 }.map(\.deletionID))
            .union(narrative.items.flatMap { ($0.previousIDs ?? []).map { "narrative:" + $0 } })
        for item in restored where !existingIDs.contains(item.deletionID) {
            if item.isNarrative {
                var restoredItem = ActivityNarrative.Item(id: item.id, timestamp: item.timestamp,
                    title: item.title, summary: item.summary, apps: item.apps,
                    sourceMemories: item.memoryFiles.map(\.lastPathComponent))
                restoredItem.taskID = item.taskID
                restoredItem.taskTitle = item.taskTitle
                restoredItem.isPreferredTimelineTitle = item.isPreferredTimelineTitle
                restoredItem.sourceActivities = item.sourceActivities
                restoredItem.sourceSteps = item.sourceSteps
                restoredItem.sourceIncidental = item.sourceIncidental
                let restoredNarrative = ActivityNarrative(items: [restoredItem])
                    .separatingAwayPeriods(index: index, away: away, mode: mode)
                restoredNarrative.items.forEach(appendNarrative)
            } else { byDay[date.string(from: item.timestamp), default: []].append(item) }
        }
        return byDay.keys.sorted(by: >).map { TrayTimelineGroup(day: $0, items: byDay[$0]!) }
    }
}

/// 界面刷新请求合并：运行中最多保留一次后续刷新。
public struct TrayRefreshState: Sendable {
    private var loading = false
    private var pending = false
    public init() {}
    public mutating func request() -> Bool {
        if loading { pending = true; return false }
        loading = true
        return true
    }
    public mutating func finished() -> Bool {
        if pending { pending = false; return true }
        loading = false
        return false
    }
    public mutating func cancel() { loading = false; pending = false }
}
