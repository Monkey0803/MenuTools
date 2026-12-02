import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 剪贴板隐私设置：暂停记录与前台 App 排除规则。
struct ClipboardPrivacySettingsSection: View {
    @Bindable var historyService: ClipboardHistoryService
    @State private var snippetService = ClipboardSnippetService.shared
    @State private var autoSync = ClipboardAutoSyncService.shared
    @State private var keywordInput = ""
    @State private var archivePassphrase = ""
    @State private var archiveStatus: ClipboardArchiveOperationStatus?
    @State private var isArchiveOperationInProgress = false
    @State private var syncFilePath = UserDefaults.standard.string(forKey: ClipboardSyncSettings.filePathKey)
    @State private var pendingArchiveAction: ClipboardArchivePendingAction?
    @State private var conflictCopies: [URL] = []
    @State private var applicationPolicyBundleID = ""
    @State private var applicationPolicyRecord = true
    @State private var applicationPolicyAutoPaste = false
    @State private var applicationPolicyRetentionDays = 0
    @State private var applicationPolicyPasswordManagers = true
    @State private var applicationPolicyVerificationCodes = true
    @State private var applicationPolicyBankCards = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label(L("clipboard.privacy"), systemImage: "hand.raised")
                    .font(.headline)
                Spacer()
                Toggle(L("clipboard.pauseRecording"), isOn: Binding(
                    get: { historyService.isRecordingPaused },
                    set: { historyService.setRecordingPaused($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            Text(L("clipboard.pauseRecording.description"))
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            HStack(spacing: 8) {
                Text(L("clipboard.imageRecognition"))
                Spacer()
                Toggle(L("clipboard.imageRecognition"), isOn: Binding(
                    get: { historyService.isImageRecognitionEnabled },
                    set: { historyService.setImageRecognitionEnabled($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
            }

            Text(L("clipboard.imageRecognition.description"))
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            HStack {
                Text(L("clipboard.excludedApps"))
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button(L("clipboard.excludeApp"), action: chooseExcludedApplication)
            }

            Text(L("clipboard.excludedApps.description"))
                .font(.caption)
                .foregroundStyle(.secondary)

            if historyService.excludedBundleIDs.isEmpty {
                Text(L("clipboard.excludedApps.empty"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(historyService.excludedBundleIDs, id: \.self) { bundleID in
                    HStack(spacing: 8) {
                        excludedApplicationIcon(for: bundleID)
                            .frame(width: 18, height: 18)
                        Text(excludedApplicationName(for: bundleID))
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                        Button {
                            historyService.removeExcludedBundleID(bundleID)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help(L("clipboard.excludeApp.remove"))
                        .accessibilityLabel(L("clipboard.excludeApp.remove"))
                    }
                }
            }

            Divider()

            Text(L("clipboard.applicationPolicies"))
                .font(.subheadline.weight(.medium))
            Text(L("clipboard.applicationPolicies.description"))
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                TextField(L("clipboard.applicationPolicies.bundleID"), text: $applicationPolicyBundleID)
                    .textFieldStyle(.roundedBorder)
                Button(L("clipboard.applicationPolicies.save"), action: saveApplicationPolicy)
                    .disabled(applicationPolicyBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            HStack {
                Toggle(L("clipboard.applicationPolicies.record"), isOn: $applicationPolicyRecord)
                Toggle(L("clipboard.applicationPolicies.autoPaste"), isOn: $applicationPolicyAutoPaste)
                Picker(L("clipboard.applicationPolicies.retention"), selection: $applicationPolicyRetentionDays) {
                    Text(L("clipboard.unlimited")).tag(0)
                    Text(L("clipboard.retentionDaysValue", 1)).tag(1)
                    Text(L("clipboard.retentionDaysValue", 7)).tag(7)
                    Text(L("clipboard.retentionDaysValue", 30)).tag(30)
                }
            }
            HStack {
                Toggle(L("clipboard.sensitive.passwordManagers"), isOn: $applicationPolicyPasswordManagers)
                Toggle(L("clipboard.sensitive.verificationCodes"), isOn: $applicationPolicyVerificationCodes)
                Toggle(L("clipboard.sensitive.bankCards"), isOn: $applicationPolicyBankCards)
            }
            ForEach(historyService.applicationPolicies) { policy in
                HStack {
                    Text(policy.bundleID).font(.caption).lineLimit(1)
                    Spacer()
                    Text(policy.record == false ? L("clipboard.applicationPolicies.blocked") : L("clipboard.applicationPolicies.enabled"))
                        .font(.caption2).foregroundStyle(.secondary)
                    Button { historyService.removeApplicationPolicy(for: policy.bundleID) } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain)
                }
            }

            Text(L("clipboard.sensitiveRules"))
                .font(.subheadline.weight(.medium))
            Toggle(L("clipboard.sensitive.passwordManagers"), isOn: ruleBinding(\.passwordManagersEnabled))
            Toggle(L("clipboard.sensitive.verificationCodes"), isOn: ruleBinding(\.verificationCodesEnabled))
            Toggle(L("clipboard.sensitive.bankCards"), isOn: ruleBinding(\.bankCardsEnabled))

            HStack {
                Text(L("clipboard.sensitiveApps"))
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button(L("clipboard.sensitiveApps.add"), action: chooseSensitiveApplication)
            }
            Text(L("clipboard.sensitiveApps.description"))
                .font(.caption)
                .foregroundStyle(.secondary)
            if historyService.sensitiveRules.applicationBundleIDs.isEmpty {
                Text(L("clipboard.sensitiveApps.empty"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(historyService.sensitiveRules.applicationBundleIDs, id: \.self) { bundleID in
                    HStack(spacing: 8) {
                        excludedApplicationIcon(for: bundleID)
                            .frame(width: 18, height: 18)
                        Text(excludedApplicationName(for: bundleID))
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                        Button {
                            historyService.removeSensitiveBundleID(bundleID)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("clipboard.sensitiveApps.remove"))
                    }
                }
            }

            HStack(spacing: 8) {
                TextField(L("clipboard.sensitive.keywordPlaceholder"), text: $keywordInput)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addKeyword)
                Button(L("clipboard.sensitive.addKeyword"), action: addKeyword)
                    .disabled(keywordInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if !historyService.sensitiveRules.keywords.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 6)], spacing: 6) {
                    ForEach(historyService.sensitiveRules.keywords, id: \.self) { keyword in
                        Button {
                            var rules = historyService.sensitiveRules
                            rules.keywords.removeAll { $0 == keyword }
                            historyService.setSensitiveRules(rules)
                        } label: {
                            Label(keyword, systemImage: "xmark")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            Text(L("clipboard.sensitiveRules.description"))
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            Text(L("clipboard.archive"))
                .font(.subheadline.weight(.medium))
            SecureField(L("clipboard.archive.passphrase"), text: $archivePassphrase)
                .textFieldStyle(.roundedBorder)
            if autoSync.hasStoredPassphrase {
                Label(L("clipboard.sync.passphraseSaved"), systemImage: "key.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button(action: exportArchive) {
                    Label(L("clipboard.archive.export"), systemImage: "lock.doc")
                }
                Button(action: requestImportArchive) {
                    Label(L("clipboard.archive.import"), systemImage: "lock.open")
                }
                if isArchiveOperationInProgress {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .disabled(isArchiveOperationInProgress || archivePassphrase.isEmpty)

            Text(L("clipboard.archive.description"))
                .font(.caption)
                .foregroundStyle(.secondary)

            if let persistenceErrorMessage = historyService.persistenceErrorMessage {
                Label(persistenceErrorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .labelStyle(ReadableStatusLabelStyle(tint: .red))
            }

            if let archiveStatus {
                Text(archiveStatus.message)
                    .font(.caption)
                    .foregroundStyle(.primary)
            }

            HStack(spacing: 8) {
                Button(L("clipboard.sync.chooseFolder"), action: chooseSyncFolder)
                Button(L("clipboard.sync.now"), action: requestSynchronizeSharedFile)
                    .disabled(!ClipboardAutoSyncService.ClipboardSyncAvailability.canSyncNow(
                        hasSyncFile: syncFilePath != nil,
                        hasStoredPassphrase: autoSync.hasStoredPassphrase,
                        typedPassphrase: archivePassphrase,
                        isArchiveOperationInProgress: isArchiveOperationInProgress,
                        isSyncing: autoSync.isSyncing
                    ))
                if let syncFilePath {
                    Text(URL(fileURLWithPath: syncFilePath).deletingLastPathComponent().lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(syncFilePath)
                }
            }

            Text(L("clipboard.sync.description"))
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            Toggle(L("clipboard.sync.auto"), isOn: Binding(
                get: { autoSync.isEnabled },
                set: { autoSync.setEnabled($0) }
            ))
            .disabled(syncFilePath == nil || isArchiveOperationInProgress)

            HStack(spacing: 8) {
                Picker(L("clipboard.sync.interval"), selection: Binding(
                    get: { autoSync.intervalMinutes },
                    set: { autoSync.setIntervalMinutes($0) }
                )) {
                    ForEach(ClipboardSyncSettings.intervalOptions, id: \.self) { minutes in
                        Text(L("clipboard.sync.intervalValue", minutes)).tag(minutes)
                    }
                }
                .disabled(!autoSync.isEnabled)

                if autoSync.hasStoredPassphrase {
                    Button(L("clipboard.sync.clearPassphrase")) {
                        autoSync.clearStoredPassphrase()
                        autoSync.clearLastError()
                    }
                } else {
                    Button(L("clipboard.sync.savePassphrase")) {
                        autoSync.storePassphrase(archivePassphrase)
                        autoSync.clearLastError()
                    }
                    .disabled(archivePassphrase.isEmpty)
                }
            }

            Label(
                autoSync.hasStoredPassphrase
                    ? L("clipboard.sync.passphraseSaved")
                    : L("clipboard.sync.auto.notReady"),
                systemImage: autoSync.hasStoredPassphrase ? "checkmark.seal" : "exclamationmark.triangle"
            )
            .font(.caption)
            .labelStyle(ReadableStatusLabelStyle(tint: autoSync.hasStoredPassphrase ? .secondary : .orange))

            if let lastSyncAt = autoSync.lastSyncAt {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("clipboard.sync.lastSync", lastSyncAt.formatted(date: .abbreviated, time: .shortened)))
                    Text(autoSync.lastImportedHistoryCount == 0 && autoSync.lastImportedSnippetCount == 0
                        ? L("clipboard.sync.result.none")
                        : L(
                            "clipboard.sync.result",
                            autoSync.lastImportedHistoryCount,
                            autoSync.lastImportedSnippetCount
                        ))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else if autoSync.isEnabled {
                Text(L("clipboard.sync.neverSynced"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if autoSync.isSyncing {
                Label(L("clipboard.sync.syncing"), systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !conflictCopies.isEmpty {
                HStack(spacing: 8) {
                    Label(L("clipboard.sync.conflicts", conflictCopies.count), systemImage: "doc.on.doc")
                        .font(.caption)
                        .labelStyle(ReadableStatusLabelStyle(tint: .orange))
                    Spacer()
                    Button(L("clipboard.sync.conflicts.reveal")) {
                        NSWorkspace.shared.activateFileViewerSelecting(conflictCopies)
                    }
                    .controlSize(.small)
                }
            }

            if let syncError = autoSync.lastError {
                VStack(alignment: .leading, spacing: 2) {
                    Label(L("clipboard.sync.failed", syncError), systemImage: "exclamationmark.triangle.fill")
                    if let nextRetryAt = autoSync.nextRetryAt {
                        Text(Self.retryCountdownText(to: nextRetryAt))
                    }
                }
                .font(.caption)
                .foregroundStyle(.primary)
            }

            Text(L("clipboard.sync.auto.description"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.quaternary.opacity(0.28), in: .rect(cornerRadius: 14))
        .alert(
            L("clipboard.archive.confirm.title"),
            isPresented: Binding(
                get: { pendingArchiveAction != nil },
                set: { isPresented in
                    if !isPresented { pendingArchiveAction = nil }
                }
            )
        ) {
            Button(L("common.cancel"), role: .cancel) {
                pendingArchiveAction = nil
            }
            Button(L("clipboard.archive.confirm.action"), role: .destructive) {
                confirmPendingArchiveAction()
            }
        } message: {
            Text(pendingArchiveAction?.confirmationMessage ?? "")
        }
    }

    private func chooseExcludedApplication() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.prompt = L("clipboard.excludeApp")
        panel.begin { response in
            guard response == .OK,
                  let url = panel.url,
                  let bundleID = Bundle(url: url)?.bundleIdentifier else {
                return
            }
            historyService.addExcludedBundleID(bundleID)
        }
    }

    private func chooseSensitiveApplication() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.prompt = L("clipboard.sensitiveApps.add")
        panel.begin { response in
            guard response == .OK,
                  let url = panel.url,
                  let bundleID = Bundle(url: url)?.bundleIdentifier else {
                return
            }
            historyService.addSensitiveBundleID(bundleID)
        }
    }

    private func ruleBinding(_ keyPath: WritableKeyPath<ClipboardSensitiveRules, Bool>) -> Binding<Bool> {
        Binding(
            get: { historyService.sensitiveRules[keyPath: keyPath] },
            set: { enabled in
                var rules = historyService.sensitiveRules
                rules[keyPath: keyPath] = enabled
                historyService.setSensitiveRules(rules)
            }
        )
    }

    private func addKeyword() {
        let keyword = keywordInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        var rules = historyService.sensitiveRules
        guard !rules.keywords.contains(where: { $0.caseInsensitiveCompare(keyword) == .orderedSame }) else {
            keywordInput = ""
            return
        }
        rules.keywords.append(keyword)
        historyService.setSensitiveRules(rules)
        keywordInput = ""
    }

    private func saveApplicationPolicy() {
        let bundleID = applicationPolicyBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundleID.isEmpty else { return }
        historyService.setApplicationPolicy(ClipboardApplicationPolicy(
            bundleID: bundleID,
            record: applicationPolicyRecord,
            autoPaste: applicationPolicyAutoPaste,
            retentionDays: applicationPolicyRetentionDays > 0 ? applicationPolicyRetentionDays : nil,
            sensitiveRules: ClipboardSensitiveRules(
                passwordManagersEnabled: applicationPolicyPasswordManagers,
                verificationCodesEnabled: applicationPolicyVerificationCodes,
                bankCardsEnabled: applicationPolicyBankCards
            )
        ))
        applicationPolicyBundleID = ""
    }

    private func exportArchive() {
        guard !archivePassphrase.isEmpty else { return }
        let panel = NSSavePanel()
        panel.title = L("clipboard.archive.export")
        panel.allowedContentTypes = [archiveContentType]
        panel.nameFieldStringValue = "MenuTools-Clipboard-\(Date().formatted(.iso8601.year().month().day())).mtclip"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let passphrase = archivePassphrase
        let document = ClipboardArchiveDocument.current(
            historyItems: historyService.items,
            snippetGroups: snippetService.groups,
            snippets: snippetService.snippets
        )
        isArchiveOperationInProgress = true
        archiveStatus = nil
        Task { @MainActor in
            defer {
                isArchiveOperationInProgress = false
                if archiveStatus?.isSuccess == true {
                    archivePassphrase = ""
                }
            }
            do {
                try await Task.detached(priority: .utility) {
                    let encrypted = try ClipboardArchiveCrypto.encrypt(document, passphrase: passphrase)
                    try encrypted.write(to: url, options: .atomic)
                }.value
                archiveStatus = .success(L("clipboard.archive.exportSuccess"))
            } catch {
                archiveStatus = .failure(error.localizedDescription)
            }
        }
    }

    private func requestImportArchive() {
        guard !archivePassphrase.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.title = L("clipboard.archive.import")
        panel.allowedContentTypes = [archiveContentType]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        pendingArchiveAction = .importArchive(url)
    }

    private func performImportArchive(from url: URL) {
        let passphrase = archivePassphrase
        isArchiveOperationInProgress = true
        archiveStatus = nil
        Task { @MainActor in
            defer {
                isArchiveOperationInProgress = false
                if archiveStatus?.isSuccess == true {
                    archivePassphrase = ""
                }
            }
            do {
                let document = try await Task.detached(priority: .utility) {
                    let encrypted = try Data(contentsOf: url)
                    return try ClipboardArchiveCrypto.decrypt(encrypted, passphrase: passphrase)
                }.value
                historyService.importItems(document.historyItems)
                snippetService.replaceImported(
                    groups: document.snippetGroups,
                    snippets: document.snippets
                )
                archiveStatus = .success(L("clipboard.archive.importSuccess"))
            } catch {
                archiveStatus = .failure(error.localizedDescription)
            }
        }
    }

    private func chooseSyncFolder() {
        let panel = NSOpenPanel()
        panel.title = L("clipboard.sync.chooseFolder")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if let syncFilePath {
            panel.directoryURL = URL(fileURLWithPath: syncFilePath).deletingLastPathComponent()
        }
        guard panel.runModal() == .OK, let folderURL = panel.url else { return }
        let fileURL = folderURL.appendingPathComponent("MenuTools-Clipboard.mtclipsync")
        syncFilePath = fileURL.path
        UserDefaults.standard.set(fileURL.path, forKey: ClipboardSyncSettings.filePathKey)
        autoSync.refreshStoredPassphraseState()
        autoSync.clearLastError()
        refreshConflictCopies()
    }

    /// 共享文件旁的冲突副本：出现后要能被用户发现和处理。
    private func refreshConflictCopies() {
        guard let syncFilePath else {
            conflictCopies = []
            return
        }
        conflictCopies = ClipboardSharedFileSync.conflictCopies(for: URL(fileURLWithPath: syncFilePath))
    }

    private func requestSynchronizeSharedFile() {
        // 存过口令就直接用钥匙串里的那份，不再强制重新输入。
        guard autoSync.hasStoredPassphrase || !archivePassphrase.isEmpty,
              let syncFilePath else { return }
        let fileURL = URL(fileURLWithPath: syncFilePath)
        pendingArchiveAction = .synchronize(fileURL)
    }

    private func performSynchronizeSharedFile(at fileURL: URL) {
        // 输入框为空时传 nil，让服务回退到钥匙串（服务本身早已支持）。
        let trimmed = archivePassphrase.trimmingCharacters(in: .whitespacesAndNewlines)
        let passphrase: String? = trimmed.isEmpty ? nil : trimmed
        isArchiveOperationInProgress = true
        archiveStatus = nil
        autoSync.clearLastError()
        Task { @MainActor in
            defer {
                isArchiveOperationInProgress = false
                if archiveStatus?.isSuccess == true {
                    archivePassphrase = ""
                }
            }
            // 手动同步与自动同步共用同一条链路，状态也记在同一处。
            if await autoSync.synchronize(trigger: .manual, passphrase: passphrase) {
                archiveStatus = .success(L("clipboard.sync.success"))
            } else {
                archiveStatus = .failure(autoSync.lastError ?? L("clipboard.sync.failed", ""))
            }
            refreshConflictCopies()
        }
    }

    private func confirmPendingArchiveAction() {
        guard let pendingArchiveAction else { return }
        self.pendingArchiveAction = nil
        switch pendingArchiveAction {
        case let .importArchive(url):
            performImportArchive(from: url)
        case let .synchronize(url):
            performSynchronizeSharedFile(at: url)
        }
    }

    /// 把下次重试时间显示成「N 秒/分钟」这类相对时长。
    private static func retryCountdownText(to date: Date, now: Date = Date()) -> String {
        let seconds = max(0, Int(date.timeIntervalSince(now).rounded()))
        guard seconds >= 60 else {
            return L("clipboard.sync.retryInSeconds", seconds)
        }
        return L("clipboard.sync.retryInMinutes", Int((Double(seconds) / 60).rounded(.up)))
    }

    private var archiveContentType: UTType {
        UTType(filenameExtension: "mtclip") ?? .data
    }

    private func excludedApplicationName(for bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return bundleID
        }
        return url.deletingPathExtension().lastPathComponent
    }

    @ViewBuilder
    private func excludedApplicationIcon(for bundleID: String) -> some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "app.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.secondary)
        }
    }
}

private enum ClipboardArchiveOperationStatus {
    case success(String)
    case failure(String)

    var message: String {
        switch self {
        case let .success(message), let .failure(message): message
        }
    }

    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }
}

private enum ClipboardArchivePendingAction {
    case importArchive(URL)
    case synchronize(URL)

    var confirmationMessage: String {
        switch self {
        case .importArchive:
            return L("clipboard.archive.confirm.importMessage")
        case .synchronize:
            return L("clipboard.archive.confirm.syncMessage")
        }
    }
}
