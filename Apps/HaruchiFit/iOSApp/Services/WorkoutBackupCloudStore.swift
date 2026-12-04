import CloudKit
import CryptoKit
import Foundation

/// Only this iOS service knows how to encode the private backup zone.
struct WorkoutBackupCloudStore {
    enum Failure: Error {
        case unavailable, accountChanged, invalidIdentity, invalidRecord, unexpectedDeletion
    }

    struct Page {
        let changes: [WorkoutBackupChange]
        let token: CKServerChangeToken
        let moreComing: Bool
    }

    private enum Fields {
        static let schemaVersion = "schemaVersion"
        static let linkKey = "linkKey"
        static let payload = "payload"
        static let payloadAsset = "payloadAsset"
        static let deletion = "deletion"
    }

    private static let identityType = "HaruchiBackupIdentityV1"
    private static let workoutType = "HaruchiAppWorkoutV1"
    private var container: CKContainer {
        CKContainer(identifier: "iCloud.com.yj.HaruchiFit")
    }

    private let zone = CKRecordZone.ID(zoneName: "HaruchiAppRecordsV1")
    private var database: CKDatabase {
        container.privateCloudDatabase
    }

    private var identityID: CKRecord.ID {
        CKRecord.ID(recordName: "identity-v1", zoneID: zone)
    }

    func account() async throws -> String {
        guard try await container.accountStatus() == .available else { throw Failure.unavailable }
        return try await container.userRecordID().recordName
    }

    func verifyAccount(_ expected: String) async throws {
        guard try await account() == expected else { throw Failure.accountChanged }
    }

    func identity(for account: String, existingKey: Data?) async throws -> CKRecord {
        try await verifyAccount(account)
        let identity: CKRecord
        do {
            identity = try await database.record(for: identityID)
        } catch let error as CKError where existingKey == nil && [.unknownItem, .zoneNotFound].contains(error.code) {
            try await verifyAccount(account)
            if error.code == .zoneNotFound {
                _ = try await database.save(CKRecordZone(zoneID: zone))
            }
            // Another phone may create this key first. Its server change tag wins.
            let new = CKRecord(recordType: Self.identityType, recordID: identityID)
            new[Fields.schemaVersion] = Int64(1)
            new.encryptedValues[Fields.linkKey] = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
            do {
                let results = try await database.modifyRecords(saving: [new], deleting: [], savePolicy: .ifServerRecordUnchanged)
                identity = try saved(identityID, in: results.saveResults)
            } catch let conflict as CKError where conflict.code == .serverRecordChanged {
                identity = try await database.record(for: identityID)
            }
        }
        try await verifyAccount(account)
        let key = try linkKey(in: identity)
        guard existingKey == nil || existingKey == key else { throw Failure.invalidIdentity }
        return identity
    }

    func linkKey(in identity: CKRecord) throws -> Data {
        guard identity.recordType == Self.identityType,
              (identity[Fields.schemaVersion] as? Int64) == 1,
              let key = identity.encryptedValues[Fields.linkKey] as? Data, key.count == 32
        else { throw Failure.invalidIdentity }
        return key
    }

    func pull(since token: CKServerChangeToken?) async throws -> Page {
        let result = try await database.recordZoneChanges(inZoneWith: zone, since: token,
                                                          desiredKeys: [Fields.schemaVersion, Fields.payload, Fields.payloadAsset, Fields.deletion],
                                                          resultsLimit: 100)
        // This protocol writes tombstones in place. A CloudKit-console deletion is outside the protocol.
        guard result.deletions.isEmpty else { throw Failure.unexpectedDeletion }
        let records = try result.modificationResultsByID.values.map { try $0.get().record }
        let changes = try records.filter { $0.recordID != identityID }.map(decodeRecord)
        return Page(changes: changes, token: result.changeToken, moreComing: result.moreComing)
    }

    func push(_ changes: [WorkoutBackupChange], fencingWith identity: CKRecord) async throws -> (CKRecord, [WorkoutBackupChange]) {
        var tempAssets: [URL] = []
        defer { for url in tempAssets {
            try? FileManager.default.removeItem(at: url)
        } }
        let records = try changes.map { try makeRecord(for: $0, tempAssets: &tempAssets) }

        // Keep the identity change tag in each atomic write, including first-time creates.
        // This rejects writes against a different account's zone even if it already exists.
        identity.encryptedValues[Fields.linkKey] = try linkKey(in: identity)
        let result = try await database.modifyRecords(saving: [identity] + records, deleting: [],
                                                      savePolicy: .ifServerRecordUnchanged, atomically: true)
        // Atomic writes can report one specific failure and batchRequestFailed for the rest.
        let failures = result.saveResults.values.compactMap { result -> (any Error)? in
            if case let .failure(error) = result, (error as? CKError)?.code != .batchRequestFailed { return error }
            return nil
        }
        if let failure = failures.first { throw failure }
        let nextIdentity = try saved(identityID, in: result.saveResults)
        let acknowledged = try changes.map { change in
            let id = CKRecord.ID(recordName: change.name, zoneID: zone)
            let record = try saved(id, in: result.saveResults)
            return WorkoutBackupChange(name: change.name, payload: change.payload, systemFields: archive(record))
        }
        return (nextIdentity, acknowledged)
    }

    func decodeRecord(_ record: CKRecord) throws -> WorkoutBackupChange {
        let name = record.recordID.recordName
        guard record.recordType == Self.workoutType, (record[Fields.schemaVersion] as? Int64) == 1,
              validName(name) else { throw Failure.invalidRecord }
        let payload: WorkoutBackupPayload?
        if let deletion = record.encryptedValues[Fields.deletion] as? Data {
            guard deletion == Data([1]), record.encryptedValues[Fields.payload] == nil,
                  record[Fields.payloadAsset] == nil else { throw Failure.invalidRecord }
            payload = nil
        } else {
            let data: Data
            if let inline = record.encryptedValues[Fields.payload] as? Data {
                guard record[Fields.payloadAsset] == nil else { throw Failure.invalidRecord }
                data = inline
            } else if let url = (record[Fields.payloadAsset] as? CKAsset)?.fileURL {
                data = try Data(contentsOf: url)
            } else {
                throw Failure.invalidRecord
            }
            let workout = try JSONDecoder().decode(WorkoutBackupPayload.self, from: data)
            guard !name.hasPrefix("app-v1-") || workout.workout != nil else { throw Failure.invalidRecord }
            payload = workout
        }
        return WorkoutBackupChange(name: name, payload: payload, systemFields: archive(record))
    }

    func makeRecord(for change: WorkoutBackupChange, tempAssets: inout [URL]) throws -> CKRecord {
        let id = CKRecord.ID(recordName: change.name, zoneID: zone)
        guard validName(change.name) else { throw Failure.invalidRecord }
        let record: CKRecord
        if let fields = change.systemFields {
            let coder = try NSKeyedUnarchiver(forReadingFrom: fields)
            coder.requiresSecureCoding = true
            defer { coder.finishDecoding() }
            guard let restored = CKRecord(coder: coder), restored.recordID == id,
                  restored.recordType == Self.workoutType else { throw Failure.invalidRecord }
            record = restored
        } else {
            record = CKRecord(recordType: Self.workoutType, recordID: id)
        }
        record[Fields.schemaVersion] = Int64(1)
        if let payload = change.payload {
            let data = try JSONEncoder().encode(payload)
            record.encryptedValues[Fields.deletion] = nil
            if data.count <= 48 * 1024 {
                record.encryptedValues[Fields.payload] = data
                record[Fields.payloadAsset] = nil
            } else {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                tempAssets.append(url)
                try data.write(to: url, options: [.atomic, .completeFileProtection])
                record.encryptedValues[Fields.payload] = nil
                record[Fields.payloadAsset] = CKAsset(fileURL: url)
            }
        } else {
            record.encryptedValues[Fields.deletion] = Data([1])
            record.encryptedValues[Fields.payload] = nil
            record[Fields.payloadAsset] = nil
        }
        return record
    }

    private func archive(_ record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        return coder.encodedData
    }

    private func saved(_ id: CKRecord.ID, in results: [CKRecord.ID: Result<CKRecord, any Error>]) throws -> CKRecord {
        guard let result = results[id] else { throw Failure.invalidRecord }
        return try result.get()
    }

    private func validName(_ name: String) -> Bool {
        if name.hasPrefix("hk-v1-") {
            let digest = name.dropFirst("hk-v1-".count)
            return digest.count == 64 && digest.utf8.allSatisfy { (48 ... 57).contains($0) || (97 ... 102).contains($0) }
        }
        return name.hasPrefix("app-v1-") && UUID(uuidString: String(name.dropFirst("app-v1-".count))) != nil
    }
}
