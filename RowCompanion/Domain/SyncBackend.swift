import Foundation

/// Versioned wire payloads contain metadata only, never imported document bytes.
public enum SyncPayload: Codable, Equatable, Sendable {
    case project(ProjectRecord)
    case piece(PieceRecord)
    case counter(NamedCounter)
    case note(pieceID: UUID, text: String)
    case reference(ReferenceState)
    case document(PatternDocumentRecord)
    case rowEvent(RowEvent)
}

public struct SyncEnvelope: Codable, Equatable, Sendable {
    public let version: Int
    public let payload: SyncPayload

    public init(payload: SyncPayload) {
        self.version = 1
        self.payload = payload
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> SyncEnvelope {
        let envelope = try JSONDecoder().decode(SyncEnvelope.self, from: data)
        guard envelope.version == 1 else { throw SyncBackendError.unsupportedVersion }
        return envelope
    }

    /// An event's operation identity is its durable event identity.
    public static func rowOperation(_ event: RowEvent, baseRevision: UInt64) throws -> SyncOperation {
        SyncOperation(id: event.id, entityID: event.pieceID, entityKind: .piece,
                      mutationKind: .rowEvent, baseRevision: baseRevision,
                      payload: try SyncEnvelope(payload: .rowEvent(event)).encoded(),
                      createdAt: event.createdAt)
    }
}

public enum SyncBackendError: Error, Equatable {
    case unsupportedVersion
    case identityCollision
    case invalidResponse
    case account(SyncAccountState)
    case network
    case retry
}

/// A transport must create immutable records and reject an ID reused for different bytes.
public protocol SyncTransport {
    func accountState() async throws -> SyncAccountState
    func deliver(_ operation: SyncOperation) async throws
}

/// A persistable outbox. Callers must durably save additions before delivery and
/// save acknowledgements afterwards; a crash between these steps safely replays.
public struct SyncOutbox: Codable, Equatable, Sendable {
    public private(set) var pending: [SyncOperation] = []

    public init() {}

    public mutating func enqueue(_ operation: SyncOperation) throws {
        if let existing = pending.first(where: { $0.id == operation.id }) {
            guard existing == operation else { throw SyncBackendError.identityCollision }
            return
        }
        pending.append(operation)
    }

    public mutating func acknowledge(_ operation: SyncOperation) throws {
        guard let index = pending.firstIndex(where: { $0.id == operation.id }),
              pending[index] == operation else { throw SyncBackendError.identityCollision }
        pending.remove(at: index)
    }
}

/// Delivers one pre-persisted operation at a time. No transport method is called
/// without explicit iCloud preference. The caller owns persistence and retry timing.
public enum SyncDelivery {
    public static func sendNext(
        preference: SyncPreference = .localOnly,
        outbox: SyncOutbox,
        transport: any SyncTransport
    ) async -> SyncDeliveryResult {
        guard preference == .iCloud else { return .pausedLocalOnly }
        guard let operation = outbox.pending.first else { return .nothingPending }
        do {
            let account = try await transport.accountState()
            guard account == .available else { return .account(account) }
            try await transport.deliver(operation)
            return .delivered(operation)
        } catch let error as SyncBackendError {
            switch error {
            case .account(let state): return .account(state)
            case .network: return .waitingForNetwork
            case .identityCollision: return .identityCollision
            default: return .retryScheduled
            }
        } catch {
            return .retryScheduled
        }
    }
}

public enum SyncDeliveryResult: Equatable, Sendable {
    case pausedLocalOnly
    case nothingPending
    case delivered(SyncOperation)
    case account(SyncAccountState)
    case waitingForNetwork
    case retryScheduled
    case identityCollision
}

public enum SyncHistoryComparison: Equatable, Sendable {
    case identical
    case localExtendsRemote
    case remoteExtendsLocal
    /// Both complete branches are returned for explicit resolution and retention.
    case conflict(local: [RowEvent], remote: [RowEvent])
}

public enum SyncHistory {
    public static func compare(local: [RowEvent], remote: [RowEvent]) -> SyncHistoryComparison {
        let localIDs = Set(local.map(\.id))
        let remoteIDs = Set(remote.map(\.id))
        guard localIDs.count == local.count, remoteIDs.count == remote.count,
              Set((local + remote).map(\.pieceID)).count <= 1 else {
            return .conflict(local: local, remote: remote)
        }
        let sharedCount = min(local.count, remote.count)
        guard Array(local.prefix(sharedCount)) == Array(remote.prefix(sharedCount)) else {
            return .conflict(local: local, remote: remote)
        }
        if local.count == remote.count { return .identical }
        return local.count > remote.count ? .localExtendsRemote : .remoteExtendsLocal
    }
}
