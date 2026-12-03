import XCTest
@testable import RowCompanion

final class SyncPolicyTests: XCTestCase {
    private let entityID = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!

    func testLocalOnlyIsDefaultAndDoesNotRequireAccount() {
        let status = SyncPolicy.status(
            preference: .localOnly,
            account: .noAccount,
            pendingOperationCount: 0,
            unresolvedConflictCount: 0,
            networkAvailable: false
        )
        XCTAssertEqual(status.preference, .localOnly)
        XCTAssertEqual(status.delivery, .pausedLocalOnly)
    }

    func testOperationReplayUsesStableIdentity() {
        let operation = SyncOperation(
            entityID: entityID,
            entityKind: .piece,
            mutationKind: .rowEvent,
            baseRevision: 1,
            payload: Data([1, 2, 3])
        )
        let replayed = [operation, operation]
        XCTAssertEqual(SyncPolicy.deduplicatedOperations(replayed).count, 1)
    }

    func testDifferentOfflineBranchesRequireConflictResolution() {
        let local = Set([UUID(), UUID()])
        let remote = Set([UUID(), UUID()])
        let result = RowHistorySyncPlanner.reconcile(
            entityID: entityID,
            localRevision: 4,
            remoteRevision: 4,
            localEventIDs: local,
            remoteEventIDs: remote
        )
        if case .conflict(let conflict) = result {
            XCTAssertEqual(conflict.resolution, .unresolved)
            XCTAssertEqual(conflict.entityKind, .piece)
        } else {
            XCTFail("divergent event sets must not be silently summed")
        }
    }

    func testSupersetHistoryDoesNotReplayLocalEvents() {
        let base = UUID()
        let remoteOnly = UUID()
        let result = RowHistorySyncPlanner.reconcile(
            entityID: entityID,
            localRevision: 2,
            remoteRevision: 3,
            localEventIDs: [base],
            remoteEventIDs: [base, remoteOnly]
        )
        XCTAssertEqual(result, .remoteIsSuperset)
    }

    func testUnavailableAndQuotaStatesStayVisible() {
        XCTAssertEqual(
            SyncPolicy.status(preference: .iCloud, account: .temporarilyUnavailable, pendingOperationCount: 3, unresolvedConflictCount: 0, networkAvailable: true).delivery,
            .retryScheduled
        )
        XCTAssertEqual(
            SyncPolicy.status(preference: .iCloud, account: .quotaExceeded, pendingOperationCount: 3, unresolvedConflictCount: 0, networkAvailable: true).delivery,
            .quotaExceeded
        )
    }
}
