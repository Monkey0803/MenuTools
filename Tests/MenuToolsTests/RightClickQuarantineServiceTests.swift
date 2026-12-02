import Darwin
import Foundation
import Testing
@testable import MenuTools

private func temporaryQuarantineDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("MenuToolsQuarantine-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func markQuarantined(_ url: URL) throws {
    let result = url.path.withCString { path in
        "com.apple.quarantine".withCString { name in
            "0081;00000000;MenuToolsTests".withCString { value in
                setxattr(path, name, value, strlen(value), 0, 0)
            }
        }
    }
    if result != 0 { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
}

private func isQuarantined(_ url: URL) -> Bool {
    url.path.withCString { path in
        "com.apple.quarantine".withCString { name in
            getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW) >= 0
        }
    }
}

@Test("应用包递归移除隔离标记且不跟随符号链接")
func quarantineServiceHandlesAppBundle() throws {
    let root = try temporaryQuarantineDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let app = root.appendingPathComponent("Tool.app")
    let contents = app.appendingPathComponent("Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    let executable = contents.appendingPathComponent("Tool")
    try Data("binary".utf8).write(to: executable)
    let outside = root.appendingPathComponent("outside")
    try Data("outside".utf8).write(to: outside)
    try FileManager.default.createSymbolicLink(at: contents.appendingPathComponent("linked"), withDestinationURL: outside)
    for url in [app, contents, executable, outside] { try markQuarantined(url) }
    let result = try RightClickQuarantineService.remove(at: app)
    #expect(result.removedCount == 3)
    #expect(result.failures.isEmpty)
    #expect(!isQuarantined(app) && !isQuarantined(contents) && !isQuarantined(executable))
    #expect(isQuarantined(outside))
}

@Test("安装包和磁盘映像仅处理选中项并区分无标记")
func quarantineServiceHandlesInstallers() throws {
    let root = try temporaryQuarantineDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    for name in ["Setup.pkg", "Image.dmg"] {
        let url = root.appendingPathComponent(name)
        try Data("sample".utf8).write(to: url)
        try markQuarantined(url)
        #expect(try RightClickQuarantineService.remove(at: url).removedCount == 1)
        #expect(!isQuarantined(url))
        #expect(try RightClickQuarantineService.remove(at: url).removedCount == 0)
    }
}

@Test("隔离标记服务拒绝伪装文件和符号链接并记录局部失败")
func quarantineServiceValidatesAndReportsFailures() throws {
    let root = try temporaryQuarantineDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let fake = root.appendingPathComponent("Fake.app")
    try Data().write(to: fake)
    #expect(throws: (any Error).self) { try RightClickQuarantineService.remove(at: fake) }
    let app = root.appendingPathComponent("Real.app")
    try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
    try markQuarantined(app)
    let link = root.appendingPathComponent("Link.app")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: app)
    #expect(throws: (any Error).self) { try RightClickQuarantineService.remove(at: link) }
    let result = try RightClickQuarantineService.remove(at: app, remover: { _ in errno = EACCES; return -1 })
    #expect(result.removedCount == 0)
    #expect(result.failures.count == 1)
    #expect(isQuarantined(app))
}

@Test("目录形式安装包递归处理并报告部分失败")
func quarantineServiceHandlesPackageDirectoryPartialFailure() throws {
    let root = try temporaryQuarantineDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let package = root.appendingPathComponent("Installer.pkg")
    try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
    let payload = package.appendingPathComponent("Payload")
    try Data("payload".utf8).write(to: payload)
    try markQuarantined(package)
    try markQuarantined(payload)
    let result = try RightClickQuarantineService.remove(at: package, remover: { item in
        if item.lastPathComponent == "Payload" { errno = EACCES; return -1 }
        return item.path.withCString { path in
            "com.apple.quarantine".withCString { name in removexattr(path, name, XATTR_NOFOLLOW) }
        }
    })
    #expect(result.removedCount == 1)
    #expect(result.failures.count == 1)
    #expect(result.failures.first?.isPermissionDenied == true)
    #expect(!isQuarantined(package) && isQuarantined(payload))
}
