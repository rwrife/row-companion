import Foundation

/// The only supported sync mode for the current architecture. The default is
/// always local-only; enabling iCloud requires a later opt-in and entitlements.
public enum SyncPreference: String, Codable, Equatable, Sendable {
    case localOnly
    case iCloud
}

public enum SyncAccountState: String, Codable, Equatable, Sendable {
    case available
    case noAccount
    case restricted
    case temporarilyUnavailable
    case quotaExceeded
}

public enum SyncDeliveryState: String, Codable, Equatable, Sendable {
    case pausedLocalOnly
    case waitingForAccount
    case waitingForNetwork
    case retryScheduled
    case uploading
    case synchronized
    case conflictNeedsResolution
    case quotaExceeded
}

public enum SyncEntityKind: String, Codable, Equatable, Sendable {
    case project
    case piece
    case counter
    case note
    case reference
    case document
    case checkpoint
    case reminder
}

public enum SyncMutationKind: String, Codable, Equatable, Sendable {
    case upsert
    case delete
    case rowEvent
}

/// Stable, independently deliverable operation identity. Re-delivering an
/// operation with the same id is a no-op, preventing replayed row increments.
public struct SyncOperation: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let entityID: UUID
    public let entityKind: SyncEntityKind
    public let mutationKind: SyncMutationKind
    public let baseRevision: UInt64
    public let payload: Data
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        entityID: UUID,
        entityKind: SyncEntityKind,
        mutationKind: SyncMutationKind,
        baseRevision: UInt64,
        payload: Data,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.entityID = entityID
        self.entityKind = entityKind
        self.mutationKind = mutationKind
        self.baseRevision = baseRevision
        self.payload = payload
        self.createdAt = createdAt
    }
}

public struct SyncStatus: Codable, Equatable, Sendable {
    public let preference: SyncPreference
    public let account: SyncAccountState
    public let delivery: SyncDeliveryState
    public let pendingOperationCount: Int

    public init(
        preference: SyncPreference,
        account: SyncAccountState,
        delivery: SyncDeliveryState,
        pendingOperationCount: Int
    ) {
        self.preference = preference
        self.account = account
        self.delivery = delivery
        self.pendingOperationCount = pendingOperationCount
    }
}

public enum SyncConflictResolution: String, Codable, Equatable, Sendable {
    case unresolved
    case keepLocal
    case keepRemote
}

public struct SyncConflict: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let entityID: UUID
    public let entityKind: SyncEntityKind
    public let localRevision: UInt64
    public let remoteRevision: UInt64
    public var resolution: SyncConflictResolution

    public init(
        id: UUID = UUID(),
        entityID: UUID,
        entityKind: SyncEntityKind,
        localRevision: UInt64,
        remoteRevision: UInt64,
        resolution: SyncConflictResolution = .unresolved
    ) {
        self.id = id
        self.entityID = entityID
        self.entityKind = entityKind
        self.localRevision = localRevision
        self.remoteRevision = remoteRevision
        self.resolution = resolution
    }
}
