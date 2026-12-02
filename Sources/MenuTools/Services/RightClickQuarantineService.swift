import Darwin
import Foundation

enum RightClickQuarantineError: LocalizedError {
    case invalidTarget

    var errorDescription: String? { L("rc.quarantine.invalidTarget") }
}

struct RightClickQuarantineResult: Sendable {
    struct Failure: Sendable {
        let path: String
        let code: Int32

        var isPermissionDenied: Bool { code == EACCES || code == EPERM || code == EROFS }
        var message: String { String(cString: strerror(code)) }
    }

    var removedCount = 0
    var failures: [Failure] = []
}

/// 仅移除下载隔离属性。直接调用系统扩展属性 API，不启动 shell 或修改签名。
enum RightClickQuarantineService {
    private static let attribute = "com.apple.quarantine"

    static func validate(_ url: URL) throws {
        guard url.isFileURL, RightClickQuarantineTarget.isSupportedName(url.path) else {
            throw RightClickQuarantineError.invalidTarget
        }
        var info = stat()
        let code = url.path.withCString { lstat($0, &info) }
        guard code == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .ENOENT) }
        let kind = info.st_mode & mode_t(S_IFMT)
        let ext = url.pathExtension.lowercased()
        guard (ext == "app" && kind == mode_t(S_IFDIR)) ||
              (ext == "pkg" && (kind == mode_t(S_IFDIR) || kind == mode_t(S_IFREG))) ||
              (ext == "dmg" && kind == mode_t(S_IFREG)) else {
            throw RightClickQuarantineError.invalidTarget
        }
    }

    static func remove(at url: URL, remover: ((URL) -> Int32)? = nil) throws -> RightClickQuarantineResult {
        try validate(url)
        var result = RightClickQuarantineResult()
        func process(_ item: URL) {
            var info = stat()
            guard item.path.withCString({ lstat($0, &info) }) == 0 else {
                result.failures.append(.init(path: item.path, code: errno))
                return
            }
            // Finder 中的链接（包括包内链接）不应带我们写入包外位置。
            guard info.st_mode & mode_t(S_IFMT) != mode_t(S_IFLNK) else { return }
            let presence = item.path.withCString { path in
                attribute.withCString { name in getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW) }
            }
            if presence < 0 {
                if errno != ENOATTR { result.failures.append(.init(path: item.path, code: errno)) }
                return
            }
            let removed = remover?(item) ?? item.path.withCString { path in
                attribute.withCString { name in removexattr(path, name, XATTR_NOFOLLOW) }
            }
            if removed == 0 { result.removedCount += 1 }
            else if errno != ENOATTR { result.failures.append(.init(path: item.path, code: errno)) }
        }

        process(url)
        var info = stat()
        guard url.path.withCString({ lstat($0, &info) }) == 0 else { return result }
        if info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR) {
            let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isSymbolicLinkKey], options: []) { failedURL, error in
                let cocoa = error as NSError
                let underlying = cocoa.userInfo[NSUnderlyingErrorKey] as? NSError
                let code: Int32
                if let underlying, underlying.domain == NSPOSIXErrorDomain {
                    code = Int32(underlying.code)
                } else if cocoa.domain == NSCocoaErrorDomain &&
                            [NSFileReadNoPermissionError, NSFileWriteNoPermissionError].contains(cocoa.code) {
                    code = EACCES
                } else {
                    code = EIO
                }
                result.failures.append(.init(path: failedURL.path, code: code))
                return true
            }
            if let enumerator {
                while let child = enumerator.nextObject() as? URL { process(child) }
            } else {
                result.failures.append(.init(path: url.path, code: EACCES))
            }
        }
        return result
    }
}
