import SwiftUI

// The SwiftUI screens for OuraApp. Data types live in Models.swift, the model/FFI
// orchestration in Core.swift, the reusable charts/cells in Components.swift, and the
// full-page sleep/activity reports in Reports.swift.
// SIBLING CLIENT: the web dashboard (dashboard/web/app.js) renders the SAME summary
// JSON — a user-facing change here usually belongs there too (docs/clients.md).

// "show all days" → a page listing every day; tap one for its full report.
struct AllDaysView: View {
    let s: Summary
    @Environment(\.dayAnalysis) private var analysis
    @Environment(\.dismiss) private var dismiss

    private static let ymd: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    private static let month: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "MMMM yyyy"; return f
    }()
    private static let weekday: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "EEE"; return f
    }()
    private static let number: NumberFormatter = { let f = NumberFormatter(); f.numberStyle = .decimal; return f }()

    /// Days grouped by month, newest first, keeping the summary's own order.
    private func groups(_ days: [String]) -> [(title: String, days: [String])] {
        var out: [(String, [String])] = []
        for day in days {
            let title = Self.ymd.date(from: day).map { Self.month.string(from: $0) } ?? "undated"
            if let last = out.last, last.0 == title { out[out.count - 1].1.append(day) }
            else { out.append((title, [day])) }
        }
        return out.map { (title: $0.0, days: $0.1) }
    }

    var body: some View {
        let s = analysis?.summary ?? s
        NavigationStack {
            ZStack {
                Obs.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(groups(s.days), id: \.title) { group in
                            Text(group.title.uppercased()).font(Obs.mono(10, .medium)).tracking(1.4)
                                .foregroundStyle(Obs.muted)
                                .padding(.top, 22).padding(.bottom, 8)
                            ForEach(group.days, id: \.self) { day in
                                NavigationLink { DayReportView(s: s, day: day, tab: .sleep) } label: { row(s, day) }
                                    .buttonStyle(.plain)
                                if day != group.days.last { Rectangle().fill(Obs.rule).frame(height: 1) }
                            }
                        }
                    }
                    .padding(.horizontal, 24).padding(.bottom, 24)
                }
            }
            .navigationTitle("All days")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }

    @ViewBuilder private func row(_ s: Summary, _ day: String) -> some View {
        let date = Self.ymd.date(from: day)
        let night = s.night(forDay: day)
        let stat = s.activity_daily[day]
        HStack(spacing: 12) {
            // weekday over day-of-month, a fixed column so the rows line up
            VStack(alignment: .leading, spacing: 1) {
                Text(date.map { Self.weekday.string(from: $0).lowercased() } ?? "")
                    .font(Obs.mono(9)).tracking(0.8).foregroundStyle(Obs.muted)
                Text(String(day.suffix(2))).font(Obs.mono(17, .medium)).foregroundStyle(Obs.ink).monospacedDigit()
            }
            .frame(width: 36, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(night?.in_bed_h.map { String(format: "%.1fh", $0) } ?? "–")
                        .font(Obs.mono(12, .medium)).foregroundStyle(night == nil ? Obs.muted : Obs.ink)
                    if let st = stat, let steps = st.steps {
                        Text("·").foregroundStyle(Obs.trace)
                        Text("\(Self.number.string(from: NSNumber(value: Int(steps))) ?? "0") steps")
                            .font(Obs.mono(12)).foregroundStyle(Obs.ink2)
                    }
                    if let st = stat, let kcal = st.active_kcal, kcal > 0 {
                        Text("·").foregroundStyle(Obs.trace)
                        Text("\(Int(kcal)) kcal").font(Obs.mono(12)).foregroundStyle(Obs.ink2)
                    }
                }
                if let n = night, n.hasHypnogram {
                    Hypnogram(stages: n.hypnogram!, height: 12)
                } else if let n = night, let start = n.start, let end = n.end {
                    Text("\(start) → \(end)").font(Obs.mono(10)).foregroundStyle(Obs.muted)
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(Obs.trace)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

/// The top-bar sync affordance doubles as a live status light and the entry point
/// to diagnostics. Motion stays quiet: one slow continuous turn only while BLE is
/// active.
private struct SyncIndicatorButton: View {
    @ObservedObject var ring: RingSync
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rotation = 0.0

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .stroke(Obs.rule, lineWidth: 0.8)
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(ring.busy ? Obs.ink : (ring.wasRecentlySynced ? Obs.good : Obs.ink2))
                    .rotationEffect(.degrees(rotation))
            }
            .frame(width: 31, height: 31)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ring.busy ? "Ring sync in progress" : "Ring sync and diagnostics")
        .accessibilityHint("Opens sync status, logs, and manual controls")
        .onAppear(perform: updateAnimation)
        .onChange(of: ring.busy) { _, _ in updateAnimation() }
        .onChange(of: reduceMotion) { _, _ in updateAnimation() }
    }

    private func updateAnimation() {
        if ring.busy && !reduceMotion {
            rotation = 0
            withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) {
                rotation = 360
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) { rotation = 0 }
        }
    }
}

enum AdaptiveNavigationLayout {
    struct Panes: Equatable {
        let overview: CGFloat
        let report: CGFloat
        let gap: CGFloat
    }

    static func panes(size: CGSize, folds: [CGRect], accessibility: Bool) -> Panes? {
        guard !accessibility else { return nil }
        let usable = size.width - 40
        let verticalFolds = folds.filter {
            $0.height > $0.width && $0.intersects(CGRect(origin: .zero, size: size))
        }
        if let first = verticalFolds.first {
            let fold = verticalFolds.dropFirst().reduce(first) { $0.union($1) }
            let leading = fold.minX - 20 - AdaptiveLayout.screenMargin
            let trailing = size.width - fold.maxX - 20 - AdaptiveLayout.screenMargin
            guard leading >= 320, trailing >= 360 else { return nil }
            return Panes(overview: leading, report: trailing,
                         gap: fold.width + AdaptiveLayout.screenMargin * 2)
        }
        guard usable >= 724 else { return nil }
        let overview = min(440, max(320, (usable - 24) * 0.44))
        return Panes(overview: overview, report: usable - overview - 24, gap: 24)
    }
}

// ── root ─────────────────────────────────────────────────────────────────────
struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var s: Summary? = SummaryCache.load()
    private enum Detail: Equatable {
        case report
        case vital(VitalKind)
    }

    private enum Selection: Equatable {
        case today(day: String?, report: DayAnalysisKind, detail: Detail?)
        case trends(kind: VitalKind, detail: Bool)
    }

    @State private var selection: Selection = .today(day: nil, report: .sleep, detail: nil)
    @State private var fullReport = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// QA hooks for `simctl launch … -openSync` / `-openDay YYYY-MM-DD [activity]`, so
    /// a screen can be captured without driving the UI. Ignored in normal launches.
    private func applyLaunchArguments() {
        let args = CommandLine.arguments
        if args.contains("-openSync") { showSync = true }
        if args.contains("-openAllDays") { showAllDays = true }
        if let index = args.firstIndex(of: "-openDay"), index + 1 < args.count {
            selection = .today(day: args[index + 1], report: args.contains("activity") ? .activity : .sleep, detail: .report)
        }
    }
    @State private var showAllDays = false
    @State private var showSync = false
    @State private var showProfile = false
    @State private var showSleepDebt = false
    @State private var loadGeneration = 0
    @State private var isRefreshingSummary = false
    @State private var automaticSyncRequested = false
    @State private var reloadPending = false
    @StateObject private var ring = RingSync()
    @StateObject private var modelProgress = ModelProgress()
    private func relAge(_ diff: Double) -> String {
        let a = abs((diff * 10).rounded() / 10)
        if diff < -0.05 { return "\(a) yr younger" }
        if diff > 0.05 { return "\(a) yr older" }
        return "in line"
    }
    private func localDay(_ date: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    private func displayedDayLabel(_ day: String, now: Date = Date()) -> String {
        if day == localDay(now) { return "today" }
        if let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now),
           day == localDay(yesterday) { return "yesterday" }
        return day
    }
    var body: some View {
        GeometryReader { geometry in
            let panes = AdaptiveNavigationLayout.panes(
                size: geometry.size, folds: geometry.foldDivisions(),
                accessibility: dynamicTypeSize.isAccessibilitySize)
            ZStack {
                Obs.paper.ignoresSafeArea()
                if let s {
                    if let panes, hasDetail(s) {
                        if fullReport {
                            VStack(spacing: 0) {
                                restoreSplitButton
                                detail(s, split: false)
                            }
                            .avoidingFold()
                        } else {
                            HStack(spacing: panes.gap) {
                                overview(s, split: true).frame(width: panes.overview)
                                detail(s, split: true)
                                    .frame(width: panes.report)
                                    .background(Obs.surface, in: RoundedRectangle(cornerRadius: 28))
                                    .clipShape(RoundedRectangle(cornerRadius: 28))
                            }
                            .padding(.horizontal, 20).padding(.vertical, 12)
                        }
                    } else if compactDetailIsVisible, hasDetail(s) {
                        detail(s, split: false).avoidingFold()
                    } else {
                        overview(s, split: false).avoidingFold()
                    }
                } else {
                    VStack(spacing: 20) {
                        header.padding(.horizontal, 24)
                        Spacer()
                        ProgressView().tint(Obs.accent)
                        Text("Loading your data…").font(Obs.prose(14)).foregroundStyle(Obs.muted)
                        Spacer()
                        tabBar
                    }
                    .avoidingFold()
                }
            }
        }
        .sheet(isPresented: $showAllDays) { if let s { AllDaysView(s: s) } }
        .onAppear(perform: applyLaunchArguments)
        .sheet(isPresented: $showSync) {
            SyncView(ring: ring, onSynced: refreshAfterSync, onReset: resetAndReload, device: s?.device)
        }
        .sheet(isPresented: $showProfile) { ProfileSettingsView(profile: s?.profile, onSaved: refreshDerivedData) }
        .sheet(isPresented: $showSleepDebt) { if let debt = s?.sleepDebt { SleepDebtDetail(debt: debt) } }
        #if TORCH
        .environment(\.dayAnalysis, DayAnalysisContext(summary: s,
            isBusy: isRefreshingSummary || ring.busy, refresh: refreshDayAnalysis))
        #endif
        .onAppear {
            requestAutomaticSync()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            requestAutomaticSync()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                requestAutomaticSync()
            } else if phase == .background {
                WorkCoordinator.shared.invalidateAnalysis()
            }
        }
    }

    private var compactDetailIsVisible: Bool {
        switch selection {
        case .today(_, _, let detail): return detail != nil
        case .trends(_, let detail): return detail
        }
    }

    private var isTrends: Bool {
        if case .trends = selection { return true }
        return false
    }

    private func selectedDay(_ s: Summary) -> String? {
        if case .today(let day, _, _) = selection { return day ?? s.days.first }
        return s.days.first
    }

    private func hasDetail(_ s: Summary) -> Bool {
        isTrends || selectedDay(s) != nil
    }

    private func openReport(_ kind: DayAnalysisKind, day: String) {
        selection = .today(day: day, report: kind, detail: .report)
    }

    private func openVital(_ kind: VitalKind) {
        if case .today(let day, let report, _) = selection {
            selection = .today(day: day, report: report, detail: .vital(kind))
        } else { selection = .trends(kind: kind, detail: true) }
    }

    private func backToOverview() {
        switch selection {
        case .today(_, let report, _): selection = .today(day: nil, report: report, detail: nil)
        case .trends(let kind, _): selection = .trends(kind: kind, detail: false)
        }
        fullReport = false
    }

    private var reportBinding: Binding<DayAnalysisKind> {
        Binding(get: {
            if case .today(_, let report, _) = selection { return report }
            return .sleep
        }, set: { report in
            if case .today(let day, _, _) = selection {
                selection = .today(day: day, report: report, detail: .report)
            }
        })
    }

    @ViewBuilder private func detail(_ s: Summary, split: Bool) -> some View {
        switch selection {
        case .today(_, _, .vital(let kind)), .trends(let kind, _):
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    if !split {
                        Button(action: backToOverview) { Image(systemName: "chevron.left") }
                            .accessibilityLabel("Back to overview")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    Text(kind.displayTitle).font(Obs.prose(22, .semibold))
                    Spacer(minLength: 0)
                    if split {
                        Button(action: expandDetail) { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                            .accessibilityLabel("Show full trend")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
                .foregroundStyle(Obs.ink).padding(.horizontal, 16).padding(.top, 8)
                VitalTrendView(s: s, kind: kind)
            }
        case .today:
            if let day = selectedDay(s) {
                DayReportView(s: s, day: day, selection: reportBinding, embedded: split,
                              onBack: split ? nil : backToOverview,
                              onExpand: split ? expandDetail : nil,
                              autoAnalyze: compactDetailIsVisible || fullReport)
            }
        }
    }

    private func expandDetail() {
        switch selection {
        case .today(let day, let report, let detail):
            selection = .today(day: day, report: report, detail: detail ?? .report)
        case .trends(let kind, _): selection = .trends(kind: kind, detail: true)
        }
        fullReport = true
    }

    private var restoreSplitButton: some View {
        HStack {
            Spacer()
            Button { fullReport = false } label: {
                Label("Show split view", systemImage: "rectangle.split.2x1")
                    .font(Obs.prose(14, .medium))
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .foregroundStyle(Obs.accent)
        }.padding(.horizontal, 16)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "circle.circle").font(.system(size: 22, weight: .medium)).foregroundStyle(Obs.accent)
            Text("Open Health").font(Obs.prose(16, .semibold)).foregroundStyle(Obs.ink)
            Spacer(minLength: 8)
            Button { showProfile = true } label: {
                Image(systemName: "person.crop.circle").font(.system(size: 22))
                    .foregroundStyle(Obs.ink2).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Profile and Apple Health settings")
            .accessibilityIdentifier("home-profile")
            SyncIndicatorButton(ring: ring) { showSync = true }
        }
        .buttonStyle(.plain)
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            tabButton("Today", icon: "house", selected: !isTrends && !showSync) {
                selection = .today(day: nil, report: selectedReport ?? .sleep, detail: nil)
                fullReport = false
            }
            tabButton("Trends", icon: "chart.bar", selected: isTrends && !showSync) {
                if !isTrends { selection = .trends(kind: .hrv, detail: false) }
                else { backToOverview() }
                fullReport = false
            }
            tabButton("Ring", icon: "circle.circle", selected: showSync) { showSync = true }
        }
        .padding(6)
        .background(Obs.surface, in: Capsule())
        .overlay { Capsule().stroke(Obs.rule.opacity(0.7), lineWidth: 1) }
        .shadow(color: .black.opacity(0.08), radius: 16, y: 6)
        .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 10)
    }

    private func tabButton(_ title: String, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 19, weight: selected ? .semibold : .regular))
                Text(title).font(Obs.prose(11, selected ? .semibold : .medium))
            }
            .foregroundStyle(selected ? Obs.accent : Obs.muted)
            .frame(minWidth: 68, minHeight: 48)
            .padding(.horizontal, 7)
            .background(selected ? Obs.accent.opacity(0.09) : .clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier("home-tab-\(title.lowercased())")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // re-read the DB after a sync brought in new events
    private func reload() {
        load(force: true, clearCurrent: true)
    }

    private func resetAndReload() {
        selection = .today(day: nil, report: .sleep, detail: nil)
        fullReport = false
        SummaryCache.clear()
        #if TORCH
        ModelCacheStore.clearAll()
        #endif
        reload()
    }

    /// Profile changes affect CVA and activity inference, but do not invalidate the
    /// summary already on screen. Keep the last complete result visible until every
    /// derived model has finished, avoiding a transient sleep-debt regression.
    private func refreshDerivedData() {
        load(force: true, clearCurrent: false)
    }

    /// New ring events invalidate every derived view. In particular this reruns AAD
    /// after the database transaction has completed, so newly accumulated movement
    /// cannot leave yesterday's activity sessions cached on screen.
    private func refreshAfterSync(_ report: SyncReport) {
        guard report.inserted > 0 else { return }
        load(force: true, clearCurrent: false)
    }

    private func requestAutomaticSync() {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        guard !automaticSyncRequested else { return }
        automaticSyncRequested = true
        Task {
            defer { automaticSyncRequested = false }
            _ = await ring.syncAutomaticallyIfNeeded()
            if WorkCoordinator.shared.available { load(force: true, clearCurrent: false) }
        }
    }

    #if TORCH
    @MainActor private func refreshDayAnalysis(_ request: DayAnalysisRequest) async -> String? {
        guard !isRefreshingSummary, !ring.busy, let previous = s else {
            return "Wait for sync and analysis to finish, then try again."
        }
        guard WorkCoordinator.shared.available else { return "Keep the app open to refresh analysis." }
        let run = WorkCoordinator.shared.newAnalysis()
        loadGeneration += 1
        let generation = loadGeneration
        isRefreshingSummary = true
        defer {
            if reloadPending {
                reloadPending = false
                load(force: true, clearCurrent: false)
            }
        }
        modelProgress.begin(generation)
        let progress = modelProgress.sink(generation)
        await WorkGate.shared.acquire()
        guard !run.isCancelled, WorkCoordinator.shared.available else {
            await WorkGate.shared.release()
            WorkCoordinator.shared.finishAnalysis(run)
            if generation == loadGeneration { isRefreshingSummary = false }
            return "Refresh paused. Keep the app open and try again."
        }
        IdleTimerLock.acquire("models")
        dlog("models", "refresh start day=\(request.day) kind=\(request.kind.rawValue) run=\(run.id)")
        let result: (summary: Summary, error: String?) = await withCheckedContinuation { completion in
            DispatchQueue.global(qos: .userInitiated).async {
                completion.resume(returning: run.perform {
                    Core.refreshAnalysis(previous, request: request, progress: progress)
                })
            }
        }
        let canPublish = generation == loadGeneration && !run.isCancelled && WorkCoordinator.shared.available
        if canPublish && result.error == nil {
            s = result.summary
            SummaryCache.save(result.summary)
            HealthExport.shared.push(result.summary)
        }
        if generation == loadGeneration {
            isRefreshingSummary = false
            modelProgress.report(generation, nil)
        }
        IdleTimerLock.release("models")
        WorkCoordinator.shared.finishAnalysis(run)
        await WorkGate.shared.release()
        dlog("models", "refresh end day=\(request.day) kind=\(request.kind.rawValue) cancelled=\(run.isCancelled)")
        return canPublish ? result.error : "Refresh paused. Keep the app open and try again."
    }
    #endif

    private func load(force: Bool = false, clearCurrent: Bool = false) {
        guard force || s == nil else { return }
        // Lifecycle notifications and sync completion can request the same load.
        // Queue one refresh instead of repeatedly cancelling its predecessor.
        guard !isRefreshingSummary else { reloadPending = true; return }
        let run = WorkCoordinator.shared.newAnalysis()
        loadGeneration += 1
        let generation = loadGeneration
        let previous = clearCurrent ? nil : s
        if clearCurrent { s = nil }
        isRefreshingSummary = true
        modelProgress.begin(generation)
        let progress = modelProgress.sink(generation)
        Task {
            defer {
                if reloadPending {
                    reloadPending = false
                    load(force: true, clearCurrent: false)
                }
            }
            modelProgress.report(generation, "Waiting for ring data")
            dlog("models", "waiting for work gate run=\(run.id)")
            await WorkGate.shared.acquire()
            guard !run.isCancelled, WorkCoordinator.shared.available else {
                await WorkGate.shared.release()
                WorkCoordinator.shared.finishAnalysis(run)
                if generation == loadGeneration { isRefreshingSummary = false; modelProgress.report(generation, "Analysis paused") }
                return
            }
            modelProgress.report(generation, "Reading ring data")
            IdleTimerLock.acquire("models")
            dlog("models", "start run=\(run.id)")
            let started = ProcessInfo.processInfo.systemUptime
            let full: Summary = await withCheckedContinuation { completion in
                DispatchQueue.global(qos: .userInitiated).async {
                    let summary = run.perform {
                        let base = Core.base()
                        #if TORCH
                        return base.error == nil && !run.isCancelled
                            ? Core.withModels(base, previous: previous, progress: progress) : base
                        #else
                        return base
                        #endif
                    }
                    completion.resume(returning: summary)
                }
            }
            if generation == loadGeneration {
                if !run.isCancelled, WorkCoordinator.shared.available {
                    if full.error == nil {
                        s = full
                        SummaryCache.save(full)
                        HealthExport.shared.push(full)
                    } else if s == nil { s = full }
                    modelProgress.report(generation, full.error == nil ? nil : "Couldn’t refresh data.")
                } else { modelProgress.report(generation, "Analysis paused") }
                isRefreshingSummary = false
            }
            dlog("models", "end run=\(run.id) cancelled=\(run.isCancelled) duration=\(Int(ProcessInfo.processInfo.systemUptime - started))s")
            IdleTimerLock.release("models")
            WorkCoordinator.shared.finishAnalysis(run)
            await WorkGate.shared.release()
        }
    }

    private func overview(_ s: Summary, split: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                overviewTitle(s)
                if ring.busy || isRefreshingSummary {
                    HStack(spacing: 9) {
                        ProgressView().controlSize(.small).tint(Obs.accent)
                        Text(ring.busy ? "Syncing ring" : (modelProgress.label ?? "Analyzing saved data"))
                            .font(Obs.prose(12)).foregroundStyle(Obs.muted)
                    }
                    .accessibilityAddTraits(.updatesFrequently)
                }
                if isTrends {
                    trendsOverview(s, split: split)
                } else if let error = s.error {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("No readings available").font(Obs.prose(22, .semibold)).foregroundStyle(Obs.ink)
                        Text(error).font(Obs.prose(14)).foregroundStyle(Obs.muted)
                        Button("Connect your ring") { showSync = true }
                            .buttonStyle(.borderedProminent).tint(Obs.accent)
                    }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Obs.surface, in: RoundedRectangle(cornerRadius: 24))
                } else {
                    if let day = selectedDay(s) {
                        TodayDashboard(s: s, day: day, selected: split ? selectedReport : nil,
                                       onReport: { openReport($0, day: day) }, onVital: openVital)
                        todayPreview(s, day: day)
                    } else {
                        Text("No daily readings yet. Sync your ring to get started.")
                            .font(Obs.prose(15)).foregroundStyle(Obs.muted)
                        Button("Sync your ring") { showSync = true }
                            .buttonStyle(.borderedProminent).tint(Obs.accent)
                    }
                    if let digest = s.digest {
                        Text(digest).font(Obs.prose(15)).foregroundStyle(Obs.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    healthDetails(s)
                }
                warningsAndDevice(s)
            }
            .padding(.horizontal, split ? 4 : 24).padding(.top, 8).padding(.bottom, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            tabBar
                .frame(maxWidth: .infinity)
                .background(LinearGradient(colors: [Obs.paper.opacity(0), Obs.paper, Obs.paper],
                                           startPoint: .top, endPoint: .center).ignoresSafeArea(edges: .bottom))
        }
    }

    private var selectedReport: DayAnalysisKind? {
        if case .today(_, let kind, let detail) = selection {
            if case .vital = detail { return nil }
            return kind
        }
        return nil
    }

    private func overviewTitle(_ s: Summary) -> some View {
        HStack(alignment: .center, spacing: 7) {
            VStack(alignment: .leading, spacing: 3) {
                Text(isTrends ? "Trends" : selectedDay(s).map { displayedDayLabel($0).capitalized } ?? "Today")
                    .font(Obs.prose(34, .bold)).foregroundStyle(Obs.ink)
                    .lineLimit(1).minimumScaleFactor(0.65)
                Text(isTrends ? "Your health over time" : selectedDay(s).map(dayDateLabel) ?? "Connect to get started")
                    .font(Obs.prose(13)).foregroundStyle(Obs.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button { showAllDays = true } label: {
                Image(systemName: "calendar").font(.system(size: 18))
                    .foregroundStyle(Obs.ink).frame(width: 44, height: 44)
                    .background(Obs.surface, in: Circle())
            }.accessibilityLabel("Show all days").accessibilityIdentifier("home-calendar")
            Button { showSync = true } label: {
                HStack(spacing: 5) {
                    if ring.busy { ProgressView().controlSize(.mini).tint(Obs.accent) }
                    else { Image(systemName: "circle.circle").font(.system(size: 18)) }
                    Text(s.device?.battery_pct.map { "\($0)%" } ?? "Ring")
                        .font(Obs.prose(12, .semibold))
                }
                .foregroundStyle((s.device?.battery_pct ?? 100) < 20 ? Obs.bad : Obs.ink)
                .padding(.horizontal, 10).frame(minHeight: 44)
                .fixedSize(horizontal: true, vertical: false)
                .background(Obs.surface, in: Capsule())
            }
            .accessibilityLabel(s.device?.battery_pct.map { "Ring battery \($0) percent. Open ring controls" } ?? "Open ring controls")
            .accessibilityIdentifier("home-ring-battery")
            .accessibilityValue(ring.busy ? "Sync in progress" : (ring.wasRecentlySynced ? "Recently synced" : "Open sync controls"))
            .accessibilityHint("Opens sync status, logs, and manual controls")
            Button { showProfile = true } label: {
                Image(systemName: "person.crop.circle").font(.system(size: 21))
                    .foregroundStyle(Obs.ink2).frame(width: 44, height: 44)
                    .background(Obs.surface, in: Circle())
            }
            .accessibilityLabel("Profile and Apple Health settings")
            .accessibilityIdentifier("home-profile")
        }.buttonStyle(.plain)
    }

    private func dayDateLabel(_ day: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: day) else { return day }
        formatter.locale = .current
        formatter.setLocalizedDateFormatFromTemplate("EEEMMMd")
        return formatter.string(from: date)
    }

    @ViewBuilder private func todayPreview(_ s: Summary, day: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let night = s.night(forDay: day) {
                Button { openReport(.sleep, day: day) } label: {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Text("Sleep stages").font(Obs.prose(13, .semibold))
                            Spacer()
                            Text("\(night.start ?? "–") – \(night.end ?? "–")").font(Obs.mono(10))
                        }
                        if night.hasHypnogram { Hypnogram(stages: night.hypnogram!, height: 26) }
                        else if let efficiency = night.efficiency {
                            Text("Sleep efficiency \(Int(efficiency))%")
                                .font(Obs.prose(12)).foregroundStyle(Obs.muted)
                        }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(Obs.ink2)
                Divider().overlay(Obs.rule)
            }
            Button { openReport(.activity, day: day) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Movement & sessions").font(Obs.prose(13, .semibold))
                        Spacer()
                        if let kcal = s.activity_daily[day]?.active_kcal {
                            Text("\(Int(kcal)) active kcal").font(Obs.mono(10))
                        }
                    }
                    MovementRidge(profile: s.activity_profile[day] ?? [])
                    ForEach(Array(s.workoutsOn(day).prefix(2))) { workout in
                        SessionRow(label: workout.label, durationMin: workout.durationMin, startHM: workout.startHM)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(Obs.ink2)
        }
        .padding(18)
        .background(Obs.surface, in: RoundedRectangle(cornerRadius: 24))
    }

    private func trendsOverview(_ s: Summary, split: Bool) -> some View {
        VStack(spacing: 14) {
            ForEach(VitalKind.allCases) { kind in
                Button { selection = .trends(kind: kind, detail: true) } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(kind.displayTitle).font(Obs.prose(16, .semibold)).foregroundStyle(Obs.ink)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(Obs.muted)
                        }
                        let readings = kind.series(in: s)
                        if let latest = readings.last {
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Text(kind.decimals > 0 ? String(format: "%.1f", latest.value) : "\(Int(latest.value.rounded()))")
                                    .font(Obs.prose(28, .semibold)).foregroundStyle(Obs.ink)
                                Text(kind.unit).font(Obs.prose(13)).foregroundStyle(Obs.muted)
                                Spacer()
                                Text(String(latest.date.suffix(5))).font(Obs.mono(10)).foregroundStyle(Obs.muted)
                            }
                            Sparkline(series: Array(readings.suffix(30).map(\.value)), accent: Obs.accent).frame(height: 44)
                        } else {
                            Text("No readings yet").font(Obs.prose(13)).foregroundStyle(Obs.muted)
                        }
                    }
                    .padding(20)
                    .background(Obs.surface, in: RoundedRectangle(cornerRadius: 24))
                    .overlay { RoundedRectangle(cornerRadius: 24).stroke(trendIsSelected(kind, split: split) ? Obs.accent : .clear, lineWidth: 1.5) }
                    .contentShape(RoundedRectangle(cornerRadius: 24))
                }.buttonStyle(.plain)
                .accessibilityIdentifier("trend-\(kind.rawValue)")
            }
        }
    }

    private func trendIsSelected(_ kind: VitalKind, split: Bool) -> Bool {
        if case .trends(let selected, _) = selection { return split && kind == selected }
        return false
    }

    @ViewBuilder private func healthDetails(_ s: Summary) -> some View {
        if let debt = s.sleepDebt {
            SleepDebtCard(debt: debt) { showSleepDebt = true }
        }
        if let radar = s.symptomRadar, radar.available {
            IllnessCard(illness: radar)
        }
        if s.cardio?.vascular_age != nil || s.fitness?.vo2max != nil {
            VStack(alignment: .leading, spacing: 14) {
                Text("Cardiovascular").font(Obs.prose(17, .semibold)).foregroundStyle(Obs.ink)
                if let cv = s.cardio, let age = cv.vascular_age {
                    ObsStat(label: "vascular age", value: String(format: "%.1f yr", age))
                    if let chronological = cv.chronological_age { ObsStat(label: "vs your age", value: relAge(age - chronological)) }
                    if let pwv = cv.pwv_ms { ObsStat(label: "pulse-wave velocity", value: String(format: "%.2f m/s", pwv)) }
                    if let segments = cv.segments { ObsStat(label: "segments analysed", value: "\(segments)") }
                }
                if let vo = s.fitness?.vo2max { ObsStat(label: "vo₂max estimate", value: String(format: "%.1f ml/kg/min", vo)) }
            }
            .padding(20).background(Obs.surface, in: RoundedRectangle(cornerRadius: 24))
        }
        if !s.days.isEmpty {
            Button { showAllDays = true } label: {
                HStack {
                    Label("All days", systemImage: "calendar")
                    Spacer()
                    Text("\(s.days.count)")
                    Image(systemName: "chevron.right")
                }.font(Obs.prose(14, .medium)).foregroundStyle(Obs.ink2)
                    .padding(18).background(Obs.surface, in: RoundedRectangle(cornerRadius: 22))
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder private func warningsAndDevice(_ s: Summary) -> some View {
        if let warnings = s.clock?.warnings, !warnings.isEmpty {
            ObsTag("ring clock", icon: "clock.badge.exclamationmark")
            ForEach(warnings, id: \.self) { warning in
                Text(warning).font(Obs.prose(12)).foregroundStyle(Obs.bad)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        if !s.modelErrors.isEmpty {
            ObsTag("on-device models", icon: "exclamationmark.triangle")
            ForEach(s.modelErrors, id: \.self) { error in
                Text(error).font(Obs.prose(12)).foregroundStyle(Obs.bad)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        VStack(alignment: .leading, spacing: 12) {
            Text("Device & data").font(Obs.prose(17, .semibold)).foregroundStyle(Obs.ink)
            ObsStat(label: "serial", value: s.device?.serial ?? "–")
            ObsStat(label: "firmware", value: s.device?.firmware ?? "–")
            ObsStat(label: "battery", value: s.device?.battery_pct.map { pct in
                s.device?.battery_recorded.map { "\(pct)% (\($0))" } ?? "\(pct)%"
            } ?? "–", accent: (s.device?.battery_pct ?? 100) < 20 ? Obs.bad : Obs.ink)
            if let raw = s.device?.raw_events ?? s.device?.total_events {
                ObsStat(label: "events", value: s.device?.decoded_events.map { "\(raw) raw · \($0) decoded" } ?? "\(raw)")
            }
            ObsStat(label: "synced", value: s.device.flatMap { device in
                device.synced.map { "\($0) \(device.synced_hm ?? "")" }
            } ?? "–")
            Button("Ring controls & diagnostics") { showSync = true }
                .font(Obs.prose(13, .medium)).foregroundStyle(Obs.accent)
        }
        .padding(20).background(Obs.surface, in: RoundedRectangle(cornerRadius: 24))
        BuildStamp(prefix: s.device?.days_of_data.map { span in
            let observed = s.device?.observed_days.map { " (\($0) observed)" } ?? ""
            return "\(String(format: "%.0f", span)) days\(observed) · \(s.device?.nights ?? s.nights.count) nights"
        })
    }

}

/// Which build is actually on this phone. A sideloaded app has no App Store version
/// to compare against, and a failed install looks exactly like a successful one — so
/// show the version, when this binary was signed, and when its free-account
/// certificate stops launching (7 days).
struct BuildStamp: View {
    var prefix: String? = nil
    private static let signedAt: Date? = {
        guard let path = Bundle.main.executableURL?.path,
              let attrs = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        return attrs[.modificationDate] as? Date
    }()

    private static let stampFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d HH:mm"
        return f
    }()

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return f
    }()

    private var line: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        var out = "Open Oura \(short) (\(build)) · \(coreVersion())"
        if let prefix { out = prefix + " · " + out }
        if let signed = Self.signedAt {
            out += " · built \(Self.stampFormat.string(from: signed))"
            if let expiry = Calendar.current.date(byAdding: .day, value: 7, to: signed) {
                let days = Calendar.current.dateComponents([.day], from: Date(), to: expiry).day ?? 0
                out += days < 0
                    ? " · signing expired"
                    : " · signing good to \(Self.dayFormat.string(from: expiry))"
            }
        }
        return out
    }

    var body: some View {
        Text(line)
            .font(Obs.mono(10))
            .foregroundStyle(Obs.muted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 6)
            .textSelection(.enabled)
    }
}

@main
struct OuraApp: App {
    init() { DiagStore.shared.bootstrap() }
    var body: some Scene { WindowGroup { RootView() } }
}
