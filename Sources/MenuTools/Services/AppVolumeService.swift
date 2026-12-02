import AppKit
import CoreAudio
import Foundation
import Observation

struct AppVolumeProfile: Codable, Equatable, Sendable {
    var rootBundleID: String
    var displayName: String
    var bundleURL: URL? = nil
    var volume: Double
    var lastNonzeroVolume: Double
    var audioBundleIDs: Set<String>
    var lastAdjustedAt: Date
    var isFavorite = false
    var appGroup: AppVolumeAppGroup? = nil
    var equalizer: AppVolumeEqualizer = .flat
    var outputDeviceUID: String? = nil
    var pan: Double = 0
    var isMono: Bool = false
    /// 用户要求不接管这台 App 的音频（不建立 Process Tap 路由）。
    var skipRouting: Bool = false

    func normalized(maximumGain: Double = 1) -> Self {
        var copy = self
        let limit = AppVolumeSafetyPolicy.normalizedMaximumGain(maximumGain)
        copy.volume = copy.volume.isFinite ? min(max(copy.volume, 0), limit) : 1
        if !copy.lastNonzeroVolume.isFinite || copy.lastNonzeroVolume <= 0 {
            copy.lastNonzeroVolume = copy.volume > 0 ? copy.volume : 1
        }
        copy.lastNonzeroVolume = min(max(copy.lastNonzeroVolume, 0.01), limit)
        copy.audioBundleIDs.remove("")
        copy.equalizer = copy.equalizer.normalized()
        copy.outputDeviceUID = copy.outputDeviceUID?.trimmingCharacters(in: .whitespacesAndNewlines)
        if copy.outputDeviceUID?.isEmpty == true { copy.outputDeviceUID = nil }
        copy.pan = AppVolumeChannelMix.normalizedPan(copy.pan)
        return copy
    }
}

extension AppVolumeProfile {
    private enum CodingKeys: String, CodingKey {
        case rootBundleID
        case displayName
        case bundleURL
        case volume
        case lastNonzeroVolume
        case audioBundleIDs
        case lastAdjustedAt
        case isFavorite
        case appGroup
        case equalizer
        case outputDeviceUID
        case pan
        case isMono
        case skipRouting
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rootBundleID = try container.decode(String.self, forKey: .rootBundleID)
        displayName = try container.decode(String.self, forKey: .displayName)
        bundleURL = try container.decodeIfPresent(URL.self, forKey: .bundleURL)
        volume = try container.decode(Double.self, forKey: .volume)
        lastNonzeroVolume = try container.decode(Double.self, forKey: .lastNonzeroVolume)
        audioBundleIDs = try container.decode(Set<String>.self, forKey: .audioBundleIDs)
        lastAdjustedAt = try container.decode(Date.self, forKey: .lastAdjustedAt)
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        appGroup = try container.decodeIfPresent(AppVolumeAppGroup.self, forKey: .appGroup)
        equalizer = try container.decodeIfPresent(AppVolumeEqualizer.self, forKey: .equalizer) ?? .flat
        outputDeviceUID = try container.decodeIfPresent(String.self, forKey: .outputDeviceUID)
        // 声像/单声道/不接管是后加的字段：老数据没有这些键，按默认值处理。
        pan = AppVolumeChannelMix.normalizedPan(try container.decodeIfPresent(Double.self, forKey: .pan) ?? 0)
        isMono = try container.decodeIfPresent(Bool.self, forKey: .isMono) ?? false
        skipRouting = try container.decodeIfPresent(Bool.self, forKey: .skipRouting) ?? false
    }
}

/// 一条「输出设备 → 预设」绑定，供设置页总览。
struct AppVolumePresetBinding: Identifiable, Equatable, Sendable {
    var deviceUID: String
    /// 设备当前是否可见；不可见时为 nil。
    var deviceName: String?
    var presetID: UUID
    var presetName: String

    var id: String { deviceUID }
    var isDeviceAvailable: Bool { deviceName != nil }
}

/// 输入电平监控期间会改变输入设备状态：蓝牙耳机会从 A2DP 切到通话档位，
/// 系统随之改写输入音量。这里记录监控前的状态，停止后恢复回去。
struct AppVolumeInputLevelRestore: Equatable, Sendable {
    var deviceUID: String
    var volume: Double
    var isMuted: Bool

    /// 只有同一台设备且值确实被改动时才需要恢复，避免覆盖用户或系统的其它改动。
    func restoration(for current: SystemInputVolumeState) -> (volume: Double, isMuted: Bool)? {
        guard !deviceUID.isEmpty, current.deviceUID == deviceUID else { return nil }
        let volumeChanged = abs(current.volume - volume) > 0.001
        let muteChanged = current.isMuted != isMuted
        guard volumeChanged || muteChanged else { return nil }
        return (volume, isMuted)
    }
}

/// 菜单栏标题显示的音量内容。
enum AppVolumeMenuBarDisplayMode: String, CaseIterable, Sendable {
    case off
    case master
    case loudest

    var titleKey: String { "volume.menuBar.\(rawValue)" }
}

/// 菜单栏音量标题：关闭 / 主音量 / 音量最高的 App。
/// 菜单栏音量标题。
///
/// 标题宽度必须稳定：状态项用可变宽度，音量弹窗锚在它上面，
/// 一旦百分比位数或 App 名长度变化，按钮宽度就会变，弹窗随之抖动。
enum AppVolumeMenuBarPresenter {
    /// 百分比固定三位宽（`␣␣5%` / `␣47%` / `100%`）。
    static let percentWidth = 3
    /// App 名截断上限，保证「音量最高的 App」模式下宽度有上界。
    static let maximumAppNameLength = 10
    /// 补齐用的图空格（U+2007）：宽度与数字相同，普通空格更窄会让标题宽度随位数变化。
    private static let padCharacter = "\u{2007}"

    static func title(
        mode: AppVolumeMenuBarDisplayMode,
        masterVolume: Double,
        isMuted: Bool,
        loudest: (name: String, volume: Double)?,
        showsAppName: Bool = true
    ) -> String? {
        switch mode {
        case .off:
            return nil
        case .master:
            return masterTitle(volume: masterVolume, isMuted: isMuted)
        case .loudest:
            guard let loudest, !loudest.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return masterTitle(volume: masterVolume, isMuted: isMuted)
            }
            // 面板展示期间不带 App 名：名字长度会让状态项变宽，而弹窗锚在状态项上。
            // 百分比仍然跟随最响 App 的音量实时变化。
            guard showsAppName else { return outputTitle(volume: loudest.volume) }
            return "🔊 \(displayName(ProviderNeutralAppName.displayName(loudest.name))) \(percent(loudest.volume))"
        }
    }

    static func masterTitle(volume: Double, isMuted: Bool) -> String {
        // 静音只换图标、照常显示百分比：宽度与正常状态完全一致（🔊/🔇 实测等宽）。
        isMuted ? "🔇 \(percent(volume))" : outputTitle(volume: volume)
    }

    /// 只有图标与百分比、不含 App 名的标题。
    static func outputTitle(volume: Double) -> String {
        "🔊 \(percent(volume))"
    }

    /// 固定宽度百分比：位数不足时用图空格补齐，保证标题宽度恒定。
    static func percent(_ value: Double) -> String {
        let clamped = min(max(value.isFinite ? value : 0, 0), 1)
        let rounded = Int((clamped * 100).rounded())
        let digits = "\(rounded)"
        let padding = String(repeating: padCharacter, count: max(0, percentWidth - digits.count))
        return padding + digits + "%"
    }

    /// 截断过长的 App 名，保证标题宽度有上界。
    static func displayName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maximumAppNameLength else { return trimmed }
        return String(trimmed.prefix(maximumAppNameLength - 1)) + "…"
    }
}

/// 每 App 的声道处理：左右平衡与单声道下混。
enum AppVolumeChannelMix {
    static let minimumPan = -1.0
    static let maximumPan = 1.0

    static func normalizedPan(_ pan: Double) -> Double {
        min(max(pan.isFinite ? pan : 0, minimumPan), maximumPan)
    }

    /// 左右平衡：-1 全左、0 居中（两侧都不衰减）、+1 全右。
    /// 第 3 个及以后的声道不参与平衡，保持原样。
    static func panGains(pan: Double) -> (left: Float, right: Float) {
        let value = normalizedPan(pan)
        return (Float(1 - max(0, value)), Float(1 + min(0, value)))
    }

    /// 单声道下混：多声道取平均，单声道原样返回。
    @inline(__always)
    static func monoSample(_ sum: Float, channelCount: Int) -> Float {
        channelCount > 1 ? sum / Float(channelCount) : sum
    }

    /// 某个输出声道的平衡增益。
    ///
    /// 只有输出侧真的有左右两个声道时平衡才有意义：输出设备的声道数会随硬件变化
    /// （蓝牙耳机进通话模式后只剩 1 个声道），此时若照旧套用左侧增益，
    /// 用户把平衡推到全右就会把声音推成静音。第 3 个及以后的声道同样不参与平衡。
    static func channelGain(pan: Double, channel: Int, outputChannels: Int) -> Float {
        guard outputChannels >= 2 else { return 1 }
        let gains = panGains(pan: pan)
        switch channel {
        case 0:
            return gains.left
        case 1:
            return gains.right
        default:
            return 1
        }
    }
}

enum AppVolumeSafetyPolicy {
    static func maximumGain(boostEnabled: Bool) -> Double {
        boostEnabled ? 1.5 : 1
    }

    static func normalizedMaximumGain(_ value: Double) -> Double {
        min(max(value.isFinite ? value : 1, 1), 1.5)
    }

    static func clamp(_ value: Double, boostEnabled: Bool) -> Double {
        min(max(value.isFinite ? value : 1, 0), maximumGain(boostEnabled: boostEnabled))
    }

    static func requiresRoute(
        for gain: Double,
        equalizer: AppVolumeEqualizer = .flat,
        outputDeviceUID: String? = nil,
        pan: Double = 0,
        isMono: Bool = false,
        skipRouting: Bool = false
    ) -> Bool {
        // 用户明确要求不接管这台 App 的音频：不建路由，省 CPU，也绕开 DRM 类音源。
        guard !skipRouting else { return false }
        return abs(gain - 1) > 0.001
            || equalizer.requiresProcessing
            || outputDeviceUID != nil
            || abs(AppVolumeChannelMix.normalizedPan(pan)) > 0.001
            || isMono
    }
}

enum AppVolumeEqualizerPreset: String, CaseIterable, Codable, Sendable {
    case flat
    case bassBoost
    case bassCut
    case trebleBoost
    case vocalClarity
    case podcast
    case spokenWord
    case loudness
    case lateNight
    case smallSpeakers

    var titleKey: String { "volume.equalizer.preset.\(rawValue)" }

    var gains: [Double] {
        switch self {
        case .flat: Array(repeating: 0, count: AppVolumeEqualizer.bandFrequencies.count)
        case .bassBoost: [8, 7, 5, 3, 1, 0, 0, 0, 0]
        case .bassCut: [-7, -6, -4, -2, 0, 0, 0, 0, 0]
        case .trebleBoost: [0, 0, 0, 0, 1, 3, 5, 7, 8]
        case .vocalClarity: [-2, -1, 1, 3, 4, 4, 3, 1, 0]
        case .podcast: [-4, -2, 1, 4, 5, 4, 2, 0, -2]
        case .spokenWord: [-6, -3, 0, 3, 5, 4, 2, 0, -3]
        case .loudness: [5, 4, 2, 0, -1, 0, 2, 4, 5]
        case .lateNight: [3, 2, 1, 0, 0, 1, 2, 2, 1]
        case .smallSpeakers: [-4, -2, 1, 3, 2, 1, 2, 3, 2]
        }
    }
}

struct AppVolumeEqualizer: Codable, Equatable, Sendable {
    static let bandFrequencies: [Double] = [32, 64, 125, 250, 500, 1_000, 2_000, 4_000, 8_000]
    static let minimumGain = -12.0
    static let maximumGain = 12.0

    var isEnabled: Bool
    var gains: [Double]

    init(isEnabled: Bool = false, gains: [Double] = Array(repeating: 0, count: bandFrequencies.count)) {
        self.isEnabled = isEnabled
        self.gains = gains
        self = normalized()
    }

    static let flat = AppVolumeEqualizer()

    var requiresProcessing: Bool {
        isEnabled && gains.contains { abs($0) > 0.001 }
    }

    func gain(at index: Int) -> Double {
        guard gains.indices.contains(index) else { return 0 }
        return gains[index]
    }

    var matchingPreset: AppVolumeEqualizerPreset? {
        AppVolumeEqualizerPreset.allCases.first { $0.gains == gains }
    }

    func normalized() -> Self {
        var copy = self
        let normalizedGains = gains.prefix(Self.bandFrequencies.count).map {
            min(max($0.isFinite ? $0 : 0, Self.minimumGain), Self.maximumGain)
        }
        copy.gains = normalizedGains + Array(repeating: 0, count: Self.bandFrequencies.count - normalizedGains.count)
        return copy
    }
}

/// 听力保护上限与主音量滑杆的关系。
///
/// 主音量会被夹到上限（`setMasterVolume`），所以滑杆上界必须等于上限：
/// 否则拖过头时滑块还在跟手、数值却停在 60%，使用者会以为"加不上去了"是坏了。
enum AppVolumeMasterLimitPolicy {
    /// 上限的合法下限，与 `setMasterVolumeLimit` 的夹取范围一致。
    static let minimumLimit = 0.1

    static func sliderUpperBound(limit: Double) -> Double {
        let value = limit.isFinite ? limit : 1
        return min(max(value, minimumLimit), 1)
    }

    /// 音量已经顶到上限（且上限不是 100%）：此时应当说明为什么加不上去。
    static func isAtLimit(volume: Double, limit: Double) -> Bool {
        let bound = sliderUpperBound(limit: limit)
        guard bound < 1 else { return false }
        return volume >= bound - 0.001
    }
}

enum AppVolumeAppGroup: String, CaseIterable, Codable, Sendable {
    case browser
    case meeting
    case game
    case other

    var titleKey: String { "volume.group.\(rawValue)" }

    static func inferred(bundleID: String, displayName: String) -> Self {
        let value = "\(bundleID) \(displayName)".lowercased()
        if ["safari", "chrome", "firefox", "edge", "arc", "opera", "brave"].contains(where: value.contains) {
            return .browser
        }
        if ["zoom", "teams", "slack", "discord", "facetime", "webex", "meeting"].contains(where: value.contains) {
            return .meeting
        }
        if ["steam", "game", "epicgames", "minecraft", "leagueoflegends"].contains(where: value.contains) {
            return .game
        }
        return .other
    }
}

enum AppVolumeSessionSort: String, CaseIterable, Codable, Sendable {
    case recent
    case volume
    case name

    var titleKey: String { "volume.sort.\(rawValue)" }
}

/// 受保护音源（DRM 流）提示判定（纯逻辑，便于回归）。
///
/// 私有 tap 建立时会立刻静音原声（`.mutedWhenTapped`），受保护音源下 tap 拿不到样本，
/// 于是表现为「App 在放、音量也对，但就是没声音」。README 里的承诺原本只在**建 tap 失败**
/// 时才成立，这种情况没有任何提示。这里只做检测与提示，不改动音频行为。
enum AppVolumeProtectedSourcePolicy {
    /// 判定静音的电平上限：真实音频的峰值远高于它。
    static let silentThreshold: Double = 0.0005
    /// 连续静音多久才提示，避免正常间隙（曲目切换）误报。
    static let silentDuration: TimeInterval = 5

    static func isSilent(_ meter: AppVolumeMeter) -> Bool {
        meter.peak <= silentThreshold && meter.rms <= silentThreshold
    }

    static func shouldHint(
        silentDuration: TimeInterval,
        isTapRunning: Bool,
        isMuted: Bool,
        masterVolume: Double
    ) -> Bool {
        guard isTapRunning, !isMuted, masterVolume > 0.001 else { return false }
        return silentDuration >= AppVolumeProtectedSourcePolicy.silentDuration
    }
}

struct AppVolumeMeter: Equatable, Sendable {
    var peak: Double = 0
    var rms: Double = 0
    var heldPeak: Double = 0
    var isClipping = false
    var cpuLoad: Double = 0

    static let empty = Self()
}

extension Notification.Name {
    /// 主音量、会话或菜单栏显示模式发生变化。
    static let appVolumeDidChange = Notification.Name("MenuTools.appVolumeDidChange")
}

enum AppVolumeRouteStatus: Hashable, Sendable {
    case bypassed
    case active
    case failed
    case unavailable
}

struct AppAudioProcessCandidate: Equatable, Sendable {
    var processObjectID: AudioObjectID
    var processID: pid_t
    var audioBundleID: String
    var rootBundleID: String
    var displayName: String
    var bundleURL: URL?
    var isRunningOutput: Bool
}

struct AppVolumeTarget: Equatable, Sendable {
    var rootBundleID: String
    var processObjectIDs: [AudioObjectID]
    var audioBundleIDs: Set<String>
    var equalizer: AppVolumeEqualizer = .flat
    var outputDeviceUID: String? = nil
    /// 左右平衡：-1 全左、0 居中、+1 全右。
    var pan: Double = 0
    /// 是否把多声道下混为单声道。
    var isMono: Bool = false
}

struct AppAudioSession: Identifiable, Equatable, Sendable {
    var id: String { rootBundleID }
    var rootBundleID: String
    var displayName: String
    var bundleURL: URL?
    var processObjectIDs: [AudioObjectID]
    var audioBundleIDs: Set<String>
    var isRunningOutput: Bool
    var volume: Double
    var lastAdjustedAt: Date
    var errorMessage: String?
    var isFavorite = false
    var appGroup: AppVolumeAppGroup = .other
    var meter: AppVolumeMeter = .empty
    var routeStatus: AppVolumeRouteStatus = .bypassed
    var equalizer: AppVolumeEqualizer = .flat
    var outputDeviceUID: String? = nil
    var pan: Double = 0
    var isMono: Bool = false
    /// 已选择不接管（界面显示「不接管」标记）。
    var skipRouting: Bool = false

    var target: AppVolumeTarget {
        AppVolumeTarget(
            rootBundleID: rootBundleID,
            processObjectIDs: processObjectIDs,
            audioBundleIDs: audioBundleIDs,
            equalizer: equalizer,
            outputDeviceUID: outputDeviceUID,
            pan: pan,
            isMono: isMono
        )
    }

    static func group(
        candidates: [AppAudioProcessCandidate],
        profiles: [String: AppVolumeProfile],
        maximumGain: Double = 1
    ) -> [Self] {
        let grouped = Dictionary(grouping: candidates, by: \AppAudioProcessCandidate.rootBundleID)
        let activeIdentifiers = grouped.compactMap { identifier, processes in
            processes.contains(where: \.isRunningOutput) ? identifier : nil
        }
        let identifiers = Set(activeIdentifiers).union(profiles.keys)

        return identifiers.compactMap { identifier in
            let processes = grouped[identifier] ?? []
            let profile = profiles[identifier]?.normalized(maximumGain: maximumGain)
            guard !processes.isEmpty || profile != nil else { return nil }
            let first = processes.first
            let audioBundleIDs = Set(processes.map(\.audioBundleID))
                .union(profile?.audioBundleIDs ?? [])
            return Self(
                rootBundleID: identifier,
                displayName: first?.displayName ?? profile?.displayName ?? identifier,
                bundleURL: processes.lazy.compactMap(\.bundleURL).first ?? profile?.bundleURL,
                processObjectIDs: processes.map(\.processObjectID).sorted(),
                audioBundleIDs: audioBundleIDs,
                isRunningOutput: processes.contains(where: \.isRunningOutput),
                volume: profile?.volume ?? 1,
                lastAdjustedAt: profile?.lastAdjustedAt ?? .distantPast,
                errorMessage: nil,
                isFavorite: profile?.isFavorite ?? false,
                appGroup: profile?.appGroup ?? AppVolumeAppGroup.inferred(
                    bundleID: identifier,
                    displayName: first?.displayName ?? profile?.displayName ?? identifier
                ),
                equalizer: profile?.equalizer ?? .flat,
                outputDeviceUID: profile?.outputDeviceUID,
                pan: profile?.pan ?? 0,
                isMono: profile?.isMono ?? false,
                skipRouting: profile?.skipRouting ?? false
            )
        }
        .sorted {
            if $0.isRunningOutput != $1.isRunningOutput { return $0.isRunningOutput }
            if $0.lastAdjustedAt != $1.lastAdjustedAt { return $0.lastAdjustedAt > $1.lastAdjustedAt }
            return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
    }
}

struct SystemOutputVolumeState: Equatable, Sendable {
    var deviceID: AudioDeviceID
    var deviceUID = ""
    var deviceName: String
    var volume: Double
    var isMuted: Bool
    var canSetVolume: Bool
    var canSetMute: Bool
    static let unavailable = Self(
        deviceID: kAudioObjectUnknown,
        deviceUID: "",
        deviceName: "",
        volume: 1,
        isMuted: false,
        canSetVolume: false,
        canSetMute: false
    )
}

struct AudioOutputDevice: Identifiable, Equatable, Sendable {
    var id: AudioDeviceID
    var uid: String
    var name: String
    var isDefault: Bool
}

struct SystemInputVolumeState: Equatable, Sendable {
    var deviceID: AudioDeviceID
    var deviceUID = ""
    var deviceName: String
    var volume: Double
    var isMuted: Bool
    var canSetVolume: Bool
    var canSetMute: Bool
    var peakLevel = 0.0

    static let unavailable = Self(
        deviceID: kAudioObjectUnknown,
        deviceUID: "",
        deviceName: "",
        volume: 1,
        isMuted: false,
        canSetVolume: false,
        canSetMute: false
    )
}

struct AudioInputDevice: Identifiable, Equatable, Sendable {
    var id: AudioDeviceID
    var uid: String
    var name: String
    var isDefault: Bool
}

enum AppVolumeSessionFilter: String, CaseIterable, Codable, Sendable {
    case all
    case active
    case favorites
}

/// 预设里保存的单个 App 细节：EQ、输出设备、分组与收藏。
///
/// v2 起预设会记录这些内容；v1 预设只有音量，套用时不会改动 EQ 与路由。
struct AppVolumePresetAppSettings: Codable, Equatable, Sendable {
    var equalizer: AppVolumeEqualizer
    var outputDeviceUID: String?
    var appGroup: AppVolumeAppGroup
    var isFavorite: Bool
    var pan: Double
    var isMono: Bool

    init(
        equalizer: AppVolumeEqualizer = .flat,
        outputDeviceUID: String? = nil,
        appGroup: AppVolumeAppGroup = .other,
        isFavorite: Bool = false,
        pan: Double = 0,
        isMono: Bool = false
    ) {
        self.equalizer = equalizer.normalized()
        let trimmed = outputDeviceUID?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.outputDeviceUID = (trimmed?.isEmpty ?? true) ? nil : trimmed
        self.appGroup = appGroup
        self.isFavorite = isFavorite
        self.pan = AppVolumeChannelMix.normalizedPan(pan)
        self.isMono = isMono
    }

    private enum CodingKeys: String, CodingKey {
        case equalizer
        case outputDeviceUID
        case appGroup
        case isFavorite
        case pan
        case isMono
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        equalizer = try container.decodeIfPresent(AppVolumeEqualizer.self, forKey: .equalizer) ?? .flat
        outputDeviceUID = try container.decodeIfPresent(String.self, forKey: .outputDeviceUID)
        appGroup = try container.decodeIfPresent(AppVolumeAppGroup.self, forKey: .appGroup) ?? .other
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        pan = AppVolumeChannelMix.normalizedPan(try container.decodeIfPresent(Double.self, forKey: .pan) ?? 0)
        isMono = try container.decodeIfPresent(Bool.self, forKey: .isMono) ?? false
    }
}

struct AppVolumePreset: Identifiable, Codable, Equatable, Sendable {
    /// 记录每 App EQ / 输出设备 / 分组 / 收藏的起始版本。
    static let currentSchemaVersion = 2

    var id: UUID
    var name: String
    var masterVolume: Double
    var appVolumes: [String: Double]
    /// 每 App 细节；v1 预设为空。
    var appSettings: [String: AppVolumePresetAppSettings] = [:]
    var createdAt: Date
    var updatedAt: Date? = nil
    var schemaVersion: Int = AppVolumePreset.currentSchemaVersion

    /// v1 预设没有 EQ 与路由信息，界面据此提示重新保存。
    var needsCoverageUpgrade: Bool { schemaVersion < Self.currentSchemaVersion }

    init(
        id: UUID,
        name: String,
        masterVolume: Double,
        appVolumes: [String: Double],
        appSettings: [String: AppVolumePresetAppSettings] = [:],
        createdAt: Date,
        updatedAt: Date? = nil,
        schemaVersion: Int = AppVolumePreset.currentSchemaVersion
    ) {
        self.id = id
        self.name = name
        self.masterVolume = masterVolume
        self.appVolumes = appVolumes
        self.appSettings = appSettings
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.schemaVersion = schemaVersion
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case masterVolume
        case appVolumes
        case appSettings
        case createdAt
        case updatedAt
        case schemaVersion
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        masterVolume = try container.decode(Double.self, forKey: .masterVolume)
        appVolumes = try container.decodeIfPresent([String: Double].self, forKey: .appVolumes) ?? [:]
        appSettings = try container.decodeIfPresent([String: AppVolumePresetAppSettings].self, forKey: .appSettings) ?? [:]
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        // 老数据没有版本号，按 v1 处理。
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
    }
}

/// 用户自己保存的 EQ 曲线，可以跨 App 复用。
struct AppVolumeCustomEqualizer: Identifiable, Codable, Equatable, Sendable {
    static let maximumNameLength = 24

    var id: UUID
    var name: String
    var gains: [Double]
    var createdAt: Date
    var updatedAt: Date? = nil

    init(
        id: UUID = UUID(),
        name: String,
        gains: [Double],
        createdAt: Date,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.gains = gains
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self = normalized()
    }

    /// 直接可套用到 App 的均衡器配置（启用并带上曲线）。
    var equalizer: AppVolumeEqualizer {
        AppVolumeEqualizer(isEnabled: true, gains: gains)
    }

    func normalized() -> Self {
        var copy = self
        let trimmed = copy.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let limited = String(trimmed.prefix(Self.maximumNameLength)).trimmingCharacters(in: .whitespacesAndNewlines)
        copy.name = limited.isEmpty ? L("volume.equalizer.custom.unnamed") : limited
        copy.gains = copy.equalizer.gains
        return copy
    }
}

struct AppVolumeAutomationRule: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var presetID: UUID
    var outputDeviceUID: String?
    var isEnabled: Bool
    var startMinute: Int? = nil
    var endMinute: Int? = nil
    var requiresFocusMode: Bool? = nil
    var launchBundleID: String? = nil
    var wifiName: String? = nil

    func matches(outputDeviceUID: String) -> Bool {
        isEnabled && (self.outputDeviceUID == nil || self.outputDeviceUID == outputDeviceUID)
    }

    func matches(_ context: AppVolumeAutomationContext) -> Bool {
        guard matches(outputDeviceUID: context.outputDeviceUID) else { return false }
        if let requiresFocusMode, context.isFocusModeEnabled != requiresFocusMode { return false }
        if let launchBundleID, context.frontmostBundleID != launchBundleID { return false }
        if let wifiName, context.wifiName != wifiName { return false }
        guard let startMinute, let endMinute else { return true }
        let minute = context.minuteOfDay
        if startMinute <= endMinute {
            return minute >= startMinute && minute <= endMinute
        }
        return minute >= startMinute || minute <= endMinute
    }
}

struct AppVolumeAutomationContext: Equatable, Sendable {
    var date: Date
    var outputDeviceUID: String
    var isFocusModeEnabled: Bool?
    var frontmostBundleID: String?
    var wifiName: String?

    var minuteOfDay: Int {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }
}

struct AppVolumePresetArchive: Codable, Equatable, Sendable {
    /// v1 只有预设与自动化规则；v2 起带上自定义 EQ 预设。
    static let currentVersion = 2
    static let supportedVersions = 1 ... 2

    var version: Int
    var presets: [AppVolumePreset]
    var automationRules: [AppVolumeAutomationRule]
    var equalizerPresets: [AppVolumeCustomEqualizer] = []

    private enum CodingKeys: String, CodingKey {
        case version
        case presets
        case automationRules
        case equalizerPresets
    }

    init(
        version: Int,
        presets: [AppVolumePreset],
        automationRules: [AppVolumeAutomationRule],
        equalizerPresets: [AppVolumeCustomEqualizer] = []
    ) {
        self.version = version
        self.presets = presets
        self.automationRules = automationRules
        self.equalizerPresets = equalizerPresets
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        presets = try container.decodeIfPresent([AppVolumePreset].self, forKey: .presets) ?? []
        automationRules = try container.decodeIfPresent([AppVolumeAutomationRule].self, forKey: .automationRules) ?? []
        equalizerPresets = try container.decodeIfPresent([AppVolumeCustomEqualizer].self, forKey: .equalizerPresets) ?? []
    }
}

struct AppVolumeConfigurationSnapshot: Codable, Equatable, Sendable {
    var masterVolume: Double
    var appVolumes: [String: Double]
    var appSettings: [String: AppVolumePresetAppSettings] = [:]
}

private struct AppVolumeDuckingState: Codable, Equatable, Sendable {
    var originalVolume: Double
    var duckedVolume: Double
    var needsDucking: Bool
}

struct AppVolumeAutomationExecution: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var ruleID: UUID
    var presetID: UUID
    var presetName: String
    var outputDeviceName: String
    var outputDeviceUID: String? = nil
    var executedAt: Date
    var revertedAt: Date? = nil
}

enum AppVolumePresetTransferError: LocalizedError, Equatable {
    case invalidArchive

    var errorDescription: String? { L("volume.error.presetArchive") }
}

struct AppVolumeMeetingCheck: Equatable, Sendable {
    var outputReady: Bool
    var inputReady: Bool
    var inputMuted: Bool
    var inputLevelAvailable: Bool

    var isReady: Bool { outputReady && inputReady && !inputMuted }
}

struct AppVolumeBackendSnapshot: Equatable, Sendable {
    var candidates: [AppAudioProcessCandidate]
    var output: SystemOutputVolumeState
    var input: SystemInputVolumeState = .unavailable
    var levels: [String: AppVolumeMeter] = [:]
}

enum AppVolumePermissionState: Equatable, Sendable {
    case notRequested
    case authorized
    case denied
}

enum AppVolumeRoutingError: LocalizedError, Equatable, Sendable {
    case permissionDenied
    case unsupportedFormat
    /// 这台 App 指定的输出设备已经不在了（例如蓝牙耳机换档后 UID 变了）。
    /// 上层会清掉失效指定并回退到系统默认设备，而不是让这台 App 一直失败。
    case outputDeviceMissing(uid: String)
    /// 进程 tap 与输出设备的声道数不一致，无法逐声道映射。
    case channelLayoutMismatch(input: Int, output: Int)
    case operationFailed(String, OSStatus)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return L("volume.error.permission")
        case .unsupportedFormat:
            return L("volume.error.format")
        case .outputDeviceMissing:
            return L("volume.error.outputDeviceMissing")
        case let .channelLayoutMismatch(input, output):
            return L("volume.error.channelLayout", input, output)
        case .operationFailed(let operation, let status):
            return L("volume.error.operation", operation, status)
        }
    }
}

@MainActor
protocol AppVolumeRoutingBackend: AnyObject {
    var onSnapshot: ((AppVolumeBackendSnapshot) -> Void)? { get set }
    func start()
    func stop()
    func startInputLevelMonitoring()
    func stopInputLevelMonitoring()
    func apply(volume: Double, to target: AppVolumeTarget) throws
    func removeRoute(for rootBundleID: String)
    func setMasterVolume(_ volume: Double) throws
    func setMasterMuted(_ muted: Bool) throws
    func availableOutputDevices() throws -> [AudioOutputDevice]
    func selectOutputDevice(_ device: AudioOutputDevice) throws
    func availableInputDevices() throws -> [AudioInputDevice]
    func selectInputDevice(_ device: AudioInputDevice) throws
    func setInputVolume(_ volume: Double) throws
    func setInputMuted(_ muted: Bool) throws
}

extension AppVolumeRoutingBackend {
    func startInputLevelMonitoring() {}
    func stopInputLevelMonitoring() {}

    func availableOutputDevices() throws -> [AudioOutputDevice] { [] }

    func selectOutputDevice(_ device: AudioOutputDevice) throws {
        throw AppVolumeRoutingError.operationFailed("select output", kAudioHardwareUnsupportedOperationError)
    }

    func availableInputDevices() throws -> [AudioInputDevice] { [] }

    func selectInputDevice(_ device: AudioInputDevice) throws {
        throw AppVolumeRoutingError.operationFailed("select input", kAudioHardwareUnsupportedOperationError)
    }

    func setInputVolume(_ volume: Double) throws {
        throw AppVolumeRoutingError.operationFailed("set input volume", kAudioHardwareUnsupportedOperationError)
    }

    func setInputMuted(_ muted: Bool) throws {
        throw AppVolumeRoutingError.operationFailed("set input mute", kAudioHardwareUnsupportedOperationError)
    }
}

/// 增益渐变与限幅：IOProc 每个缓冲区用这里的步长把增益平滑推进到目标值。
enum AppVolumeGainRamp {
    /// 每个采样点的增益步长；帧数为 0 时返回 0（避免除零）。
    @inline(__always)
    static func step(from current: Float, to target: Float, frames: Int) -> Float {
        frames > 0 ? (target - current) / Float(frames) : 0
    }

    /// 按步长推进一个采样点的增益。
    @inline(__always)
    static func advanced(_ gain: Float, by step: Float) -> Float {
        gain + step
    }

    /// 输出限幅，避免越界样本进入下游。
    @inline(__always)
    static func clamped(_ sample: Float) -> Float {
        min(max(sample, -1), 1)
    }
}

@MainActor
@Observable
final class AppVolumeService {
    private enum RouteApplicationResult {
        case applied
        case permissionDenied
        case failed
    }

    static let shared = AppVolumeService(
        backend: CoreAudioAppVolumeBackend(),
        userDefaults: .standard
    )

    private(set) var sessions: [AppAudioSession] = []
    private(set) var output: SystemOutputVolumeState = .unavailable
    private(set) var outputDevices: [AudioOutputDevice] = []
    private(set) var input: SystemInputVolumeState = .unavailable
    private(set) var inputDevices: [AudioInputDevice] = []
    private(set) var permissionState: AppVolumePermissionState = .notRequested
    private(set) var errorMessage: String?
    private(set) var isStarted = false
    private(set) var isEnabled: Bool
    private(set) var volumeStep: Double
    private(set) var sessionFilter: AppVolumeSessionFilter
    private(set) var isBoostEnabled: Bool
    private(set) var presets: [AppVolumePreset]
    private(set) var automationRules: [AppVolumeAutomationRule]
    /// 用户保存的 EQ 曲线，可跨 App 复用。
    private(set) var customEqualizers: [AppVolumeCustomEqualizer]
    /// 已删除预设的墓碑，用于把删除同步给其他设备。
    private(set) var presetTombstones: [UUID: Date]
    /// 已删除自定义 EQ 的墓碑。
    private(set) var equalizerTombstones: [UUID: Date]
    private(set) var appGroupFilter: AppVolumeAppGroup?
    private(set) var sessionSort: AppVolumeSessionSort
    private(set) var searchQuery: String
    private(set) var masterVolumeLimit: Double
    /// 音量被外部改到上限以上时是否自动拉回（对所有输出设备生效）。
    private(set) var enforcesMasterVolumeLimit: Bool
    private(set) var hearingWarningMessage: String? = nil
    private(set) var meetingCheck: AppVolumeMeetingCheck? = nil
    private(set) var automationExecutions: [AppVolumeAutomationExecution]
    private(set) var meetingDuckingEnabled: Bool
    private(set) var meetingDuckingFactor: Double
    private(set) var isMeetingDuckingActive = false
    private(set) var isAdjustingVolume = false
    private(set) var devicePresetBindings: [String: UUID]
    private(set) var menuBarDisplayMode: AppVolumeMenuBarDisplayMode
    /// 事件通知开关与冷却策略。
    private(set) var notificationPolicy: AppVolumeNotificationPolicy
    private(set) var notificationPermission: AppVolumeNotificationPermission = .notRequested

    var canUndoLatestAutomation: Bool { latestAutomationUndo != nil }

    var hasProfiles: Bool { !profiles.isEmpty }
    var maximumAppGain: Double { AppVolumeSafetyPolicy.maximumGain(boostEnabled: isBoostEnabled) }
    var filteredSessions: [AppAudioSession] {
        var result = switch sessionFilter {
        case .all: sessions
        case .active: sessions.filter(\.isRunningOutput)
        case .favorites: sessions.filter(\.isFavorite)
        }
        if let appGroupFilter {
            result = result.filter { $0.appGroup == appGroupFilter }
        }
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            result = result.filter {
                $0.displayName.localizedCaseInsensitiveContains(query)
                    || $0.rootBundleID.localizedCaseInsensitiveContains(query)
            }
        }
        switch sessionSort {
        case .recent:
            // 保留 rebuildSessions 维护的稳定顺序，避免调节音量时条目因时间戳变化而换位。
            return result
        case .volume:
            return result.sorted { $0.volume > $1.volume }
        case .name:
            return result.sorted {
                $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
            }
        }
    }

    private let backend: AppVolumeRoutingBackend
    private let userDefaults: UserDefaults
    private let networkStatusService: NetworkStatusService
    private var profiles: [String: AppVolumeProfile]
    private var candidates: [AppAudioProcessCandidate] = []
    private var outputVolumeMemory: [String: Double]
    private var pendingOutputDeviceUID: String?
    private var appliedAutomationKeys: Set<String> = []
    private var isApplyingPreset = false
    private var automationTimer: Timer?
    /// 受保护音源提示：正在处理却长时间静音时为 true（只提示，不改音频行为）。
    private(set) var protectedSourceHint = false
    private var silentProcessingSince: Date?
    private var workspaceActivationObserver: NSObjectProtocol?
    private var lastExposureDate: Date?
    private var highVolumeExposure: TimeInterval = 0
    private var isApplyingHearingLimit = false
    private var latestAutomationUndo: (executionID: UUID, snapshot: AppVolumeConfigurationSnapshot)?
    private var duckedVolumes: [String: AppVolumeDuckingState] = [:]
    private var isApplyingMeetingDucking = false
    private let alerter: AppVolumeAlerting
    private var notificationTracker = AppVolumeNotificationTracker()
    /// 输入电平监控开始前的输入状态，用于停止后恢复。
    private var inputLevelRestore: AppVolumeInputLevelRestore?
    /// 正在处理「设备已失效」的自愈重试，避免无限递归。
    private var isRecoveringStaleOutputDevice = false
    /// 睡眠定时（含最后 30 秒淡出）。
    private(set) var sleepTimer: AppVolumeSleepTimer?
    private var sleepTimerTask: Task<Void, Never>?
    /// 定时结束时广播一次，供界面提示。
    private(set) var sleepTimerDidFinish = false
    /// 定时结束前的主音量：结束后仍保留，供「恢复到定时前」使用；「知道了」或新定时会清掉。
    private(set) var sleepTimerRestoreVolume: Double?

    init(
        backend: AppVolumeRoutingBackend,
        userDefaults: UserDefaults,
        alerter: AppVolumeAlerting = UserNotificationAppVolumeAlerter()
    ) {
        self.backend = backend
        self.userDefaults = userDefaults
        self.alerter = alerter
        networkStatusService = NetworkStatusService()
        isEnabled = userDefaults.bool(forKey: StorageKey.enabled)
        let boostEnabled = userDefaults.bool(forKey: StorageKey.boostEnabled)
        isBoostEnabled = boostEnabled
        profiles = Self.loadProfiles(
            from: userDefaults,
            maximumGain: AppVolumeSafetyPolicy.maximumGain(boostEnabled: boostEnabled)
        )
        outputVolumeMemory = Self.loadOutputVolumeMemory(from: userDefaults)
        volumeStep = Self.loadVolumeStep(from: userDefaults)
        sessionFilter = Self.loadSessionFilter(from: userDefaults)
        presets = Self.loadPresets(from: userDefaults)
        automationRules = Self.loadAutomationRules(from: userDefaults)
        customEqualizers = Self.loadCustomEqualizers(from: userDefaults)
        presetTombstones = Self.loadTombstones(from: userDefaults, key: StorageKey.presetTombstones)
        equalizerTombstones = Self.loadTombstones(from: userDefaults, key: StorageKey.equalizerTombstones)
        appGroupFilter = Self.loadAppGroupFilter(from: userDefaults)
        sessionSort = Self.loadSessionSort(from: userDefaults)
        searchQuery = userDefaults.string(forKey: StorageKey.searchQuery) ?? ""
        masterVolumeLimit = Self.loadMasterVolumeLimit(from: userDefaults)
        enforcesMasterVolumeLimit = Self.loadEnforcesMasterVolumeLimit(from: userDefaults)
        let loadedAutomationExecutions = Self.loadAutomationExecutions(from: userDefaults)
        let loadedDuckedVolumes = Self.loadDuckedVolumes(
            from: userDefaults,
            maximumGain: AppVolumeSafetyPolicy.maximumGain(boostEnabled: boostEnabled)
        )
        automationExecutions = loadedAutomationExecutions
        appliedAutomationKeys = Self.automationApplicationKeys(from: loadedAutomationExecutions)
        meetingDuckingEnabled = userDefaults.object(forKey: StorageKey.meetingDuckingEnabled) as? Bool ?? true
        meetingDuckingFactor = Self.loadMeetingDuckingFactor(from: userDefaults)
        duckedVolumes = loadedDuckedVolumes
        isMeetingDuckingActive = !loadedDuckedVolumes.isEmpty
        devicePresetBindings = Self.loadDevicePresetBindings(from: userDefaults)
        menuBarDisplayMode = userDefaults.string(forKey: StorageKey.menuBarDisplayMode)
            .flatMap(AppVolumeMenuBarDisplayMode.init(rawValue:)) ?? .off
        notificationPolicy = AppVolumeNotificationPolicy(
            clippingEnabled: Self.notificationDefault(
                forKey: StorageKey.notificationClipping,
                fallback: true,
                userDefaults: userDefaults
            ),
            automationEnabled: Self.notificationDefault(
                forKey: StorageKey.notificationAutomation,
                fallback: false,
                userDefaults: userDefaults
            ),
            hearingEnabled: Self.notificationDefault(
                forKey: StorageKey.notificationHearing,
                fallback: true,
                userDefaults: userDefaults
            )
        )
        permissionState = userDefaults.bool(forKey: StorageKey.permissionGranted)
            ? .authorized
            : .notRequested
        backend.onSnapshot = { [weak self] snapshot in
            self?.receive(snapshot)
        }
        rebuildSessions()
        refreshOutputDevices()
        refreshInputDevices()
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        backend.start()
        refreshOutputDevices()
        refreshInputDevices()
        startAutomationMonitoring()
    }

    func startInputLevelMonitoring() {
        guard isStarted else { return }
        if !input.deviceUID.isEmpty {
            inputLevelRestore = AppVolumeInputLevelRestore(
                deviceUID: input.deviceUID,
                volume: input.volume,
                isMuted: input.isMuted
            )
        }
        backend.startInputLevelMonitoring()
    }

    func stopInputLevelMonitoring() {
        backend.stopInputLevelMonitoring()
        restoreInputStateAfterMonitoring()
    }

    /// 停止监控后把输入音量与静音恢复到开启前的值（仅当设备未变且值被改动）。
    private func restoreInputStateAfterMonitoring() {
        let captured = inputLevelRestore
        inputLevelRestore = nil
        input.peakLevel = 0
        if let captured, applyInputRestore(captured) {
            // 蓝牙耳机切回档位是异步的，稍后再校验一次，避免系统又改回去。
            scheduleInputRestoreVerification(captured)
        }
        notifySnapshotChanged()
    }

    /// 补一次校验：设备一致且值又被改动时再写回一次。
    private func scheduleInputRestoreVerification(_ captured: AppVolumeInputLevelRestore) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, self.inputLevelRestore == nil else { return }
            _ = self.applyInputRestore(captured)
        }
    }

    /// 按记录的输入状态恢复；返回是否真的写了值。
    @discardableResult
    func applyInputRestore(_ captured: AppVolumeInputLevelRestore) -> Bool {
        guard let restoration = captured.restoration(for: input) else { return false }
        var didWrite = false
        if abs(restoration.volume - input.volume) > 0.001 {
            setInputVolume(restoration.volume)
            didWrite = true
        }
        if restoration.isMuted != input.isMuted {
            setInputMuted(restoration.isMuted)
            didWrite = true
        }
        return didWrite
    }

    func stop() {
        guard isStarted else { return }
        // 停用模块时必须先取消睡眠定时：否则任务会继续跑，到点仍会把系统音量静音。
        cancelSleepTimer()
        restoreInputStateAfterMonitoring()
        sessions.forEach { backend.removeRoute(for: $0.rootBundleID) }
        backend.stop()
        stopAutomationMonitoring()
        isStarted = false
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        userDefaults.set(enabled, forKey: StorageKey.enabled)
        errorMessage = nil
        if enabled {
            reconcileRoutes()
        } else {
            sessions.forEach { backend.removeRoute(for: $0.rootBundleID) }
            for index in sessions.indices {
                sessions[index].errorMessage = nil
            }
        }
    }

    func session(id: String) -> AppAudioSession? {
        sessions.first { $0.rootBundleID == id }
    }

    func refreshOutputDevices() {
        do {
            outputDevices = try backend.availableOutputDevices()
        } catch {
            outputDevices = []
        }
    }

    func refreshInputDevices() {
        do {
            inputDevices = try backend.availableInputDevices()
        } catch {
            inputDevices = []
        }
    }

    func selectOutputDevice(_ device: AudioOutputDevice) {
        do {
            pendingOutputDeviceUID = device.uid
            try backend.selectOutputDevice(device)
            refreshOutputDevices()
            errorMessage = nil
        } catch {
            pendingOutputDeviceUID = nil
            errorMessage = error.localizedDescription
        }
    }

    func selectInputDevice(_ device: AudioInputDevice) {
        do {
            try backend.selectInputDevice(device)
            refreshInputDevices()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setVolumeStep(_ requestedStep: Double) {
        volumeStep = min(max(requestedStep.isFinite ? requestedStep : 0.05, 0.01), 0.25)
        userDefaults.set(volumeStep, forKey: StorageKey.volumeStep)
    }

    func adjustMasterVolume(increase: Bool) {
        let direction = increase ? 1.0 : -1.0
        setMasterVolume(output.volume + direction * volumeStep)
    }

    func setSessionFilter(_ filter: AppVolumeSessionFilter) {
        sessionFilter = filter
        userDefaults.set(filter.rawValue, forKey: StorageKey.sessionFilter)
    }

    func setAppGroupFilter(_ group: AppVolumeAppGroup?) {
        appGroupFilter = group
        userDefaults.set(group?.rawValue, forKey: StorageKey.appGroupFilter)
    }

    func setSessionSort(_ sort: AppVolumeSessionSort) {
        sessionSort = sort
        userDefaults.set(sort.rawValue, forKey: StorageKey.sessionSort)
    }

    func setSearchQuery(_ query: String) {
        searchQuery = query
        userDefaults.set(query, forKey: StorageKey.searchQuery)
    }

    func setAppGroup(_ group: AppVolumeAppGroup, for rootBundleID: String) {
        guard let session = session(id: rootBundleID) else { return }
        var profile = profiles[rootBundleID] ?? AppVolumeProfile(
            rootBundleID: rootBundleID,
            displayName: session.displayName,
            bundleURL: session.bundleURL,
            volume: session.volume,
            lastNonzeroVolume: session.volume > 0 ? session.volume : 1,
            audioBundleIDs: session.audioBundleIDs,
            lastAdjustedAt: session.lastAdjustedAt
        )
        profile.appGroup = group
        profiles[rootBundleID] = profile.normalized(maximumGain: maximumAppGain)
        persistProfiles()
        rebuildSessions()
    }

    func setEqualizerEnabled(_ enabled: Bool, for rootBundleID: String) {
        updateAudioProcessingProfile(for: rootBundleID) { profile in
            profile.equalizer.isEnabled = enabled
        }
    }

    func setEqualizerGain(_ requestedGain: Double, at index: Int, for rootBundleID: String) {
        guard AppVolumeEqualizer.bandFrequencies.indices.contains(index) else { return }
        updateAudioProcessingProfile(for: rootBundleID) { profile in
            var equalizer = profile.equalizer.normalized()
            equalizer.gains[index] = min(max(
                requestedGain.isFinite ? requestedGain : 0,
                AppVolumeEqualizer.minimumGain
            ), AppVolumeEqualizer.maximumGain)
            profile.equalizer = equalizer
        }
    }

    func setEqualizerPreset(_ preset: AppVolumeEqualizerPreset, for rootBundleID: String) {
        updateAudioProcessingProfile(for: rootBundleID) { profile in
            profile.equalizer = AppVolumeEqualizer(
                isEnabled: preset != .flat,
                gains: preset.gains
            )
        }
    }

    func setOutputDevice(_ device: AudioOutputDevice?, for rootBundleID: String) {
        updateAudioProcessingProfile(for: rootBundleID) { profile in
            profile.outputDeviceUID = device?.uid
        }
    }

    /// 左右平衡：-1 全左、0 居中、+1 全右。
    func setPan(_ pan: Double, for rootBundleID: String) {
        let value = AppVolumeChannelMix.normalizedPan(pan)
        updateAudioProcessingProfile(for: rootBundleID) { profile in
            profile.pan = value
        }
    }

    /// 是否不接管这台 App 的音频：跳过路由、省 CPU，也绕开 DRM 类音源。
    func setSkipRouting(_ skipRouting: Bool, for rootBundleID: String) {
        guard let session = session(id: rootBundleID),
              (profiles[rootBundleID]?.skipRouting ?? false) != skipRouting else { return }
        var profile = profiles[rootBundleID] ?? AppVolumeProfile(
            rootBundleID: rootBundleID,
            displayName: session.displayName,
            bundleURL: session.bundleURL,
            volume: session.volume,
            lastNonzeroVolume: session.volume > 0 ? session.volume : 1,
            audioBundleIDs: session.audioBundleIDs,
            lastAdjustedAt: session.lastAdjustedAt
        )
        profile.skipRouting = skipRouting
        profiles[rootBundleID] = profile.normalized(maximumGain: maximumAppGain)
        persistProfiles()
        rebuildSessions()
        if skipRouting {
            backend.removeRoute(for: rootBundleID)
            setRouteStatus(.bypassed, id: rootBundleID)
        } else {
            _ = applyCurrentProfile(for: rootBundleID)
        }
        refreshErrorMessageFromSessions()
        notifySnapshotChanged()
    }

    /// 多声道下混为单声道。
    func setMono(_ isMono: Bool, for rootBundleID: String) {
        updateAudioProcessingProfile(for: rootBundleID) { profile in
            profile.isMono = isMono
        }
    }

    func muteFilteredSessions() {
        let identifiers = filteredSessions.map(\.rootBundleID)
        identifiers.forEach { setVolume(0, for: $0) }
    }

    // MARK: - 分组音量

    /// 某个分组里的全部 App（含当前没在发声、但有配置的）。
    func sessions(in group: AppVolumeAppGroup) -> [AppAudioSession] {
        sessions.filter { $0.appGroup == group }
    }

    /// 分组统一音量：组内音量一致时返回该值，混用时返回 nil。
    func groupVolume(_ group: AppVolumeAppGroup) -> Double? {
        let volumes = sessions(in: group).map(\.volume)
        guard let first = volumes.first else { return nil }
        guard volumes.allSatisfy({ abs($0 - first) < 0.001 }) else { return nil }
        return first
    }

    /// 分组平均音量：混用时给推子一个合理起点。
    func groupAverageVolume(_ group: AppVolumeAppGroup) -> Double? {
        let volumes = sessions(in: group).map(\.volume)
        guard !volumes.isEmpty else { return nil }
        return volumes.reduce(0, +) / Double(volumes.count)
    }

    /// 把整个分组调到同一音量。
    func setGroupVolume(_ requestedVolume: Double, for group: AppVolumeAppGroup) {
        let volume = AppVolumeSafetyPolicy.clamp(requestedVolume, boostEnabled: isBoostEnabled)
        for session in sessions(in: group) {
            setVolume(volume, for: session.rootBundleID)
        }
    }

    /// 整个分组静音（记住各自的上次非零音量）。
    func muteGroup(_ group: AppVolumeAppGroup) {
        for session in sessions(in: group) {
            setVolume(0, for: session.rootBundleID)
        }
    }

    /// 恢复整个分组的音量。
    func restoreGroup(_ group: AppVolumeAppGroup) {
        for session in sessions(in: group) where session.volume == 0 {
            setVolume(profiles[session.rootBundleID]?.lastNonzeroVolume ?? 1, for: session.rootBundleID)
        }
    }

    func isGroupMuted(_ group: AppVolumeAppGroup) -> Bool {
        let groupSessions = sessions(in: group)
        guard !groupSessions.isEmpty else { return false }
        return groupSessions.allSatisfy { $0.volume <= 0.0001 }
    }

    private func updateAudioProcessingProfile(
        for rootBundleID: String,
        update: (inout AppVolumeProfile) -> Void
    ) {
        guard let session = session(id: rootBundleID) else { return }
        let previousProfile = profiles[rootBundleID]
        var profile = profiles[rootBundleID] ?? AppVolumeProfile(
            rootBundleID: rootBundleID,
            displayName: session.displayName,
            bundleURL: session.bundleURL,
            volume: session.volume,
            lastNonzeroVolume: session.volume > 0 ? session.volume : 1,
            audioBundleIDs: session.audioBundleIDs,
            lastAdjustedAt: session.lastAdjustedAt
        )
        profile.displayName = session.displayName
        profile.bundleURL = session.bundleURL ?? profile.bundleURL
        profile.audioBundleIDs.formUnion(session.audioBundleIDs)
        update(&profile)
        profiles[rootBundleID] = profile.normalized(maximumGain: maximumAppGain)
        persistProfiles()
        rebuildSessions()
        guard applyCurrentProfile(for: rootBundleID) == .permissionDenied else { return }

        if let previousProfile {
            profiles[rootBundleID] = previousProfile
        } else {
            profiles.removeValue(forKey: rootBundleID)
        }
        persistProfiles()
        rebuildSessions()
    }

    func restoreFilteredSessions() {
        let identifiers = filteredSessions.map(\.rootBundleID)
        identifiers.forEach { identifier in
            guard session(id: identifier)?.volume == 0 else { return }
            setVolume(profiles[identifier]?.lastNonzeroVolume ?? 1, for: identifier)
        }
    }

    func setFavorite(_ isFavorite: Bool, for rootBundleID: String) {
        guard let session = session(id: rootBundleID) else { return }
        var profile = profiles[rootBundleID] ?? AppVolumeProfile(
            rootBundleID: rootBundleID,
            displayName: session.displayName,
            bundleURL: session.bundleURL,
            volume: session.volume,
            lastNonzeroVolume: session.volume > 0 ? session.volume : 1,
            audioBundleIDs: session.audioBundleIDs,
            lastAdjustedAt: session.lastAdjustedAt
        )
        guard profile.isFavorite != isFavorite else { return }
        profile.isFavorite = isFavorite
        profiles[rootBundleID] = profile.normalized(maximumGain: maximumAppGain)
        persistProfiles()
        rebuildSessions()
    }

    func toggleFavorite(for rootBundleID: String) {
        guard session(id: rootBundleID) != nil else { return }
        setFavorite(!(profiles[rootBundleID]?.isFavorite ?? false), for: rootBundleID)
    }

    // MARK: - 自定义 EQ 预设库

    /// 保存当前曲线为命名 EQ 预设；同名不合并，交给界面去重提示。
    @discardableResult
    func saveCustomEqualizer(named name: String, gains: [Double]) -> AppVolumeCustomEqualizer {
        let preset = AppVolumeCustomEqualizer(name: name, gains: gains, createdAt: Date()).normalized()
        customEqualizers.append(preset)
        persistCustomEqualizers()
        return preset
    }

    /// 把某个 App 当前使用的曲线存进预设库。
    @discardableResult
    func saveCurrentEqualizerAsCustom(named name: String, for rootBundleID: String) -> AppVolumeCustomEqualizer? {
        guard let equalizer = session(id: rootBundleID)?.equalizer
            ?? profiles[rootBundleID]?.equalizer else { return nil }
        return saveCustomEqualizer(named: name, gains: equalizer.gains)
    }

    func updateCustomEqualizer(id: UUID, named name: String? = nil, gains: [Double]? = nil) {
        guard let index = customEqualizers.firstIndex(where: { $0.id == id }) else { return }
        var preset = customEqualizers[index]
        if let name { preset.name = name }
        if let gains { preset.gains = gains }
        preset.updatedAt = Date()
        customEqualizers[index] = preset.normalized()
        persistCustomEqualizers()
    }

    func deleteCustomEqualizer(id: UUID) {
        guard let index = customEqualizers.firstIndex(where: { $0.id == id }) else { return }
        customEqualizers.remove(at: index)
        recordEqualizerTombstone(id: id)
        persistCustomEqualizers()
    }

    /// 把预设库里的曲线套用到某个 App（同时启用均衡器）。
    func applyCustomEqualizer(id: UUID, to rootBundleID: String) {
        guard let preset = customEqualizers.first(where: { $0.id == id }) else { return }
        updateAudioProcessingProfile(for: rootBundleID) { profile in
            profile.equalizer = preset.equalizer
        }
    }

    // MARK: - 预设跨设备同步

    /// 当前预设状态，用于写入共享文件。
    func presetSyncDocument(deviceName: String, now: Date = Date()) -> AppVolumePresetSyncDocument {
        AppVolumePresetSyncDocument.current(
            deviceName: deviceName,
            presets: presets,
            automationRules: automationRules,
            equalizerPresets: customEqualizers,
            presetTombstones: Dictionary(uniqueKeysWithValues: presetTombstones.map { ($0.key.uuidString, $0.value) }),
            equalizerTombstones: Dictionary(
                uniqueKeysWithValues: equalizerTombstones.map { ($0.key.uuidString, $0.value) }
            ),
            updatedAt: now
        )
    }

    /// 应用同步结果：整体替换预设、自动化规则、EQ 库与墓碑，并清理指向已删除预设的引用。
    func applyPresetSyncDocument(_ document: AppVolumePresetSyncDocument) {
        let resolved = document.resolved()
        presets = resolved.presets
        customEqualizers = resolved.equalizerPresets
        let presetIDs = Set(presets.map(\.id))
        automationRules = resolved.automationRules.filter { presetIDs.contains($0.presetID) }
        devicePresetBindings = devicePresetBindings.filter { presetIDs.contains($0.value) }
        presetTombstones = Dictionary(uniqueKeysWithValues: resolved.presetTombstones.compactMap { key, value in
            UUID(uuidString: key).map { ($0, value) }
        })
        equalizerTombstones = Dictionary(
            uniqueKeysWithValues: resolved.equalizerTombstones.compactMap { key, value in
                UUID(uuidString: key).map { ($0, value) }
            }
        )
        persistPresets()
        persistAutomationRules()
        persistCustomEqualizers()
        persistDevicePresetBindings()
        persistTombstones()
        notifySnapshotChanged()
    }

    func renamePreset(id: UUID, to requestedName: String) {
        guard let index = presets.firstIndex(where: { $0.id == id }) else { return }
        let name = requestedName.trimmingCharacters(in: .whitespacesAndNewlines)
        presets[index].name = name.isEmpty ? L("volume.preset.unnamed") : name
        presets[index].updatedAt = Date()
        persistPresets()
    }

    func overwritePreset(
        id: UUID,
        named name: String? = nil,
        masterVolume: Double? = nil,
        appVolumes: [String: Double]? = nil
    ) {
        guard let index = presets.firstIndex(where: { $0.id == id }) else { return }
        if let name { renamePreset(id: id, to: name) }
        presets[index].masterVolume = min(max(masterVolume ?? output.volume, 0), masterVolumeLimit)
        let capturedVolumes = (appVolumes ?? Dictionary(uniqueKeysWithValues: sessions.map {
            ($0.rootBundleID, $0.volume)
        })).mapValues { AppVolumeSafetyPolicy.clamp($0, boostEnabled: isBoostEnabled) }
        presets[index].appVolumes = capturedVolumes
        presets[index].appSettings = Dictionary(uniqueKeysWithValues: capturedVolumes.keys.compactMap { identifier in
            presetAppSettings(for: identifier).map { (identifier, $0) }
        })
        presets[index].schemaVersion = AppVolumePreset.currentSchemaVersion
        presets[index].updatedAt = Date()
        persistPresets()
    }

    func exportPresets() -> Data? {
        try? JSONEncoder().encode(AppVolumePresetArchive(
            version: AppVolumePresetArchive.currentVersion,
            presets: presets,
            automationRules: automationRules,
            equalizerPresets: customEqualizers
        ))
    }

    func importPresets(from data: Data) throws {
        guard let archive = try? JSONDecoder().decode(AppVolumePresetArchive.self, from: data),
              AppVolumePresetArchive.supportedVersions.contains(archive.version) else {
            throw AppVolumePresetTransferError.invalidArchive
        }
        let existingIDs = Set(presets.map(\.id))
        let importedPresets = archive.presets.filter { !existingIDs.contains($0.id) }
        presets.append(contentsOf: importedPresets)
        let presetIDs = Set(presets.map(\.id))
        let existingRuleIDs = Set(automationRules.map(\.id))
        automationRules.append(contentsOf: archive.automationRules.filter {
            presetIDs.contains($0.presetID) && !existingRuleIDs.contains($0.id)
        })
        let existingEqualizerIDs = Set(customEqualizers.map(\.id))
        customEqualizers.append(contentsOf: archive.equalizerPresets
            .map { $0.normalized() }
            .filter { !existingEqualizerIDs.contains($0.id) })
        // 显式导入代表用户想留下这些条目：清掉同名墓碑，避免下次同步又被删掉。
        for preset in importedPresets { presetTombstones.removeValue(forKey: preset.id) }
        for equalizer in archive.equalizerPresets { equalizerTombstones.removeValue(forKey: equalizer.id) }
        persistTombstones()
        persistPresets()
        persistAutomationRules()
        persistCustomEqualizers()
    }

    func setMasterVolumeLimit(_ requestedLimit: Double) {
        masterVolumeLimit = AppVolumeMasterLimitPolicy.sliderUpperBound(limit: requestedLimit)
        userDefaults.set(masterVolumeLimit, forKey: StorageKey.masterVolumeLimit)
        if output.volume > masterVolumeLimit { setMasterVolume(masterVolumeLimit) }
    }

    func setEnforcesMasterVolumeLimit(_ enabled: Bool) {
        enforcesMasterVolumeLimit = enabled
        userDefaults.set(enabled, forKey: StorageKey.enforcesMasterVolumeLimit)
        enforceMasterVolumeLimitIfNeeded()
    }

    func recordHearingExposure(now: Date = .now) {
        defer { lastExposureDate = now }
        guard !output.isMuted, output.volume >= 0.8 else {
            highVolumeExposure = 0
            hearingWarningMessage = nil
            return
        }
        guard let lastExposureDate else { return }
        highVolumeExposure += min(max(now.timeIntervalSince(lastExposureDate), 0), 5)
        if highVolumeExposure >= 60 * 60 {
            hearingWarningMessage = L("volume.hearing.warning")
            notify(.hearingProtection(deviceName: output.deviceName), now: now)
        }
    }

    func dismissHearingWarning() {
        hearingWarningMessage = nil
        highVolumeExposure = 0
    }

    @discardableResult
    func runMeetingAudioCheck() -> AppVolumeMeetingCheck {
        let result = AppVolumeMeetingCheck(
            outputReady: output.deviceID != kAudioObjectUnknown,
            inputReady: input.deviceID != kAudioObjectUnknown && input.canSetVolume,
            inputMuted: input.isMuted,
            inputLevelAvailable: input.peakLevel > 0
        )
        meetingCheck = result
        return result
    }

    func diagnosticReport() -> String {
        let routeCounts = Dictionary(grouping: sessions, by: \.routeStatus).mapValues(\.count)
        let errorSessions = sessions.compactMap { session in
            session.errorMessage.map {
                "\(ProviderNeutralAppName.displayName(session.displayName, bundleIdentifier: session.rootBundleID)): \($0)"
            }
        }
        return [
            "MenuTools App Volume Diagnostic",
            "date=\(ISO8601DateFormatter().string(from: Date()))",
            "permission=\(permissionState)",
            "output=\(output.deviceName) [\(output.deviceUID)] volume=\(Int((output.volume * 100).rounded())) muted=\(output.isMuted) settable=\(output.canSetVolume)",
            "input=\(input.deviceName) [\(input.deviceUID)] volume=\(Int((input.volume * 100).rounded())) muted=\(input.isMuted) meter=\(Int((input.peakLevel * 100).rounded()))",
            "routes=\(routeCounts)",
            "errors=\(errorSessions.isEmpty ? "none" : errorSessions.joined(separator: " | "))",
            "note=DRM 或不支持 Process Tap 的音源将保持系统原始音量。"
        ].joined(separator: "\n")
    }

    @discardableResult
    func copyDiagnosticReport() -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setString(diagnosticReport(), forType: .string)
    }

    func retryRoute(for rootBundleID: String) {
        backend.removeRoute(for: rootBundleID)
        setSessionError(nil, id: rootBundleID)
        refreshErrorMessageFromSessions()
        _ = applyCurrentProfile(for: rootBundleID)
    }

    func bypassRoute(for rootBundleID: String) {
        setVolume(1, for: rootBundleID)
        backend.removeRoute(for: rootBundleID)
        setSessionError(nil, id: rootBundleID)
        refreshErrorMessageFromSessions()
    }

    func setBoostEnabled(_ enabled: Bool) {
        guard isBoostEnabled != enabled else { return }
        isBoostEnabled = enabled
        userDefaults.set(enabled, forKey: StorageKey.boostEnabled)
        let maximumGain = maximumAppGain
        profiles = profiles.mapValues { $0.normalized(maximumGain: maximumGain) }
        persistProfiles()
        rebuildSessions()
        reconcileRoutes()
    }

    @discardableResult
    func savePreset(
        named name: String,
        masterVolume: Double? = nil,
        appVolumes: [String: Double]? = nil
    ) -> AppVolumePreset {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let capturedAppVolumes = appVolumes ?? Dictionary(uniqueKeysWithValues: sessions.map {
            ($0.rootBundleID, $0.volume)
        })
        for session in sessions where capturedAppVolumes[session.rootBundleID] != nil && profiles[session.rootBundleID] == nil {
            profiles[session.rootBundleID] = AppVolumeProfile(
                rootBundleID: session.rootBundleID,
                displayName: session.displayName,
                bundleURL: session.bundleURL,
                volume: session.volume,
                lastNonzeroVolume: session.volume > 0 ? session.volume : 1,
                audioBundleIDs: session.audioBundleIDs,
                lastAdjustedAt: session.lastAdjustedAt
            ).normalized(maximumGain: maximumAppGain)
        }
        persistProfiles()
        let capturedAppSettings = Dictionary(uniqueKeysWithValues: capturedAppVolumes.keys.compactMap { identifier in
            presetAppSettings(for: identifier).map { (identifier, $0) }
        })
        let preset = AppVolumePreset(
            id: UUID(),
            name: trimmedName.isEmpty ? L("volume.preset.unnamed") : trimmedName,
            masterVolume: min(max(masterVolume ?? output.volume, 0), 1),
            appVolumes: capturedAppVolumes.mapValues {
                AppVolumeSafetyPolicy.clamp($0, boostEnabled: isBoostEnabled)
            },
            appSettings: capturedAppSettings,
            createdAt: Date()
        )
        presets.append(preset)
        persistPresets()
        return preset
    }

    func deletePreset(id: UUID) {
        presets.removeAll { $0.id == id }
        automationRules.removeAll { $0.presetID == id }
        devicePresetBindings = devicePresetBindings.filter { $0.value != id }
        recordPresetTombstone(id: id)
        persistPresets()
        persistAutomationRules()
        persistDevicePresetBindings()
    }

    /// 记录删除墓碑：没有它，另一台设备上的旧数据会把删掉的预设"复活"。
    func recordPresetTombstone(id: UUID, at date: Date = Date()) {
        presetTombstones[id] = max(presetTombstones[id] ?? .distantPast, date)
        persistTombstones()
    }

    func recordEqualizerTombstone(id: UUID, at date: Date = Date()) {
        equalizerTombstones[id] = max(equalizerTombstones[id] ?? .distantPast, date)
        persistTombstones()
    }

    func applyPreset(id: UUID) {
        guard let preset = presets.first(where: { $0.id == id }) else { return }
        applyConfiguration(AppVolumeConfigurationSnapshot(
            masterVolume: preset.masterVolume,
            appVolumes: preset.appVolumes,
            appSettings: preset.appSettings
        ))
    }

    func bindPreset(_ presetID: UUID?, toOutputDeviceUID outputDeviceUID: String) {
        guard !outputDeviceUID.isEmpty else { return }
        if let presetID, presets.contains(where: { $0.id == presetID }) {
            devicePresetBindings[outputDeviceUID] = presetID
        } else {
            devicePresetBindings.removeValue(forKey: outputDeviceUID)
        }
        persistDevicePresetBindings()
    }

    func boundPresetID(forOutputDeviceUID outputDeviceUID: String) -> UUID? {
        devicePresetBindings[outputDeviceUID]
    }

    /// 全部已绑定设备（含当前未连接的），按设备名或 UID 排序。
    var presetBindings: [AppVolumePresetBinding] {
        devicePresetBindings.compactMap { deviceUID, presetID in
            guard let preset = presets.first(where: { $0.id == presetID }) else { return nil }
            return AppVolumePresetBinding(
                deviceUID: deviceUID,
                deviceName: outputDevices.first { $0.uid == deviceUID }?.name,
                presetID: presetID,
                presetName: preset.name
            )
        }
        .sorted { ($0.deviceName ?? $0.deviceUID) < ($1.deviceName ?? $1.deviceUID) }
    }

    /// 某个预设绑定到的设备名（未连接的设备用占位文案）。
    func boundDeviceNames(forPresetID presetID: UUID) -> [String] {
        presetBindings
            .filter { $0.presetID == presetID }
            .map { $0.deviceName ?? L("volume.preset.binding.unknownDevice") }
    }

    /// 解除某台设备的绑定。
    func clearPresetBinding(forOutputDeviceUID deviceUID: String) {
        bindPreset(nil, toOutputDeviceUID: deviceUID)
    }

    func setMeetingDuckingEnabled(_ enabled: Bool) {
        meetingDuckingEnabled = enabled
        userDefaults.set(enabled, forKey: StorageKey.meetingDuckingEnabled)
        updateMeetingDucking()
    }

    func setMeetingDuckingFactor(_ factor: Double) {
        meetingDuckingFactor = min(max(factor.isFinite ? factor : 0.4, 0.1), 0.8)
        userDefaults.set(meetingDuckingFactor, forKey: StorageKey.meetingDuckingFactor)
        if isMeetingDuckingActive {
            isMeetingDuckingActive = false
            restoreDuckedVolumes()
            updateMeetingDucking()
        }
    }

    func undoLatestAutomation() {
        guard let undo = latestAutomationUndo else { return }
        applyConfiguration(undo.snapshot)
        if let index = automationExecutions.firstIndex(where: { $0.id == undo.executionID }) {
            automationExecutions[index].revertedAt = Date()
            persistAutomationExecutions()
        }
        latestAutomationUndo = nil
    }

    private func applyConfiguration(_ configuration: AppVolumeConfigurationSnapshot) {
        guard !isApplyingPreset else { return }
        isApplyingPreset = true
        defer { isApplyingPreset = false }
        setMasterVolume(configuration.masterVolume)
        for (rootBundleID, volume) in configuration.appVolumes {
            if session(id: rootBundleID) != nil {
                setVolume(volume, for: rootBundleID)
            } else if var profile = profiles[rootBundleID] {
                profile.volume = AppVolumeSafetyPolicy.clamp(volume, boostEnabled: isBoostEnabled)
                if profile.volume > 0 { profile.lastNonzeroVolume = profile.volume }
                profile.lastAdjustedAt = Date()
                profiles[rootBundleID] = profile.normalized(maximumGain: maximumAppGain)
            }
        }
        for (rootBundleID, settings) in configuration.appSettings {
            applyPresetAppSettings(settings, to: rootBundleID)
        }
        persistProfiles()
        rebuildSessions()
    }

    /// 读取某个 App 当前可用于预设的细节（EQ / 输出设备 / 分组 / 收藏）。
    private func presetAppSettings(for rootBundleID: String) -> AppVolumePresetAppSettings? {
        if let session = session(id: rootBundleID) {
            return AppVolumePresetAppSettings(
                equalizer: session.equalizer,
                outputDeviceUID: session.outputDeviceUID,
                appGroup: session.appGroup,
                isFavorite: session.isFavorite,
                pan: session.pan,
                isMono: session.isMono
            )
        }
        guard let profile = profiles[rootBundleID] else { return nil }
        return AppVolumePresetAppSettings(
            equalizer: profile.equalizer,
            outputDeviceUID: profile.outputDeviceUID,
            appGroup: profile.appGroup ?? .other,
            isFavorite: profile.isFavorite,
            pan: profile.pan,
            isMono: profile.isMono
        )
    }

    /// 把预设里的 EQ / 输出设备 / 分组 / 收藏写回某个 App；未运行的 App 直接写配置。
    private func applyPresetAppSettings(_ settings: AppVolumePresetAppSettings, to rootBundleID: String) {
        if session(id: rootBundleID) != nil {
            setAppGroup(settings.appGroup, for: rootBundleID)
            setFavorite(settings.isFavorite, for: rootBundleID)
            updateAudioProcessingProfile(for: rootBundleID) { profile in
                profile.equalizer = settings.equalizer
                profile.pan = settings.pan
                profile.isMono = settings.isMono
            }
            let device = settings.outputDeviceUID.flatMap { uid in
                outputDevices.first { $0.uid == uid }
            }
            setOutputDevice(device, for: rootBundleID)
            return
        }

        guard var profile = profiles[rootBundleID] else { return }
        profile.appGroup = settings.appGroup
        profile.isFavorite = settings.isFavorite
        profile.equalizer = settings.equalizer
        profile.outputDeviceUID = settings.outputDeviceUID
        profile.pan = settings.pan
        profile.isMono = settings.isMono
        profiles[rootBundleID] = profile.normalized(maximumGain: maximumAppGain)
        persistProfiles()
        rebuildSessions()
    }

    func addAutomationRule(presetID: UUID, outputDeviceUID: String?) {
        guard presets.contains(where: { $0.id == presetID }) else { return }
        automationRules.append(AppVolumeAutomationRule(
            id: UUID(),
            presetID: presetID,
            outputDeviceUID: outputDeviceUID,
            isEnabled: true
        ))
        persistAutomationRules()
    }

    func updateAutomationRule(_ requestedRule: AppVolumeAutomationRule) {
        guard let index = automationRules.firstIndex(where: { $0.id == requestedRule.id }),
              presets.contains(where: { $0.id == requestedRule.presetID }) else { return }
        var rule = requestedRule
        rule.outputDeviceUID = rule.outputDeviceUID?.trimmingCharacters(in: .whitespacesAndNewlines)
        rule.launchBundleID = rule.launchBundleID?.trimmingCharacters(in: .whitespacesAndNewlines)
        rule.wifiName = rule.wifiName?.trimmingCharacters(in: .whitespacesAndNewlines)
        if rule.outputDeviceUID?.isEmpty == true { rule.outputDeviceUID = nil }
        if rule.launchBundleID?.isEmpty == true { rule.launchBundleID = nil }
        if rule.wifiName?.isEmpty == true { rule.wifiName = nil }
        if rule.startMinute == nil || rule.endMinute == nil {
            rule.startMinute = nil
            rule.endMinute = nil
        } else {
            rule.startMinute = min(max(rule.startMinute ?? 0, 0), 1_439)
            rule.endMinute = min(max(rule.endMinute ?? 0, 0), 1_439)
        }
        automationRules[index] = rule
        appliedAutomationKeys.removeAll()
        persistAutomationRules()
    }

    func setAutomationRuleEnabled(_ enabled: Bool, id: UUID) {
        guard let index = automationRules.firstIndex(where: { $0.id == id }) else { return }
        automationRules[index].isEnabled = enabled
        persistAutomationRules()
    }

    func deleteAutomationRule(id: UUID) {
        automationRules.removeAll { $0.id == id }
        persistAutomationRules()
    }

    func evaluateAutomation(
        now: Date = .now,
        context providedContext: AppVolumeAutomationContext? = nil
    ) {
        guard !isApplyingPreset else { return }
        guard !output.deviceUID.isEmpty else { return }
        let context = providedContext ?? currentAutomationContext(at: now)
        for rule in automationRules where rule.matches(context) {
            let applicationKey = Self.automationApplicationKey(
                ruleID: rule.id,
                outputDeviceUID: context.outputDeviceUID,
                date: now
            )
            if let legacyExecutionIndex = Self.legacyAutomationExecutionIndex(
                ruleID: rule.id,
                outputDeviceName: output.deviceName,
                date: now,
                executions: automationExecutions
            ) {
                appliedAutomationKeys.insert(applicationKey)
                automationExecutions[legacyExecutionIndex].outputDeviceUID = context.outputDeviceUID
                persistAutomationExecutions()
                continue
            }
            guard appliedAutomationKeys.insert(applicationKey).inserted else { continue }
            guard let preset = presets.first(where: { $0.id == rule.presetID }) else { continue }
            let snapshot = currentConfigurationSnapshot()
            applyConfiguration(AppVolumeConfigurationSnapshot(
                masterVolume: preset.masterVolume,
                appVolumes: preset.appVolumes,
                appSettings: preset.appSettings
            ))
            let execution = AppVolumeAutomationExecution(
                id: UUID(), ruleID: rule.id, presetID: preset.id, presetName: preset.name,
                outputDeviceName: output.deviceName, outputDeviceUID: context.outputDeviceUID, executedAt: now
            )
            automationExecutions.insert(execution, at: 0)
            automationExecutions = Array(automationExecutions.prefix(20))
            latestAutomationUndo = (execution.id, snapshot)
            persistAutomationExecutions()
            notify(.automation(presetName: preset.name), now: now)
        }
    }

    // MARK: - 事件通知

    /// 首次启用某类提醒时向系统申请通知权限。
    func setNotificationEnabled(_ enabled: Bool, for kind: AppVolumeNotificationKind) {
        switch kind {
        case .clipping: notificationPolicy.clippingEnabled = enabled
        case .automation: notificationPolicy.automationEnabled = enabled
        case .hearingProtection: notificationPolicy.hearingEnabled = enabled
        }
        userDefaults.set(enabled, forKey: Self.notificationKey(for: kind))
        if enabled, notificationPermission == .notRequested {
            requestNotificationPermission()
        }
        notifySnapshotChanged()
    }

    func requestNotificationPermission() {
        alerter.requestPermission()
        Task { [weak self] in
            await self?.refreshNotificationPermission()
        }
    }

    func refreshNotificationPermission() async {
        let permission = await alerter.currentPermission()
        guard notificationPermission != permission else { return }
        notificationPermission = permission
        notifySnapshotChanged()
    }

    /// 按策略推送一条事情；冷却期内的重复事件会被忽略。
    func notify(_ event: AppVolumeNotificationEvent, now: Date = .now) {
        guard notificationPolicy.isEnabled(event.kind) else { return }
        guard notificationTracker.shouldSend(event, policy: notificationPolicy, now: now) else { return }
        alerter.send(event)
    }

    /// 检查已建立路由的 App 是否削波；由后端快照驱动。
    private func evaluateClippingNotifications(now: Date = .now) {
        guard notificationPolicy.clippingEnabled else { return }
        for session in sessions where session.meter.isClipping {
            notify(.clipping(appName: session.displayName, appID: session.rootBundleID), now: now)
        }
    }

    private static func notificationKey(for kind: AppVolumeNotificationKind) -> String {
        switch kind {
        case .clipping: return StorageKey.notificationClipping
        case .automation: return StorageKey.notificationAutomation
        case .hearingProtection: return StorageKey.notificationHearing
        }
    }

    private static func notificationDefault(
        forKey key: String,
        fallback: Bool,
        userDefaults: UserDefaults
    ) -> Bool {
        userDefaults.object(forKey: key) as? Bool ?? fallback
    }

    // MARK: - 睡眠定时

    /// 启动睡眠定时：倒数结束前 30 秒线性淡出，到点静音。
    func startSleepTimer(minutes: Int, now: Date = Date()) {
        guard minutes > 0 else { return }
        sleepTimerDidFinish = false
        sleepTimerRestoreVolume = nil
        sleepTimer = AppVolumeSleepTimer(
            startedAt: now,
            duration: TimeInterval(minutes) * 60,
            baseVolume: output.volume
        )
        sleepTimerTask?.cancel()
        sleepTimerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.tickSleepTimer()
            }
        }
    }

    /// 取消定时并恢复开始时的音量（已经结束时只清理状态）。
    func cancelSleepTimer() {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerRestoreVolume = nil
        guard let timer = sleepTimer else { return }
        sleepTimer = nil
        if !timer.isExpired(at: Date()), output.isMuted || output.volume < timer.baseVolume {
            setMasterVolume(timer.baseVolume)
            if output.isMuted { setMasterMuted(false) }
        }
    }

    /// 定时结束、把系统音量压到 0 之后，恢复到定时前的音量。
    func restoreVolumeFromSleepTimer() {
        guard let baseVolume = sleepTimerRestoreVolume else { return }
        sleepTimerRestoreVolume = nil
        sleepTimerDidFinish = false
        setMasterVolume(baseVolume)
        if output.isMuted { setMasterMuted(false) }
        notifySnapshotChanged()
    }

    /// 驱动一次淡出计算；可注入时间以便回归。
    func tickSleepTimer(now: Date = Date()) {
        guard let timer = sleepTimer else { return }
        if timer.isExpired(at: now) {
            sleepTimerTask?.cancel()
            sleepTimerTask = nil
            sleepTimer = nil
            setMasterVolume(0)
            setMasterMuted(true)
            sleepTimerDidFinish = true
            // 结束前的主音量要留着：此后用户仍可选择「恢复到定时前」。
            sleepTimerRestoreVolume = timer.baseVolume
            notifySnapshotChanged()
            return
        }
        let volume = timer.volume(at: now)
        if abs(volume - output.volume) > 0.001 {
            setMasterVolume(volume)
        }
        notifySnapshotChanged()
    }

    /// 「知道了」表示接受静音，因此同时放弃恢复入口。
    func acknowledgeSleepTimerFinish() {
        sleepTimerDidFinish = false
        sleepTimerRestoreVolume = nil
    }

    /// 剩余分钟数（界面显示用）。
    var sleepTimerRemainingMinutes: Int? {
        sleepTimer?.remainingMinutes(at: Date())
    }

    /// 自检步骤：权限、设备、路由与错误状态的汇总，供诊断页直接展示。
    var selfCheckSteps: [AppVolumeSelfCheckStep] {
        AppVolumeSelfCheck.steps(
            permission: permissionState,
            outputReady: output.deviceID != kAudioObjectUnknown,
            inputReady: input.deviceID != kAudioObjectUnknown,
            activeSessions: sessions.filter(\.isRunningOutput).count,
            routedSessions: sessions.filter { $0.routeStatus == .active }.count,
            failedSessions: sessions.filter { $0.routeStatus == .failed }.count,
            hasError: errorMessage != nil
        )
    }

    /// 菜单栏显示模式；改动会立即刷新菜单栏标题。
    func setMenuBarDisplayMode(_ mode: AppVolumeMenuBarDisplayMode) {
        guard menuBarDisplayMode != mode else { return }
        menuBarDisplayMode = mode
        userDefaults.set(mode.rawValue, forKey: StorageKey.menuBarDisplayMode)
        notifySnapshotChanged()
    }

    /// 正在发声的 App 里音量最高的一个，用于菜单栏显示。
    var loudestActiveApp: (name: String, volume: Double)? {
        sessions
            .filter { $0.isRunningOutput }
            .max { $0.volume < $1.volume }
            .map { ($0.displayName, $0.volume) }
    }

    private func notifySnapshotChanged() {
        NotificationCenter.default.post(name: .appVolumeDidChange, object: self)
    }

    func setInputVolume(_ requestedVolume: Double) {
        let volume = min(max(requestedVolume.isFinite ? requestedVolume : 1, 0), 1)
        do {
            try backend.setInputVolume(volume)
            input.volume = volume
            if volume > 0 { input.isMuted = false }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setInputMuted(_ muted: Bool) {
        do {
            try backend.setInputMuted(muted)
            input.isMuted = muted
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setVolumeAdjustmentActive(_ active: Bool) {
        isAdjustingVolume = active
    }

    func setVolume(
        _ requestedVolume: Double,
        for rootBundleID: String,
        isUserAdjustment: Bool = false
    ) {
        // Slider 的首个刻度可能早于 onEditingChanged(true)，在用户交互入口冻结最近排序。
        if isUserAdjustment { isAdjustingVolume = true }
        guard let session = session(id: rootBundleID) else { return }
        let previousProfile = profiles[rootBundleID]
        let volume = AppVolumeSafetyPolicy.clamp(requestedVolume, boostEnabled: isBoostEnabled)
        if isMeetingDuckingActive, !isApplyingMeetingDucking, var duckingState = duckedVolumes[rootBundleID] {
            duckingState.originalVolume = volume
            duckingState.needsDucking = false
            duckedVolumes[rootBundleID] = duckingState
            persistDuckedVolumes()
        }
        var profile = profiles[rootBundleID] ?? AppVolumeProfile(
            rootBundleID: rootBundleID,
            displayName: session.displayName,
            bundleURL: session.bundleURL,
            volume: 1,
            lastNonzeroVolume: 1,
            audioBundleIDs: session.audioBundleIDs,
            lastAdjustedAt: .distantPast
        )
        profile.displayName = session.displayName
        profile.bundleURL = session.bundleURL ?? profile.bundleURL
        profile.volume = volume
        if volume > 0 { profile.lastNonzeroVolume = volume }
        profile.audioBundleIDs.formUnion(session.audioBundleIDs)
        profile.lastAdjustedAt = Date()
        profiles[rootBundleID] = profile.normalized(maximumGain: maximumAppGain)
        persistProfiles()
        rebuildSessions()
        if !isApplyingMeetingDucking { updateMeetingDucking() }
        guard applyCurrentProfile(for: rootBundleID) == .permissionDenied else { return }

        if let previousProfile {
            profiles[rootBundleID] = previousProfile
        } else {
            profiles.removeValue(forKey: rootBundleID)
        }
        persistProfiles()
        rebuildSessions()
    }

    func toggleMute(for rootBundleID: String) {
        guard let session = session(id: rootBundleID) else { return }
        if session.volume > 0 {
            setVolume(0, for: rootBundleID)
        } else {
            setVolume(profiles[rootBundleID]?.lastNonzeroVolume ?? 1, for: rootBundleID)
        }
    }

    func resetProfile(for rootBundleID: String) {
        profiles.removeValue(forKey: rootBundleID)
        persistProfiles()
        backend.removeRoute(for: rootBundleID)
        setSessionError(nil, id: rootBundleID)
        refreshErrorMessageFromSessions()
        rebuildSessions()
    }

    func resetAllProfiles() {
        let identifiers = profiles.keys
        profiles.removeAll()
        persistProfiles()
        identifiers.forEach { backend.removeRoute(for: $0) }
        for index in sessions.indices {
            sessions[index].errorMessage = nil
        }
        errorMessage = nil
        rebuildSessions()
    }

    func setMasterVolume(_ requestedVolume: Double) {
        let volume = min(max(requestedVolume.isFinite ? requestedVolume : 1, 0), masterVolumeLimit)
        do {
            try backend.setMasterVolume(volume)
            output.volume = volume
            if volume > 0 { output.isMuted = false }
            rememberOutputVolume()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setMasterMuted(_ muted: Bool) {
        do {
            try backend.setMasterMuted(muted)
            output.isMuted = muted
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func receive(_ snapshot: AppVolumeBackendSnapshot) {
        defer {
            evaluateClippingNotifications()
            notifySnapshotChanged()
        }
        let previousOutputUID = output.deviceUID
        candidates = snapshot.candidates
        output = snapshot.output
        input = snapshot.input
        let restorePendingOutput = pendingOutputDeviceUID == output.deviceUID
        pendingOutputDeviceUID = nil
        if restorePendingOutput, let rememberedVolume = outputVolumeMemory[output.deviceUID] {
            setMasterVolume(rememberedVolume)
        } else {
            rememberOutputVolume()
        }
        if previousOutputUID != output.deviceUID {
            refreshOutputDevices()
            applyBoundPreset(forOutputDeviceUID: output.deviceUID)
        }
        // 外部（键盘音量键、其他 App）调高音量也要拉回上限，不只是切设备那一下。
        enforceMasterVolumeLimitIfNeeded()
        rebuildSessions()
        applyLevels(snapshot.levels)
        refreshProtectedSourceHint()
        updateMeetingDucking()
        if isEnabled { reconcileRoutes() }
        evaluateAutomation()
        recordHearingExposure()
    }

    /// 由电平刷新驱动：正在处理的会话长时间静音时给出提示，有声音立刻清除。
    func refreshProtectedSourceHint(now: Date = Date()) {
        let processed = sessions.filter(\.isRunningOutput)
        let anySilent = processed.contains { AppVolumeProtectedSourcePolicy.isSilent($0.meter) }
        guard !processed.isEmpty, anySilent else {
            silentProcessingSince = nil
            if protectedSourceHint { protectedSourceHint = false }
            return
        }
        let since = silentProcessingSince ?? now
        silentProcessingSince = since
        let shouldHint = AppVolumeProtectedSourcePolicy.shouldHint(
            silentDuration: now.timeIntervalSince(since),
            isTapRunning: true,
            isMuted: output.isMuted,
            masterVolume: output.volume
        )
        if protectedSourceHint != shouldHint { protectedSourceHint = shouldHint }
    }

    private func rebuildSessions() {
        let previousOrder = Dictionary(uniqueKeysWithValues: sessions.enumerated().map {
            ($0.element.rootBundleID, $0.offset)
        })
        let previousErrors = Dictionary(uniqueKeysWithValues: sessions.compactMap { session in
            session.errorMessage.map { (session.rootBundleID, $0) }
        })
        var rebuilt = AppAudioSession.group(
            candidates: candidates,
            profiles: profiles,
            maximumGain: maximumAppGain
        )
        let fallbackOrder = Dictionary(uniqueKeysWithValues: rebuilt.enumerated().map {
            ($0.element.rootBundleID, $0.offset)
        })
        rebuilt.sort { lhs, rhs in
            if lhs.isRunningOutput != rhs.isRunningOutput {
                return lhs.isRunningOutput
            }
            switch (previousOrder[lhs.rootBundleID], previousOrder[rhs.rootBundleID]) {
            case let (left?, right?):
                return left < right
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return (fallbackOrder[lhs.rootBundleID] ?? .max)
                    < (fallbackOrder[rhs.rootBundleID] ?? .max)
            }
        }
        sessions = rebuilt
        for index in sessions.indices {
            sessions[index].errorMessage = previousErrors[sessions[index].rootBundleID]
        }
    }

    private func currentConfigurationSnapshot() -> AppVolumeConfigurationSnapshot {
        let volumes = Dictionary(uniqueKeysWithValues: sessions.map { ($0.rootBundleID, $0.volume) })
        return AppVolumeConfigurationSnapshot(
            masterVolume: output.volume,
            appVolumes: volumes,
            appSettings: Dictionary(uniqueKeysWithValues: volumes.keys.compactMap { identifier in
                presetAppSettings(for: identifier).map { (identifier, $0) }
            })
        )
    }

    private func applyBoundPreset(forOutputDeviceUID outputDeviceUID: String) {
        guard let presetID = devicePresetBindings[outputDeviceUID] else { return }
        applyPreset(id: presetID)
    }

    private func updateMeetingDucking() {
        let meetingIsActive = meetingDuckingEnabled && sessions.contains {
            $0.isRunningOutput && $0.appGroup == .meeting && $0.volume > 0
        }
        if meetingIsActive {
            isMeetingDuckingActive = true
            let newTargets = sessions.filter {
                $0.isRunningOutput
                    && $0.appGroup != .meeting
                    && $0.volume > 0
                    && duckedVolumes[$0.rootBundleID] == nil
            }
            for target in newTargets {
                duckedVolumes[target.rootBundleID] = AppVolumeDuckingState(
                    originalVolume: target.volume,
                    duckedVolume: target.volume * meetingDuckingFactor,
                    needsDucking: true
                )
            }
            persistDuckedVolumes()
            let pendingTargets = sessions.filter {
                $0.isRunningOutput
                    && $0.appGroup != .meeting
                    && duckedVolumes[$0.rootBundleID]?.needsDucking == true
            }
            guard !pendingTargets.isEmpty else { return }
            isApplyingMeetingDucking = true
            for target in pendingTargets {
                guard var duckingState = duckedVolumes[target.rootBundleID] else { continue }
                setVolume(duckingState.duckedVolume, for: target.rootBundleID)
                duckingState.needsDucking = false
                duckedVolumes[target.rootBundleID] = duckingState
                persistDuckedVolumes()
            }
            isApplyingMeetingDucking = false
        } else if !meetingIsActive, isMeetingDuckingActive {
            isMeetingDuckingActive = false
            restoreDuckedVolumes()
        }
    }

    private func restoreDuckedVolumes() {
        let originals = duckedVolumes
        isApplyingMeetingDucking = true
        originals.forEach { identifier, state in
            if session(id: identifier) != nil { setVolume(state.originalVolume, for: identifier) }
        }
        isApplyingMeetingDucking = false
        duckedVolumes.removeAll()
        persistDuckedVolumes()
    }

    private func reconcileRoutes() {
        for session in sessions {
            applyCurrentProfile(for: session.rootBundleID)
        }
    }

    @discardableResult
    private func applyCurrentProfile(for rootBundleID: String) -> RouteApplicationResult {
        guard let session = session(id: rootBundleID) else { return .applied }
        guard isEnabled,
              AppVolumeSafetyPolicy.requiresRoute(
                  for: session.volume,
                  equalizer: session.equalizer,
                  outputDeviceUID: session.outputDeviceUID,
                  pan: session.pan,
                  isMono: session.isMono,
                  skipRouting: session.skipRouting
              ),
              !session.processObjectIDs.isEmpty else {
            backend.removeRoute(for: rootBundleID)
            setSessionError(nil, id: rootBundleID)
            setRouteStatus(.bypassed, id: rootBundleID)
            refreshErrorMessageFromSessions()
            return .applied
        }

        do {
            try backend.apply(volume: session.volume, to: session.target)
            permissionState = .authorized
            userDefaults.set(true, forKey: StorageKey.permissionGranted)
            setSessionError(nil, id: rootBundleID)
            setRouteStatus(.active, id: rootBundleID)
            refreshErrorMessageFromSessions()
            return .applied
        } catch {
            // 指定的输出设备已失效：清掉它并回退到系统默认设备重试一次，避免这台 App 永久失败。
            if case let AppVolumeRoutingError.outputDeviceMissing(uid) = error, !isRecoveringStaleOutputDevice {
                return recoverFromStaleOutputDevice(uid: uid, for: rootBundleID)
            }
            if case AppVolumeRoutingError.permissionDenied = error {
                permissionState = .denied
                userDefaults.set(false, forKey: StorageKey.permissionGranted)
                setSessionError(error.localizedDescription, id: rootBundleID)
                setRouteStatus(.failed, id: rootBundleID)
                refreshErrorMessageFromSessions()
                return .permissionDenied
            }
            setSessionError(error.localizedDescription, id: rootBundleID)
            setRouteStatus(.failed, id: rootBundleID)
            refreshErrorMessageFromSessions()
            return .failed
        }
    }

    /// 指定的输出设备已失效：清掉这台 App 的设备指定，回退到系统默认设备后重试一次。
    ///
    /// 蓝牙耳机换档会改变设备 UID，旧指定会一直让这台 App 路由失败；这里自愈并给出提示。
    @discardableResult
    private func recoverFromStaleOutputDevice(uid: String, for rootBundleID: String) -> RouteApplicationResult {
        isRecoveringStaleOutputDevice = true
        defer { isRecoveringStaleOutputDevice = false }

        if var profile = profiles[rootBundleID], profile.outputDeviceUID != nil {
            profile.outputDeviceUID = nil
            profiles[rootBundleID] = profile
            persistProfiles()
            rebuildSessions()
        }

        let result = applyCurrentProfile(for: rootBundleID)
        switch result {
        case .applied where session(id: rootBundleID)?.routeStatus == .active:
            // 已回退到默认设备并接管成功：留一条温和提示，让用户知道设备变了。
            setSessionError(L("volume.warning.outputDeviceRecovered"), id: rootBundleID)
        default:
            setSessionError(L("volume.error.outputDeviceMissing"), id: rootBundleID)
        }
        refreshErrorMessageFromSessions()
        return result
    }

    private func setSessionError(_ message: String?, id: String) {
        guard let index = sessions.firstIndex(where: { $0.rootBundleID == id }) else { return }
        sessions[index].errorMessage = message
    }

    private func setRouteStatus(_ status: AppVolumeRouteStatus, id: String) {
        guard let index = sessions.firstIndex(where: { $0.rootBundleID == id }) else { return }
        sessions[index].routeStatus = status
    }

    private func refreshErrorMessageFromSessions() {
        errorMessage = sessions.lazy.compactMap(\.errorMessage).first
    }

    private func applyLevels(_ levels: [String: AppVolumeMeter]) {
        for index in sessions.indices {
            let incoming = levels[sessions[index].rootBundleID] ?? .empty
            let previous = sessions[index].meter
            let peak = min(max(incoming.peak.isFinite ? incoming.peak : 0, 0), 1)
            sessions[index].meter = AppVolumeMeter(
                peak: peak,
                rms: min(max(incoming.rms.isFinite ? incoming.rms : 0, 0), 1),
                heldPeak: max(peak, previous.heldPeak * 0.86),
                isClipping: incoming.isClipping,
                cpuLoad: min(max(incoming.cpuLoad.isFinite ? incoming.cpuLoad : 0, 0), 1)
            )
        }
        input.peakLevel = min(max(input.peakLevel.isFinite ? input.peakLevel : 0, 0), 1)
    }

    /// 上限对所有输出设备都是硬顶：外部（键盘音量键、其他 App）把音量改高也要拉回，
    /// 否则滑杆量程（0…上限）表示不了当前值，滑块就会顶在末端而数字显示更大的值。
    private func enforceMasterVolumeLimitIfNeeded() {
        guard enforcesMasterVolumeLimit,
              !isApplyingHearingLimit,
              output.canSetVolume, // 不可调音量的设备上强制只会每秒重试失败
              output.volume > masterVolumeLimit else { return }
        isApplyingHearingLimit = true
        defer { isApplyingHearingLimit = false }
        setMasterVolume(masterVolumeLimit)
    }

    private func currentAutomationContext(at date: Date) -> AppVolumeAutomationContext {
        AppVolumeAutomationContext(
            date: date,
            outputDeviceUID: output.deviceUID,
            isFocusModeEnabled: FocusModeService.shared.isEnabled,
            frontmostBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            wifiName: networkStatusService.snapshot.wifiName
        )
    }

    private func startAutomationMonitoring() {
        guard automationTimer == nil else { return }
        FocusModeService.shared.refresh(trigger: .automation)
        networkStatusService.refresh()
        automationTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                FocusModeService.shared.refresh(trigger: .automation)
                self?.networkStatusService.refresh()
                self?.evaluateAutomation()
            }
        }
        workspaceActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateAutomation()
            }
        }
    }

    private func stopAutomationMonitoring() {
        automationTimer?.invalidate()
        automationTimer = nil
        if let workspaceActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceActivationObserver)
            self.workspaceActivationObserver = nil
        }
    }

    private func rememberOutputVolume() {
        guard !output.deviceUID.isEmpty, output.volume.isFinite else { return }
        outputVolumeMemory[output.deviceUID] = min(max(output.volume, 0), 1)
        guard let data = try? JSONEncoder().encode(outputVolumeMemory) else { return }
        userDefaults.set(data, forKey: StorageKey.outputVolumeMemory)
    }

    private func persistProfiles() {
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        userDefaults.set(data, forKey: StorageKey.profiles)
    }

    private func persistPresets() {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        userDefaults.set(data, forKey: StorageKey.presets)
    }

    private func persistCustomEqualizers() {
        guard let data = try? JSONEncoder().encode(customEqualizers) else { return }
        userDefaults.set(data, forKey: StorageKey.customEqualizers)
    }

    private func persistTombstones() {
        if let data = try? JSONEncoder().encode(presetTombstones) {
            userDefaults.set(data, forKey: StorageKey.presetTombstones)
        }
        if let data = try? JSONEncoder().encode(equalizerTombstones) {
            userDefaults.set(data, forKey: StorageKey.equalizerTombstones)
        }
    }

    private static func loadTombstones(from userDefaults: UserDefaults, key: String) -> [UUID: Date] {
        guard let data = userDefaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([UUID: Date].self, from: data) else {
            return [:]
        }
        return AppVolumePresetSyncMerge.pruned(decoded)
    }

    private func persistAutomationRules() {
        guard let data = try? JSONEncoder().encode(automationRules) else { return }
        userDefaults.set(data, forKey: StorageKey.automationRules)
    }

    private func persistAutomationExecutions() {
        guard let data = try? JSONEncoder().encode(automationExecutions) else { return }
        userDefaults.set(data, forKey: StorageKey.automationExecutions)
    }

    private func persistDuckedVolumes() {
        guard let data = try? JSONEncoder().encode(duckedVolumes) else { return }
        userDefaults.set(data, forKey: StorageKey.duckedVolumes)
    }

    private func persistDevicePresetBindings() {
        guard let data = try? JSONEncoder().encode(devicePresetBindings) else { return }
        userDefaults.set(data, forKey: StorageKey.devicePresetBindings)
    }

    private static func loadProfiles(
        from userDefaults: UserDefaults,
        maximumGain: Double
    ) -> [String: AppVolumeProfile] {
        guard let data = userDefaults.data(forKey: StorageKey.profiles),
              let decoded = try? JSONDecoder().decode([String: AppVolumeProfile].self, from: data) else {
            return [:]
        }
        return decoded.mapValues { $0.normalized(maximumGain: maximumGain) }
    }

    private static func loadOutputVolumeMemory(from userDefaults: UserDefaults) -> [String: Double] {
        guard let data = userDefaults.data(forKey: StorageKey.outputVolumeMemory),
              let decoded = try? JSONDecoder().decode([String: Double].self, from: data) else {
            return [:]
        }
        return decoded.mapValues { min(max($0.isFinite ? $0 : 1, 0), 1) }
    }

    private static func loadVolumeStep(from userDefaults: UserDefaults) -> Double {
        let value = userDefaults.object(forKey: StorageKey.volumeStep) as? Double ?? 0.05
        return min(max(value.isFinite ? value : 0.05, 0.01), 0.25)
    }

    private static func loadSessionFilter(from userDefaults: UserDefaults) -> AppVolumeSessionFilter {
        guard let rawValue = userDefaults.string(forKey: StorageKey.sessionFilter),
              let filter = AppVolumeSessionFilter(rawValue: rawValue) else {
            return .all
        }
        return filter
    }

    private static func loadAppGroupFilter(from userDefaults: UserDefaults) -> AppVolumeAppGroup? {
        guard let rawValue = userDefaults.string(forKey: StorageKey.appGroupFilter) else { return nil }
        return AppVolumeAppGroup(rawValue: rawValue)
    }

    private static func loadSessionSort(from userDefaults: UserDefaults) -> AppVolumeSessionSort {
        guard let rawValue = userDefaults.string(forKey: StorageKey.sessionSort),
              let sort = AppVolumeSessionSort(rawValue: rawValue) else {
            return .recent
        }
        return sort
    }

    private static func loadMasterVolumeLimit(from userDefaults: UserDefaults) -> Double {
        let value = userDefaults.object(forKey: StorageKey.masterVolumeLimit) as? Double ?? 1
        return min(max(value.isFinite ? value : 1, 0.1), 1)
    }

    /// 从“仅耳机”迁移到“所有输出”的上限策略时，保留用户曾手动关闭自动拉回的选择。
    /// 新键一旦存在就始终优先，避免旧键在后续启动时覆盖新的设置。
    private static func loadEnforcesMasterVolumeLimit(from userDefaults: UserDefaults) -> Bool {
        if let enabled = userDefaults.object(forKey: StorageKey.enforcesMasterVolumeLimit) as? Bool {
            return enabled
        }
        guard let legacyEnabled = userDefaults.object(
            forKey: StorageKey.legacyLimitsHeadphoneVolume
        ) as? Bool else {
            return true
        }
        userDefaults.set(legacyEnabled, forKey: StorageKey.enforcesMasterVolumeLimit)
        return legacyEnabled
    }

    private static func loadPresets(from userDefaults: UserDefaults) -> [AppVolumePreset] {
        guard let data = userDefaults.data(forKey: StorageKey.presets),
              let decoded = try? JSONDecoder().decode([AppVolumePreset].self, from: data) else {
            return []
        }
        return decoded
    }

    private static func loadCustomEqualizers(from userDefaults: UserDefaults) -> [AppVolumeCustomEqualizer] {
        guard let data = userDefaults.data(forKey: StorageKey.customEqualizers),
              let decoded = try? JSONDecoder().decode([AppVolumeCustomEqualizer].self, from: data) else {
            return []
        }
        return decoded.map { $0.normalized() }
    }

    private static func loadAutomationRules(from userDefaults: UserDefaults) -> [AppVolumeAutomationRule] {
        guard let data = userDefaults.data(forKey: StorageKey.automationRules),
              let decoded = try? JSONDecoder().decode([AppVolumeAutomationRule].self, from: data) else {
            return []
        }
        return decoded
    }

    private static func loadAutomationExecutions(from userDefaults: UserDefaults) -> [AppVolumeAutomationExecution] {
        guard let data = userDefaults.data(forKey: StorageKey.automationExecutions),
              let entries = try? JSONDecoder().decode([AppVolumeAutomationExecution].self, from: data) else { return [] }
        return Array(entries.prefix(20))
    }

    private static func automationApplicationKeys(
        from executions: [AppVolumeAutomationExecution]
    ) -> Set<String> {
        Set(executions.compactMap { execution in
            guard let outputDeviceUID = execution.outputDeviceUID, !outputDeviceUID.isEmpty else {
                return nil
            }
            return automationApplicationKey(
                ruleID: execution.ruleID,
                outputDeviceUID: outputDeviceUID,
                date: execution.executedAt
            )
        })
    }

    private static func legacyAutomationExecutionIndex(
        ruleID: UUID,
        outputDeviceName: String,
        date: Date,
        executions: [AppVolumeAutomationExecution]
    ) -> Int? {
        executions.firstIndex { execution in
            execution.ruleID == ruleID
                && execution.outputDeviceUID == nil
                && execution.outputDeviceName == outputDeviceName
                && Calendar.current.isDate(execution.executedAt, inSameDayAs: date)
        }
    }

    private static func automationApplicationKey(
        ruleID: UUID,
        outputDeviceUID: String,
        date: Date
    ) -> String {
        let dayKey = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
        return "\(ruleID.uuidString)|\(outputDeviceUID)|\(dayKey)"
    }

    private static func loadMeetingDuckingFactor(from userDefaults: UserDefaults) -> Double {
        let factor = userDefaults.object(forKey: StorageKey.meetingDuckingFactor) as? Double ?? 0.4
        return min(max(factor.isFinite ? factor : 0.4, 0.1), 0.8)
    }

    private static func loadDuckedVolumes(
        from userDefaults: UserDefaults,
        maximumGain: Double
    ) -> [String: AppVolumeDuckingState] {
        guard let data = userDefaults.data(forKey: StorageKey.duckedVolumes) else { return [:] }
        if let values = try? JSONDecoder().decode([String: AppVolumeDuckingState].self, from: data) {
            return values.mapValues { state in
                AppVolumeDuckingState(
                    originalVolume: min(max(state.originalVolume.isFinite ? state.originalVolume : 1, 0), maximumGain),
                    duckedVolume: min(max(state.duckedVolume.isFinite ? state.duckedVolume : 1, 0), maximumGain),
                    needsDucking: state.needsDucking
                )
            }
        }
        guard let legacyValues = try? JSONDecoder().decode([String: Double].self, from: data) else {
            return [:]
        }
        return legacyValues.mapValues { value in
            let normalizedVolume = min(max(value.isFinite ? value : 1, 0), maximumGain)
            return AppVolumeDuckingState(
                originalVolume: normalizedVolume,
                duckedVolume: normalizedVolume,
                needsDucking: false
            )
        }
    }

    private static func loadDevicePresetBindings(from userDefaults: UserDefaults) -> [String: UUID] {
        guard let data = userDefaults.data(forKey: StorageKey.devicePresetBindings),
              let values = try? JSONDecoder().decode([String: UUID].self, from: data) else { return [:] }
        return values
    }

    enum StorageKey {
        static let enabled = "appVolume.enabled"
        static let profiles = "appVolume.profiles.v1"
        static let permissionGranted = "appVolume.permissionGranted"
        static let outputVolumeMemory = "appVolume.outputVolumeMemory.v1"
        static let volumeStep = "appVolume.volumeStep.v1"
        static let sessionFilter = "appVolume.sessionFilter.v1"
        static let boostEnabled = "appVolume.boostEnabled.v1"
        static let presets = "appVolume.presets.v1"
        static let automationRules = "appVolume.automationRules.v1"
        static let appGroupFilter = "appVolume.appGroupFilter.v1"
        static let sessionSort = "appVolume.sessionSort.v1"
        static let searchQuery = "appVolume.searchQuery.v1"
        static let masterVolumeLimit = "appVolume.masterVolumeLimit.v1"
        static let enforcesMasterVolumeLimit = "appVolume.enforcesMasterVolumeLimit.v1"
        /// v1.1.4 前的“耳机连接时自动应用上限”设置，只在首次迁移时读取。
        static let legacyLimitsHeadphoneVolume = "appVolume.limitsHeadphoneVolume.v1"
        static let automationExecutions = "appVolume.automationExecutions.v1"
        static let meetingDuckingEnabled = "appVolume.meetingDuckingEnabled.v1"
        static let meetingDuckingFactor = "appVolume.meetingDuckingFactor.v1"
        static let duckedVolumes = "appVolume.duckedVolumes.v1"
        static let devicePresetBindings = "appVolume.devicePresetBindings.v1"
        static let customEqualizers = "appVolume.customEqualizers.v1"
        static let presetTombstones = "appVolume.presetTombstones.v1"
        static let equalizerTombstones = "appVolume.equalizerTombstones.v1"
        static let menuBarDisplayMode = "appVolume.menuBarDisplayMode.v1"
        static let notificationClipping = "appVolume.notificationClipping.v1"
        static let notificationAutomation = "appVolume.notificationAutomation.v1"
        static let notificationHearing = "appVolume.notificationHearing.v1"
    }
}
