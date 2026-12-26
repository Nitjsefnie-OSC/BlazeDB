import XCTest
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
@testable import BlazeDBCore

final class MVCCRollbackAfterFailedSyncTests: XCTestCase {
    /// Fails: `rollback()` reports success although nothing has synced the cut of the log.
    func testRollbackThrowsWhileTheLogCannotBeSynced() throws {
        try withFailedCommit { transaction, _ in
            XCTAssertThrowsError(try transaction.rollback(), "the log cannot be synced, so the commit can come back")
        }
    }

    /// Passes: the same failed commit without a rollback. Nothing reports success before the log can be synced again.
    func testFailedCommitAloneReportsNoSuccess() throws {
        try withFailedCommit { transaction, read in
            XCTAssertThrowsError(try transaction.commit(), "the log still cannot be synced")
            DurabilityManager._setSyncFailureForTests(false)
            try transaction.commit()
            XCTAssertEqual(try read()?.storage["n"], .int(1))
        }
    }

    /// Runs `body` after a commit that failed because the log could not be synced. The sync still fails then.
    private func withFailedCommit(_ body: (MVCCTransaction, () throws -> BlazeDataRecord?) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try PageStore(
            fileURL: dir.appendingPathComponent("test.db"), key: SymmetricKey(size: .bits256), walMode: .unified)
        defer { store.close() }
        defer { DurabilityManager._setSyncFailureForTests(false) }

        let versions = VersionManager(), id = UUID()
        let transaction = MVCCTransaction(versionManager: versions, pageStore: store)
        try transaction.write(recordID: id, record: BlazeDataRecord(["n": .int(1)]))
        DurabilityManager._setSyncFailureForTests(true)
        XCTAssertThrowsError(try transaction.commit())
        try body(transaction) { try MVCCTransaction(versionManager: versions, pageStore: store).read(recordID: id) }
    }
}
