import SwiftUI
import UniformTypeIdentifiers

// Pair + sync from a real ring: paste the auth key (exported on the desktop), connect
// over BLE, drain history into the writable DB. BLE only works on a physical device.
struct SyncView: View {
    @ObservedObject var ring: RingSync
    let onSynced: (SyncReport) -> Void
    let onReset: () -> Void
    let device: Device?
    @Environment(\.dismiss) private var dismiss
    @State private var key: String
    @ObservedObject private var diag = RingDiag.shared
    @ObservedObject private var store = DiagStore.shared
    @State private var diagnosticFile: URL?
    @State private var showKey = false
    @State private var clockReport: String?
    @State private var confirmReset = false
    @State private var confirmWipeRing = false
    @State private var showRestorePicker = false
    @State private var restoreNote: String?
    @Environment(\.colorScheme) private var colorScheme
    @State private var connectionSetupFirst: Bool
    @State private var showConnectionSettings: Bool

    init(ring: RingSync, onSynced: @escaping (SyncReport) -> Void,
         onReset: @escaping () -> Void, device: Device? = nil) {
        self.ring = ring
        self.onSynced = onSynced
        self.onReset = onReset
        self.device = device
        let savedKey = Keychain.loadKey() ?? ""
        let needsSetup = !Self.keyIsValid(savedKey)
        _key = State(initialValue: savedKey)
        _connectionSetupFirst = State(initialValue: needsSetup)
        _showConnectionSettings = State(initialValue: needsSetup)
    }

    @FocusState private var keyFocused: Bool

    /// Validate the chosen file before it replaces anything: a truncated download or
    /// the wrong file entirely must not destroy a working database.
    private func restore(from result: Result<[URL], Error>) -> String {
        guard case .success(let urls) = result, let picked = urls.first else { return "Restore cancelled." }
        let scoped = picked.startAccessingSecurityScopedResource()
        defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent("restore-candidate.db")
        do {
            try? FileManager.default.removeItem(at: staging)
            try FileManager.default.copyItem(at: picked, to: staging)
        } catch { return "Could not read that file: \(error.localizedDescription)" }

        do {
            let verdict = try databaseIntegrity(dbPath: staging.path)
            guard verdict.lowercased().contains("ok") else {
                return "That file is not a healthy database (\(verdict)). Nothing changed."
            }
        } catch { return "That file is not an Open Oura backup. Nothing changed." }

        do {
            try DB.resetWritableStore()
            try FileManager.default.copyItem(at: staging, to: DB.url)
            try? FileManager.default.removeItem(at: staging)
        } catch { return "Restore failed midway: \(error.localizedDescription)" }
        return "Restored. The next sync continues from where the backup left off."
    }

    private var validKey: Bool { Self.keyIsValid(key) }

    private static func keyIsValid(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.utf8.count == 32 && trimmed.utf8.allSatisfy {
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if ring.connectionIssue != nil || ring.busy || !ring.status.isEmpty { syncStatus }
                    if ring.busy {
                        connection
                        connectionSettings
                    } else if hasKnownDevice {
                        if connectionSetupFirst {
                            connectionSettings
                            connection
                        } else {
                            connection
                            connectionSettings
                        }
                    } else {
                        setupCard
                        connection
                    }
                    support
                    BuildStamp()
                }
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 32)
                .readableContentWidth()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Obs.paper)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Obs.ink)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { keyFocused = false }
                }
            }
            .alert("Reset local sync data?", isPresented: $confirmReset) {
                Button("Cancel", role: .cancel) {}
                Button("Reset local data", role: .destructive) {
                    Task { if await ring.resetLocalDatabase() { onReset() } }
                }
            } message: {
                Text("This removes the synced data on this iPhone. Your next sync will download the history still available on your ring.")
            }
            .alert("Factory-reset \(ring.knownSerial ?? "the ring")?", isPresented: $confirmWipeRing) {
                Button("Cancel", role: .cancel) {}
                Button("Erase the ring", role: .destructive) {
                    let serial = ring.knownSerial ?? ""
                    let current = key
                    Task {
                        if await ring.factoryReset(keyHex: current, confirmSerial: serial) {
                            key = ""
                            showKey = false
                        }
                    }
                }
            } message: {
                Text("Erases the ring's pairing key, its Bluetooth bonds, any events it hasn't sent yet, and your stored body profile. Sync first if you want those events. This cannot be undone — but the ring stays yours: pair it again right here afterwards.")
            }
        }
        .tint(Obs.accent)
        // Sync belongs to RingSync and continues when this panel is dismissed.
        .sheet(isPresented: Binding(get: { diagnosticFile != nil }, set: { if !$0 { diagnosticFile = nil } })) {
            if let diagnosticFile { DiagnosticsShare(url: diagnosticFile) }
        }
        .fileImporter(isPresented: $showRestorePicker,
                      allowedContentTypes: [.data],
                      allowsMultipleSelection: false) { result in
            restoreNote = restore(from: result)
            if restoreNote?.hasPrefix("Restored") == true { onReset() }
        }
        .presentationDragIndicator(.visible)
    }

    private var hasKnownDevice: Bool {
        ring.knownSerial != nil || device?.serial != nil
    }

    private var isPaired: Bool { hasKnownDevice && validKey }

    private var header: some View {
        VStack(spacing: 13) {
            TitaniumRingIllustration()
                .frame(width: 154, height: 150)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(hasKnownDevice ? "Your ring" : "Pair your ring")
                    .font(.largeTitle.weight(.bold)).tracking(-1)
                    .foregroundStyle(Obs.ink)
            }
            if hasKnownDevice {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { batteryLabel; syncStamp }
                    VStack(spacing: 8) { batteryLabel; syncStamp }
                }
                .padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 2).padding(.bottom, 4)
    }

    private var batteryLabel: some View {
        HStack(spacing: 6) {
            Image(systemName: batterySymbol).foregroundStyle(batteryTone)
            Text(device?.battery_pct.map { "\($0)% battery" } ?? "Battery unavailable")
                .foregroundStyle(Obs.ink2)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 11).padding(.vertical, 8)
        .background(Obs.surface, in: Capsule())
        .accessibilityElement(children: .combine)
    }

    private var batterySymbol: String {
        guard let battery = device?.battery_pct else { return "battery.0percent" }
        return battery > 75 ? "battery.100percent" : battery > 40 ? "battery.75percent" : battery > 15 ? "battery.25percent" : "battery.0percent"
    }

    private var batteryTone: Color {
        guard let battery = device?.battery_pct else { return Obs.muted }
        return battery <= 15 ? Obs.bad : Obs.activity
    }

    @ViewBuilder private var syncStamp: some View {
        if let date = ring.lastSuccessfulSyncAt {
            Text("Synced \(date.formatted(.relative(presentation: .named)))")
                .font(.caption).foregroundStyle(Obs.muted)
        } else if let synced = device?.synced {
            Text("Synced \([synced, device?.synced_hm].compactMap { $0 }.joined(separator: " · "))")
                .font(.caption).foregroundStyle(Obs.muted)
                .multilineTextAlignment(.center)
        } else {
            Text("No sync recorded").font(.caption).foregroundStyle(Obs.muted)
        }
    }

    private var connectionSettings: some View {
        DisclosureGroup(isExpanded: $showConnectionSettings) {
            VStack(alignment: .leading, spacing: 18) {
                preparation
                if !ring.busy { pairingKey }
                if let serial = ring.knownSerial ?? device?.serial {
                    Label(serial, systemImage: "number")
                        .font(.caption.monospaced()).foregroundStyle(Obs.muted)
                        .textSelection(.enabled)
                }
                if let firmware = device?.firmware {
                    Text("Firmware \(firmware)")
                        .font(.caption).foregroundStyle(Obs.muted)
                }
            }
            .padding(.top, 16)
        } label: {
            Label("Bluetooth & pairing", systemImage: "antenna.radiowaves.left.and.right")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Obs.ink)
        }
        .padding(17)
        .background(Obs.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityIdentifier("ring-bluetooth")
    }

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 17) {
            Label("Bluetooth & pairing", systemImage: "antenna.radiowaves.left.and.right")
                .font(.headline).foregroundStyle(Obs.ink)
            preparation
            if !ring.busy { pairingKey }
        }
        .accessibilityIdentifier("ring-bluetooth")
        .padding(18)
        .background(Obs.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var preparation: some View {
        VStack(alignment: .leading, spacing: 12) {
            setupRow(icon: "bolt", title: "Put the ring on its charger, next to this iPhone", detail: nil)
            setupRow(icon: "antenna.radiowaves.left.and.right", title: "Free the Bluetooth link",
                     detail: "Turn Bluetooth off on other phones running the Oura app.")
        }
    }

    private func setupRow(icon: String, title: String, detail: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(Obs.muted)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Obs.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail).font(.footnote).foregroundStyle(Obs.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var pairingKey: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Group {
                    if showKey { TextField("Paste your pairing key", text: $key) }
                    else { SecureField("Paste your pairing key", text: $key) }
                }
                .font(.system(.subheadline, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($keyFocused)
                .accessibilityLabel("Pairing key")
                .disabled(ring.busy)
                Button { showKey.toggle() } label: {
                    Image(systemName: showKey ? "eye.slash" : "eye")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(showKey ? "Hide pairing key" : "Show pairing key")
            }
            .foregroundStyle(Obs.ink)
            .padding(.leading, 14)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .background(Obs.rule.opacity(0.25), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(keyFocused ? Obs.muted : Obs.rule))
            if !key.isEmpty && !validKey {
                Text("Use all 32 characters: numbers 0–9 and letters A–F.")
                    .font(.footnote)
                    .foregroundStyle(Obs.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            pairReset
        }
    }

    /// Adopt a factory-reset ring without a computer: mint the key on this iPhone.
    private var pairReset: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                keyFocused = false
                Task { if let minted = await ring.pair() { key = minted } }
            } label: {
                (Text("No key? ").foregroundStyle(Obs.ink2)
                 + Text("Pair a factory-reset ring").foregroundStyle(Obs.ink).underline())
                    .font(.footnote)
            }
            .buttonStyle(.plain)
            .disabled(ring.busy)
            Text("Write the new key down: it cannot be read back from the ring.")
                .font(.footnote)
                .foregroundStyle(Obs.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var syncStatus: some View {
        if ring.busy || !ring.status.isEmpty {
            HStack(alignment: .top, spacing: 12) {
                if ring.busy {
                    ProgressView().tint(Obs.ink).frame(width: 24, height: 24)
                } else {
                    Image(systemName: ring.lastReport != nil ? "checkmark.circle" : "info.circle")
                        .font(.title3)
                        .foregroundStyle(ring.lastReport != nil ? Obs.good : Obs.ink2)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(ring.busy ? "Sync in progress" : (ring.connectionIssue ?? (ring.lastReport != nil ? "Your ring is up to date" : "Sync status")))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Obs.ink)
                    Text(ring.status)
                        .font(.subheadline).foregroundStyle(Obs.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    if ring.busy {
                        Text("Keep the app open. If the connection drops, sync resumes automatically.")
                            .font(.footnote).foregroundStyle(Obs.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Obs.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 16) {
            if ring.busy {
                Button { ring.pause() } label: {
                    Label("Pause sync", systemImage: "pause")
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(Obs.ink)
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Obs.rule))
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    keyFocused = false
                    Task {
                        if let report = await ring.run(keyHex: key) { onSynced(report) }
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text(isPaired ? "Sync now" : "Connect & sync")
                    }
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .foregroundStyle(validKey ? (colorScheme == .dark ? Obs.paper : Color.white) : Obs.muted)
                    .background(validKey ? Obs.accent : Obs.rule, in: RoundedRectangle(cornerRadius: 17))
                }
                .buttonStyle(.plain)
                .disabled(!validKey)
                Text(!validKey ? "Add a valid key in Bluetooth & pairing to connect." : isPaired ? "Keep your ring nearby while it syncs." : "Your first sync may take a few minutes.")
                    .font(.footnote).foregroundStyle(Obs.muted)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // Help & diagnostics: one quiet card of grouped rows instead of nested disclosures.
    // Everyday actions first, the technical transcript one tap deeper, destructive last.
    private var support: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Help & diagnostics")
                    .font(.title3.weight(.bold)).foregroundStyle(Obs.ink)
                Spacer()
                Text(appVersion).font(Obs.mono(11)).foregroundStyle(Obs.muted)
            }
            VStack(spacing: 0) {
                SupportRow(icon: "arrow.down.doc", title: "Export data",
                           detail: ring.exportStatus ?? "One file with every synced event",
                           disabled: ring.busy || ring.exportStatus != nil) {
                    Task { if let url = await ring.exportRawDatabase() { diagnosticFile = url } }
                }
                SupportDivider()
                NavigationLink {
                    ResearchExportView()
                } label: {
                    SupportRowLabel(icon: "tablecells", title: "Research export",
                                    detail: "Every heart beat and movement as CSV", trailing: "chevron.right")
                }
                .buttonStyle(.plain)
                SupportDivider()
                SupportRow(icon: "arrow.up.doc", title: "Restore from a backup",
                           detail: restoreNote ?? "Replaces what this iPhone holds",
                           disabled: ring.busy) { showRestorePicker = true }
                SupportDivider()
                NavigationLink {
                    RawDataView()
                } label: {
                    SupportRowLabel(icon: "waveform.path.ecg", title: "Raw data & charts",
                                    detail: "Every event the ring sent", trailing: "chevron.right")
                }
                .buttonStyle(.plain)
                SupportDivider()
                NavigationLink {
                    TechnicalReportsView(clockReport: $clockReport,
                                         checkDisabled: ring.busy,
                                         onCheck: { Task { await ring.checkDatabase() } },
                                         onShare: {
                                             Task {
                                                 let url = await Task.detached { DiagStore.shared.exportFile() }.value
                                                 if let url { diagnosticFile = url }
                                             }
                                         })
                } label: {
                    SupportRowLabel(icon: "doc.text.magnifyingglass", title: "Technical reports",
                                    detail: technicalSummary, trailing: "chevron.right")
                }
                .accessibilityIdentifier("ring-technical")
                .buttonStyle(.plain)
            }
            .background(Obs.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            VStack(spacing: 0) {
                SupportRow(icon: "trash", title: "Reset local sync data",
                           detail: "The next sync fetches it again",
                           tint: Obs.alert, disabled: ring.busy) { confirmReset = true }
                SupportDivider()
                SupportRow(icon: "exclamationmark.triangle", title: "Factory-reset the ring",
                           detail: ring.knownSerial == nil
                               ? "Available after the first sync"
                               : "Wipes the ring. Pair it again afterwards",
                           tint: Obs.alert,
                           disabled: ring.busy || ring.knownSerial == nil || !validKey) { confirmWipeRing = true }
            }
            .background(Obs.alert.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Obs.alert.opacity(0.18)))
        }
    }

    private var appVersion: String {
        // The plain swiftc simulator build ships Info.plist with unexpanded $(…) values.
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        guard !short.isEmpty, !short.contains("$(") else { return "" }
        return build.isEmpty || build.contains("$(") ? "v\(short)" : "v\(short) (\(build))"
    }

    private var technicalSummary: String {
        var parts: [String] = []
        if !store.incidents.isEmpty { parts.append("\(store.incidents.count) incidents") }
        if !store.sessions.isEmpty { parts.append("\(store.sessions.count) sessions") }
        if diag.totalLines > 0 { parts.append("\(diag.totalLines) log lines") }
        return parts.isEmpty ? "Ring clock, incidents and the live log" : parts.joined(separator: " · ")
    }
}

/// One tappable row of the Help & diagnostics card.
private struct SupportRow: View {
    let icon: String
    let title: String
    let detail: String
    var tint: Color = Obs.ink
    var disabled = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            SupportRowLabel(icon: icon, title: title, detail: detail, tint: tint, trailing: nil)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }
}

private struct SupportRowLabel: View {
    let icon: String
    let title: String
    let detail: String
    var tint: Color = Obs.ink
    let trailing: String?
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(tint == Obs.ink ? Obs.accent : tint)
                .frame(width: 36, height: 36)
                .background((tint == Obs.ink ? Obs.accent : tint).opacity(0.09), in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(tint)
                Text(detail).font(.footnote).foregroundStyle(Obs.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let trailing {
                Image(systemName: trailing).font(.system(size: 12, weight: .semibold)).foregroundStyle(Obs.muted)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

private struct SupportDivider: View {
    var body: some View { Rectangle().fill(Obs.rule).frame(height: 0.6).padding(.leading, 60) }
}

/// The technical transcript on its own page: ring clock anchors, recorded incidents,
/// previous sessions and the live log, each with a copy action.
private struct TechnicalReportsView: View {
    @Binding var clockReport: String?
    var checkDisabled: Bool = false
    var onCheck: () -> Void = {}
    var onShare: () -> Void = {}
    @ObservedObject private var diag = RingDiag.shared
    @ObservedObject private var store = DiagStore.shared
    @State private var copied: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 9) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.title2).foregroundStyle(Obs.accent)
                        .frame(width: 54, height: 54)
                        .background(Obs.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 17))
                    Text("Technical reports")
                        .font(.largeTitle.weight(.bold)).tracking(-1).foregroundStyle(Obs.ink)
                }
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    Button { onShare() } label: {
                        Label("Share report", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1).minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Obs.surface, in: RoundedRectangle(cornerRadius: 15))
                    }
                    Button { onCheck() } label: {
                        Label("Check data", systemImage: "externaldrive")
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1).minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Obs.surface, in: RoundedRectangle(cornerRadius: 15))
                    }
                    .disabled(checkDisabled)
                }
                .buttonStyle(.plain).foregroundStyle(Obs.ink)
                section("Ring clock", copy: clockReport) {
                    Text(clockReport ?? "No summary rendered yet.")
                        .font(.caption.monospaced()).foregroundStyle(clockReport == nil ? Obs.muted : Obs.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                section("Incidents · \(store.incidents.count)", copy: nil) {
                    if store.incidents.isEmpty {
                        Text("No incidents recorded.").font(.caption).foregroundStyle(Obs.muted)
                    }
                    ForEach(store.incidents.prefix(8)) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(item.title).font(.caption.weight(.medium)).foregroundStyle(Obs.ink)
                                Spacer()
                                Text(item.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                                    .font(.caption2).foregroundStyle(Obs.muted)
                            }
                            Text(item.preview).font(.caption.monospaced()).foregroundStyle(Obs.ink2)
                                .lineLimit(5).frame(maxWidth: .infinity, alignment: .leading)
                            copyButton("incident-\(item.id)", text: item.body)
                        }
                        .padding(10)
                        .background(Obs.paper.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                if !store.sessions.isEmpty {
                    section("Previous sessions · \(store.sessions.count)", copy: nil) {
                        ForEach(store.sessions.prefix(4)) { item in
                            HStack {
                                Text(item.title).font(.caption.monospaced()).foregroundStyle(Obs.ink2)
                                Spacer()
                                copyButton("session-\(item.id)", text: item.body)
                            }
                        }
                    }
                }
                section("Current session · \(diag.totalLines) lines", copy: nil) {
                    HStack {
                        Spacer()
                        Button(copied == "summary" ? "Copied" : "Copy summary") {
                            Task {
                                let text = await Task.detached { DiagStore.shared.exportSummary() }.value
                                UIPasteboard.general.string = text
                                flash("summary")
                            }
                        }
                        .font(.caption.weight(.medium)).foregroundStyle(Obs.accent).frame(minWidth: 44, minHeight: 44)
                    }
                    if diag.totalLines > 0 {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(Array(diag.tail.enumerated()), id: \.offset) { _, line in
                                    Text(line).font(.caption2.monospaced()).foregroundStyle(Obs.ink2)
                                        .lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(8)
                        }
                        .defaultScrollAnchor(.bottom)
                        .frame(maxHeight: 260)
                        .background(Obs.paper.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                    } else {
                        Text("Nothing logged yet.").font(.caption).foregroundStyle(Obs.muted)
                    }
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 20)
            .readableContentWidth()
        }
        .background(Obs.paper)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task { if clockReport == nil { clockReport = await Task.detached { ClockReport.text() }.value } }
    }

    private func section<Content: View>(_ title: String, copy: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline).foregroundStyle(Obs.ink)
                Spacer()
                if let copy { copyButton(title, text: copy) }
            }
            content()
        }
        .padding(14)
        .background(Obs.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func copyButton(_ id: String, text: String) -> some View {
        Button(copied == id ? "Copied" : "Copy") {
            UIPasteboard.general.string = text
            flash(id)
        }
        .font(.caption.weight(.medium)).foregroundStyle(Obs.accent).frame(minWidth: 44, minHeight: 44)
    }

    private func flash(_ id: String) {
        copied = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if copied == id { copied = nil } }
    }
}

/// Human-readable rendering of the shared brain's `clock` block (per-boot ring clock
/// anchors), from the last rendered summary. Shown in Technical reports and appended
/// to the shared diagnostic report so a misdated night can be diagnosed remotely.
enum ClockReport {
    static func text() -> String? {
        guard let clock = SummaryCache.load()?.clock else { return nil }
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd HH:mm"; fmt.timeZone = .current
        let day = { (unix: Int64?) -> String in unix.map { fmt.string(from: Date(timeIntervalSince1970: Double($0))) } ?? "–" }
        var lines: [String] = []
        for (i, e) in clock.epochs.enumerated() {
            let sources = (e.anchor_sources ?? []).joined(separator: ",")
            lines.append("boot \(i + 1): ds \(e.min_ds ?? 0)…\(e.max_ds ?? 0) (\(e.span_h ?? 0)h) synced \(day(e.capture_min))…\(day(e.capture_max)) anchors=\(e.anchors ?? 0)\(sources.isEmpty ? "" : " [\(sources)]") latest=\(day(e.latest_anchor_unix))")
        }
        for n in clock.undated_nights {
            lines.append("undated night: ds \(n.start_ds ?? 0)…\(n.end_ds ?? 0) \(n.in_bed_h ?? 0)h captured \(day(n.captured_unix)) (\(n.source ?? "?"))")
        }
        lines.append(contentsOf: clock.warnings.map { "warning: \($0)" })
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}

struct DiagnosticsShare: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct TitaniumRingIllustration: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Ellipse()
                .fill(Obs.accent.opacity(colorScheme == .dark ? 0.18 : 0.09))
                .frame(width: 138, height: 112)
                .blur(radius: 16)
                .offset(y: 12)
            Ellipse()
                .fill(Color.black.opacity(colorScheme == .dark ? 0.3 : 0.12))
                .frame(width: 94, height: 17)
                .blur(radius: 8)
                .offset(x: 9, y: 56)
            ZStack {
                TitaniumBand()
                    .fill(LinearGradient(colors: [.init(white: 0.19), .init(white: 0.42), .init(white: 0.16)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing),
                          style: FillStyle(eoFill: true))
                    .offset(x: 6, y: 8)
                TitaniumBand()
                    .fill(AngularGradient(stops: [
                        .init(color: .init(white: 0.92), location: 0),
                        .init(color: .init(white: 0.40), location: 0.12),
                        .init(color: .init(white: 0.85), location: 0.25),
                        .init(color: .init(white: 0.27), location: 0.40),
                        .init(color: .init(white: 0.67), location: 0.54),
                        .init(color: .init(white: 0.96), location: 0.68),
                        .init(color: .init(white: 0.35), location: 0.84),
                        .init(color: .init(white: 0.92), location: 1)
                    ], center: .center), style: FillStyle(eoFill: true))
                TitaniumBand()
                    .stroke(.white.opacity(0.45), lineWidth: 0.8)
                Ellipse()
                    .stroke(LinearGradient(colors: [.black.opacity(0.7), .white.opacity(0.7), .black.opacity(0.4)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2)
                    .frame(width: 70, height: 89)
                    .offset(x: 1, y: 1)
                Ellipse()
                    .trim(from: 0.51, to: 0.91)
                    .stroke(.white.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .frame(width: 112, height: 129)
                Circle()
                    .fill(Color(red: 0.2, green: 0.38, blue: 0.35))
                    .frame(width: 5, height: 5)
                    .overlay(Circle().stroke(.black.opacity(0.7), lineWidth: 1))
                    .offset(x: -27, y: 11)
                Circle()
                    .fill(Color(red: 0.38, green: 0.22, blue: 0.21))
                    .frame(width: 4, height: 4)
                    .overlay(Circle().stroke(.black.opacity(0.7), lineWidth: 1))
                    .offset(x: -26, y: -9)
            }
            .frame(width: 116, height: 134)
            .rotationEffect(.degrees(-24))
        }
    }
}

private struct TitaniumBand: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addEllipse(in: rect.insetBy(dx: 1, dy: 1))
        path.addEllipse(in: rect.insetBy(dx: rect.width * 0.20, dy: rect.height * 0.17))
        return path
    }
}
