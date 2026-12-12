import Foundation
@preconcurrency import CloudKit

/// Construct only after a future explicit opt-in and CloudKit configuration.
/// Each operation is an immutable private-database record keyed by operation ID.
public struct CloudKitSyncTransport: SyncTransport {
    private let container: CKContainer
    private let database: CKDatabase

    public init(container: CKContainer) {
        self.container = container
        self.database = container.privateCloudDatabase
    }

    public func accountState() async throws -> SyncAccountState {
        do {
            switch try await container.accountStatus() {
            case .available: return .available
            case .noAccount: return .noAccount
            case .restricted: return .restricted
            case .temporarilyUnavailable, .couldNotDetermine: return .temporarilyUnavailable
            @unknown default: return .temporarilyUnavailable
            }
        } catch {
            throw Self.map(error)
        }
    }

    public func deliver(_ operation: SyncOperation) async throws {
        let id = CKRecord.ID(recordName: operation.id.uuidString)
        let data = try JSONEncoder().encode(operation)
        let record = CKRecord(recordType: "SyncOperation", recordID: id)
        record["operation"] = data as CKRecordValue
        do {
            let (results, _) = try await database.modifyRecords(
                saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: true
            )
            guard let result = results[id] else { throw SyncBackendError.invalidResponse }
            _ = try result.get()
        } catch {
            let itemError = Self.itemError(error, id: id)
            if let cloudError = itemError as? CKError, cloudError.code == .serverRecordChanged {
                do {
                    let existing = try await database.record(for: id)
                    guard let stored = existing["operation"] as? Data,
                          let previous = try? JSONDecoder().decode(SyncOperation.self, from: stored),
                          previous == operation else {
                        throw SyncBackendError.identityCollision
                    }
                    return
                } catch {
                    throw Self.map(error)
                }
            }
            throw Self.map(itemError)
        }
    }

    private static func itemError(_ error: Error, id: CKRecord.ID) -> Error {
        guard let cloudError = error as? CKError, cloudError.code == .partialFailure,
              let errors = cloudError.userInfo[CKPartialErrorsByItemIDKey] as? [CKRecord.ID: Error],
              let item = errors[id] else { return error }
        return item
    }

    private static func map(_ error: Error) -> SyncBackendError {
        if let error = error as? SyncBackendError { return error }
        guard let error = error as? CKError else { return .retry }
        switch error.code {
        case .notAuthenticated: return .account(.noAccount)
        case .permissionFailure: return .account(.restricted)
        case .quotaExceeded: return .account(.quotaExceeded)
        case .networkUnavailable, .networkFailure: return .network
        default: return .retry
        }
    }
}
