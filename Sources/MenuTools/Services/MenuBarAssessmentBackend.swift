//  通过 MenuBarAgent 的私有「assessment mode」断言隐藏菜单栏图标（macOS 27）。
//  移植自 Bar27（GPLv3）的 AssessmentBackend；上游又改编自 Ice PR #995
//  （MenuBarAssessmentAssertion27.swift）、Barometer 与 Thaw，三者同为 GPLv3。
//
//  实测（macOS 27.0.1，Ice #995）：Developer ID 签名的 App 约 56–72 ms 激活；
//  非 Developer ID 签名的 App 调用会「成功」但系统不采纳——这正是必须做生效性自检的原因。

import Foundation

/// 一条生效中的断言；`invalidate` 之后所有被它隐藏的图标立刻恢复。
final class MenuBarConcealmentToken {
    fileprivate let assertion: AnyObject
    let allowedBundleIDs: [String]

    fileprivate init(assertion: AnyObject, allowedBundleIDs: [String]) {
        self.assertion = assertion
        self.allowedBundleIDs = allowedBundleIDs
    }
}

@MainActor
enum MenuBarAssessmentBackend {
    enum Failure: Error, CustomStringConvertible {
        case unavailable
        case rejected(String)
        case timedOut

        var description: String {
            switch self {
            case .unavailable:
                return L("menuBar.organizer.error.frameworkUnavailable")
            case let .rejected(reason):
                return L("menuBar.organizer.error.assertionRejected", reason)
            case .timedOut:
                return L("menuBar.organizer.error.assertionTimeout")
            }
        }
    }

    private static let frameworkPath =
        "/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore"
    private static let configureSelector =
        NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")
    private static let activateSelector =
        NSSelectorFromString("activateWithConfiguration:completionHandler:")
    private static let invalidateSelector = NSSelectorFromString("invalidate")

    /// 保留全部系统图标编号：27.0 上 0 电量、2 时钟、6 Wi‑Fi、8 控制中心；
    /// 多授权一批编号，避免未来新增系统图标被误藏。
    private static let systemItems = (0 ... 63).map { NSNumber(value: $0) } as NSArray

    private static let classes: (configuration: AnyClass, assertion: AnyClass)? = {
        guard dlopen(frameworkPath, RTLD_NOW) != nil,
              let configuration = NSClassFromString("MBAssessmentModeConfiguration"),
              let assertion = NSClassFromString("MBAssessmentModeAssertion"),
              configuration.instancesRespond(to: configureSelector),
              assertion.instancesRespond(to: activateSelector),
              assertion.instancesRespond(to: invalidateSelector) else { return nil }
        return (configuration, assertion)
    }()

    static var isAvailable: Bool { classes != nil }

    static func activate(allowedBundleIDs: [String]) async throws -> MenuBarConcealmentToken {
        guard let classes,
              let configuration = (classes.configuration.alloc() as AnyObject)
                  .perform(configureSelector, with: systemItems, with: allowedBundleIDs as NSArray)?
                  .takeUnretainedValue(),
              let assertion = (classes.assertion.alloc() as AnyObject)
                  .perform(NSSelectorFromString("init"))?
                  .takeUnretainedValue() else {
            throw Failure.unavailable
        }

        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let once = OneShot()
                let completion: @convention(block) (Any?) -> Void = { error in
                    guard once.claim() else { return }
                    if let error {
                        continuation.resume(throwing: Failure.rejected(String(describing: error)))
                    } else {
                        continuation.resume()
                    }
                }
                _ = assertion.perform(activateSelector, with: configuration, with: completion)
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    guard once.claim() else { return }
                    continuation.resume(throwing: Failure.timedOut)
                }
            }
        } catch {
            _ = assertion.perform(invalidateSelector)
            NSLog("[MenuBarOrganizer] assertion activation failed: %@", String(describing: error))
            throw error
        }
        NSLog("[MenuBarOrganizer] assertion active, %ld allowed apps", allowedBundleIDs.count)
        return MenuBarConcealmentToken(assertion: assertion, allowedBundleIDs: allowedBundleIDs)
    }

    static func invalidate(_ token: MenuBarConcealmentToken) {
        _ = token.assertion.perform(invalidateSelector)
    }
}

/// completion handler 与超时定时器共用一次 resume 机会。
private final class OneShot: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.withLock {
            defer { claimed = true }
            return !claimed
        }
    }
}
