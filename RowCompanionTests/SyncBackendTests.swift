import XCTest
@testable import RowCompanion

private final class FakeSyncTransport: SyncTransport {
    var calls = 0
    var state: SyncAccountState = .available
    var error: SyncBackendError?
    var records: [UUID: SyncOperation] = [:]

    func accountState() async throws -> SyncAccountState {
        calls += 1
        return state
    }

    func deliver(_ operation: SyncOperation) async throws {
        calls += 1
        if let error { throw error }
        if let old = records[operation.id], old != operation {
            throw SyncBackendError.identityCollision
        }
        records[operation.id] = operation
    }
}

final class SyncBackendTests: XCTestCase {
    private func event(id: UUID = UUID(), pieceID: UUID, sequence: Int) -> RowEvent {
        RowEvent(id: id, pieceID: pieceID, sequence: sequence, kind: .completeRow,
                 before: sequence - 1, after: sequence, createdAt: Date(timeIntervalSince1970: 100))
    }

    func testOutboxPersistenceReplayAndCollision() async throws {
        let row = event(pieceID: UUID(), sequence: 1)
        let operation = try SyncEnvelope.rowOperation(row, baseRevision: 0)
        XCTAssertEqual(operation.id, row.id)
        var outbox = SyncOutbox()
        try outbox.enqueue(operation)
        try outbox.enqueue(operation)
        outbox = try JSONDecoder().decode(SyncOutbox.self, from: JSONEncoder().encode(outbox))
        let transport = FakeSyncTransport()
        let paused = await SyncDelivery.sendNext(outbox: outbox, transport: transport)
        XCTAssertEqual(paused, .pausedLocalOnly)
        XCTAssertEqual(transport.calls, 0)
        let first = await SyncDelivery.sendNext(preference: .iCloud, outbox: outbox, transport: transport)
        let replay = await SyncDelivery.sendNext(preference: .iCloud, outbox: outbox, transport: transport)
        XCTAssertEqual(first, .delivered(operation))
        XCTAssertEqual(replay, .delivered(operation))
        XCTAssertEqual(transport.records.count, 1)
        var altered = operation
        altered = SyncOperation(id: altered.id, entityID: altered.entityID, entityKind: .piece,
                                mutationKind: .rowEvent, baseRevision: 9, payload: altered.payload,
                                createdAt: altered.createdAt)
        XCTAssertThrowsError(try outbox.enqueue(altered))
        try outbox.acknowledge(operation)
        XCTAssertTrue(outbox.pending.isEmpty)
    }

    func testDeliveryFailuresDoNotAcknowledge() async throws {
        let operation = try SyncEnvelope.rowOperation(event(pieceID: UUID(), sequence: 1), baseRevision: 0)
        var outbox = SyncOutbox()
        try outbox.enqueue(operation)
        let transport = FakeSyncTransport()
        transport.state = .noAccount
        let noAccount = await SyncDelivery.sendNext(preference: .iCloud, outbox: outbox, transport: transport)
        XCTAssertEqual(noAccount, .account(.noAccount))
        transport.state = .available
        transport.error = .network
        let network = await SyncDelivery.sendNext(preference: .iCloud, outbox: outbox, transport: transport)
        XCTAssertEqual(network, .waitingForNetwork)
        transport.error = .account(.quotaExceeded)
        let quota = await SyncDelivery.sendNext(preference: .iCloud, outbox: outbox, transport: transport)
        XCTAssertEqual(quota, .account(.quotaExceeded))
        transport.error = .retry
        let retry = await SyncDelivery.sendNext(preference: .iCloud, outbox: outbox, transport: transport)
        XCTAssertEqual(retry, .retryScheduled)
        transport.error = .identityCollision
        let collision = await SyncDelivery.sendNext(preference: .iCloud, outbox: outbox, transport: transport)
        XCTAssertEqual(collision, .identityCollision)
        XCTAssertEqual(outbox.pending, [operation])
    }

    func testDivergentAndCorruptHistoriesRetainBothBranches() {
        let piece = UUID()
        let common = event(pieceID: piece, sequence: 1)
        let local = [common, event(pieceID: piece, sequence: 2)]
        let remote = [common, event(pieceID: piece, sequence: 2)]
        XCTAssertEqual(SyncHistory.compare(local: local, remote: remote), .conflict(local: local, remote: remote))
        XCTAssertEqual(SyncHistory.compare(local: local, remote: [common]), .localExtendsRemote)
        let duplicate = [common, common]
        XCTAssertEqual(SyncHistory.compare(local: duplicate, remote: duplicate), .conflict(local: duplicate, remote: duplicate))
        let changed = event(id: common.id, pieceID: piece, sequence: 2)
        XCTAssertEqual(SyncHistory.compare(local: [common], remote: [changed]),
                       .conflict(local: [common], remote: [changed]))
    }

    func testMetadataRoundTripAndUnknownVersion() throws {
        let record = PatternDocumentRecord(id: UUID(), projectID: UUID(), relativePath: "documents/a.pdf",
                                           sha256: "abc", pageCount: 2)
        let envelope = SyncEnvelope(payload: .document(record))
        XCTAssertEqual(try SyncEnvelope.decode(envelope.encoded()), envelope)
        let invalid = String(decoding: try envelope.encoded(), as: UTF8.self)
            .replacingOccurrences(of: "\"version\":1", with: "\"version\":2")
        XCTAssertThrowsError(try SyncEnvelope.decode(Data(invalid.utf8))) {
            XCTAssertEqual($0 as? SyncBackendError, .unsupportedVersion)
        }
    }
}
