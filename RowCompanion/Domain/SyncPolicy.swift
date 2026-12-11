import Foundation

public enum SyncPolicy {
    /// Local-only is the migration-safe default and never requires an account,
    /// entitlement, network, or sign-in.
    public static let defaultPreference: SyncPreference = .localOnly

    public static func status(
        preference: SyncPreference,
        account: SyncAccountState,
        pendingOperationCount: Int,
        unresolvedConflictCount: Int,
        networkAvailable: Bool
    ) -> SyncStatus {
        let delivery: SyncDeliveryState
        if preference == .localOnly {
            delivery = .pausedLocalOnly
        } else if unresolvedConflictCount > 0 {
            delivery = .conflictNeedsResolution
        } else {
            switch account {
            case .noAccount, .restricted:
                delivery = .waitingForAccount
            case .temporarilyUnavailable:
                delivery = .retryScheduled
            case .quotaExceeded:
                delivery = .quotaExceeded
            case .available:
                delivery = networkAvailable
                    ? (pendingOperationCount > 0 ? .uploading : .synchronized)
                    : .waitingForNetwork
            }
        }
        return SyncStatus(
            preference: preference,
            account: account,
            delivery: delivery,
            pendingOperationCount: pendingOperationCount
        )
    }

    /// Operation delivery is idempotent: one operation id may be observed once
    /// and replayed safely. The implementation never decrements a count here.
    public static func deduplicatedOperations(_ operations: [SyncOperation]) -> [SyncOperation] {
        var seen = Set<UUID>()
        var result: [SyncOperation] = []
        for operation in operations.sorted(by: { $0.createdAt < $1.createdAt }) {
            if seen.insert(operation.id).inserted {
                result.append(operation)
            }
        }
        return result
    }
}

public enum RowHistorySyncResult: Equatable, Sendable {
    case synchronized
    case localIsSuperset
    case remoteIsSuperset
    case conflict(SyncConflict)
}

public enum RowHistorySyncPlanner {
    /// Merges only the set of stable row event identities. Identical replay
    /// deliveries collapse to one event. Neither branch is ever summed and
    /// divergent offline branches return an explicit conflict.
    public static func reconcile(
        entityID: UUID,
        localRevision: UInt64,
        remoteRevision: UInt64,
        localEventIDs: Set<UUID>,
        remoteEventIDs: Set<UUID>
    ) -> RowHistorySyncResult {
        if localEventIDs == remoteEventIDs {
            return .synchronized
        }
        if remoteEventIDs.isSuperset(of: localEventIDs) {
            return .remoteIsSuperset
        }
        if localEventIDs.isSuperset(of: remoteEventIDs) {
            return .localIsSuperset
        }

        return .conflict(SyncConflict(
            entityID: entityID,
            entityKind: .piece,
            localRevision: localRevision,
            remoteRevision: remoteRevision
        ))
    }
}
