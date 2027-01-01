import Flutter
import UIKit
import XCTest
import Security
@testable import Runner

class RunnerTests: XCTestCase {

  func testExample() {
    // If you add code to the Runner application, consider adding tests here.
    // See https://developer.apple.com/documentation/xctest for more information about using XCTest.
  }

}

final class ChatPdfPreviewTests: XCTestCase {
  private func pdf(width: CGFloat) -> Data {
    let bounds = CGRect(x: 0, y: 0, width: width, height: 324)
    return UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
      for color in [UIColor.black, UIColor.white] {
        context.beginPage()
        context.cgContext.setFillColor(color.cgColor)
        context.cgContext.fill(bounds)
      }
    }
  }

  func testDrawsOnlyTheFirstPageIntoFixedRGBAStorage() throws {
    let pixels = try XCTUnwrap(ChatPdfPreview.firstPage(pdf(width: 252)))
    XCTAssertEqual(pixels.count, 126 * 162 * 4)
    let center = (81 * 126 + 63) * 4
    XCTAssertEqual(Array(pixels[center..<(center + 4)]), [0, 0, 0, 255])
  }

  func testRejectsSmallFileWithExcessivePageSize() {
    let oversized = pdf(width: 4097)
    XCTAssertLessThan(oversized.count, 1048576)
    XCTAssertNil(ChatPdfPreview.firstPage(oversized))
    XCTAssertNil(ChatPdfPreview.firstPage(Data("%PDF-1.4".utf8)))
  }
}

final class ChatStorageTests: XCTestCase {
  func testScope() {
    for key in ["azm.chat.outbox", "azm.chat.direct.v1", "azm.chat.history.key.v2",
                "az.friend.device.1.7", "az.friend.device.1.7.inbox"] {
      XCTAssertTrue(ChatStorage.accepts(key))
    }
    for key in ["", "azm.chat.history.key", "azm.chat.history.key.v2.other", "azm.chat.direct",
                "azm.chat.direct.v1.other", "az.friend.device.1.", "az.friend.device.1.07", "az.friend.device.1.-1",
                "az.friend.device.1.0", "az.friend.device.1.7.inbox.other", "token", "azm.chat.outbox.1"] {
      XCTAssertFalse(ChatStorage.accepts(key))
    }
  }

  func testProtectsExistingQueueAndRecreatedFolder() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let folder = root.appendingPathComponent("chat_outbox", isDirectory: true)
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: root) }
    let file = folder.appendingPathComponent("pending")
    let contents = Data([1, 2, 3])
    try contents.write(to: file)
    XCTAssertTrue(ChatStorage.protectFolder(create: false, under: root))
    XCTAssertEqual(try Data(contentsOf: file), contents)
    XCTAssertEqual(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    try files.removeItem(at: folder)
    XCTAssertTrue(ChatStorage.protectFolder(create: true, under: root))
    try files.removeItem(at: folder)
    try files.createSymbolicLink(at: folder, withDestinationURL: root)
    XCTAssertFalse(ChatStorage.protectFolder(create: true, under: root))
  }

  func testKeepsExistingBytesDuringKeyUpgrade() throws {
    checkKeyUpgrade("az.friend.device.1.101")
  }

  func testLaunchRepairsHistoryExclusionWithoutCreatingOrReplacingFiles() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try files.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: root) }
    XCTAssertNil(ChatStorage.historyDirectory(create: false, under: root))
    XCTAssertTrue(try files.contentsOfDirectory(atPath: root.path).isEmpty)

    var folder = root.appendingPathComponent("chat_history", isDirectory: true)
    try files.createDirectory(at: folder, withIntermediateDirectories: false)
    let filesToKeep = ["", "-journal", "-wal", "-shm"].map {
      folder.appendingPathComponent("azaman_history_v2.db" + $0)
    }
    let bytes = Data([1, 2, 3])
    for file in filesToKeep { try bytes.write(to: file) }
    var flags = URLResourceValues()
    flags.isExcludedFromBackup = false
    try folder.setResourceValues(flags)
    for _ in 0..<2 {
      let repaired = try XCTUnwrap(ChatStorage.historyDirectory(create: false, under: root))
      XCTAssertEqual(repaired, folder)
      XCTAssertEqual(try repaired.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
      for file in filesToKeep { XCTAssertEqual(try Data(contentsOf: file), bytes) }
    }
  }

  func testProtectsHistoryDirectoryAndRefusesRedirects() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try files.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: root) }
    let folder = try XCTUnwrap(ChatStorage.historyDirectory(under: root))
    XCTAssertEqual(folder.lastPathComponent, "chat_history")
    XCTAssertEqual(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    let journal = folder.appendingPathComponent("azaman_history_v2.db-wal")
    let bytes = Data([1, 2, 3])
    try bytes.write(to: journal)
    XCTAssertEqual(ChatStorage.historyDirectory(under: root), folder)
    XCTAssertEqual(try Data(contentsOf: journal), bytes)
    try files.removeItem(at: folder)
    try files.createSymbolicLink(at: folder, withDestinationURL: root)
    XCTAssertNil(ChatStorage.historyDirectory(under: root))
  }

  func testKeepsExistingDirectHistoryOnThisDevice() {
    checkKeyUpgrade("azm.chat.direct.v1")
    checkKeyUpgrade("azm.chat.history.key.v2")
  }

  private func checkKeyUpgrade(_ key: String) {
    let service = "test." + UUID().uuidString
    let lookup: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key
    ]
    XCTAssertEqual(ChatStorage.prepare(key, service: service), "absent")
    let bytes = Data(UUID().uuidString.utf8)
    var legacy = lookup
    legacy[kSecValueData as String] = bytes
    legacy[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
    XCTAssertEqual(SecItemAdd(legacy as CFDictionary, nil), errSecSuccess)
    defer { SecItemDelete(lookup as CFDictionary) }
    for _ in 0..<2 {
      XCTAssertEqual(ChatStorage.prepare(key, service: service), "present")
    }
    var query = lookup
    query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    query[kSecReturnData as String] = true
    var item: CFTypeRef?
    XCTAssertEqual(SecItemCopyMatching(query as CFDictionary, &item), errSecSuccess)
    XCTAssertEqual(item as? Data, bytes)
    let next = Data(UUID().uuidString.utf8)
    XCTAssertTrue(ChatStorage.save(key, bytes: next, service: service))
    XCTAssertFalse(ChatStorage.save(key, bytes: Data(), service: service))
    XCTAssertEqual(SecItemCopyMatching(query as CFDictionary, &item), errSecSuccess)
    XCTAssertEqual(item as? Data, next)
  }
}
