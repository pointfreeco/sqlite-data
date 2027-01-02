#if canImport(CloudKit)
  public import CloudKit

  @available(macOS 12, iOS 15, tvOS 15, watchOS 8, *)
  package enum ServerChangeToken: Hashable, Sendable {
    case cloudKit(CKServerChangeToken)
    case mock(Int)

    var rawValue: CKServerChangeToken? {
      switch self {
      case .cloudKit(let token): token
      case .mock: nil
      }
    }
  }

  @available(macOS 12, iOS 15, tvOS 15, watchOS 8, *)
  package struct RecordZoneChanges: Sendable {
    package var modificationResultsByID: [CKRecord.ID: Result<CKRecord, any Error>]
    package var deletions: [(recordID: CKRecord.ID, recordType: CKRecord.RecordType)]
    package var changeToken: ServerChangeToken
    package var moreComing: Bool

    package init(
      modificationResultsByID: [CKRecord.ID: Result<CKRecord, any Error>],
      deletions: [(recordID: CKRecord.ID, recordType: CKRecord.RecordType)],
      changeToken: ServerChangeToken,
      moreComing: Bool
    ) {
      self.modificationResultsByID = modificationResultsByID
      self.deletions = deletions
      self.changeToken = changeToken
      self.moreComing = moreComing
    }
  }

  package protocol CloudDatabase: AnyObject, Hashable, Sendable {
    var databaseScope: CKDatabase.Scope { get }

    func record(for recordID: CKRecord.ID) async throws -> CKRecord

    @available(macOS 12, iOS 15, tvOS 15, watchOS 8, *)
    func records(
      for ids: [CKRecord.ID],
      desiredKeys: [CKRecord.FieldKey]?
    ) async throws -> [CKRecord.ID: Result<CKRecord, any Error>]

    @available(macOS 12, iOS 15, tvOS 15, watchOS 8, *)
    func recordZoneChanges(
      inZoneWith zoneID: CKRecordZone.ID,
      since changeToken: ServerChangeToken?,
      desiredKeys: [CKRecord.FieldKey]?,
      resultsLimit: Int?
    ) async throws -> RecordZoneChanges

    @available(macOS 12, iOS 15, tvOS 15, watchOS 8, *)
    func modifyRecords(
      saving recordsToSave: [CKRecord],
      deleting recordIDsToDelete: [CKRecord.ID],
      savePolicy: CKModifyRecordsOperation.RecordSavePolicy,
      atomically: Bool
    ) async throws -> (
      saveResults: [CKRecord.ID: Result<CKRecord, any Error>],
      deleteResults: [CKRecord.ID: Result<Void, any Error>]
    )

    @available(macOS 12, iOS 15, tvOS 15, watchOS 8, *)
    func modifyRecordZones(
      saving recordZonesToSave: [CKRecordZone],
      deleting recordZoneIDsToDelete: [CKRecordZone.ID]
    ) async throws -> (
      saveResults: [CKRecordZone.ID: Result<CKRecordZone, any Error>],
      deleteResults: [CKRecordZone.ID: Result<Void, any Error>]
    )
  }

  extension CloudDatabase {
    @available(macOS 12, iOS 15, tvOS 15, watchOS 8, *)
    package func recordZoneChanges(
      inZoneWith zoneID: CKRecordZone.ID,
      since changeToken: ServerChangeToken?
    ) async throws -> RecordZoneChanges {
      try await recordZoneChanges(
        inZoneWith: zoneID,
        since: changeToken,
        desiredKeys: nil,
        resultsLimit: nil
      )
    }

    @available(macOS 12, iOS 15, tvOS 15, watchOS 8, *)
    func modifyRecords(
      saving recordsToSave: [CKRecord],
      deleting recordIDsToDelete: [CKRecord.ID]
    ) async throws -> (
      saveResults: [CKRecord.ID: Result<CKRecord, any Error>],
      deleteResults: [CKRecord.ID: Result<Void, any Error>]
    ) {
      try await modifyRecords(
        saving: recordsToSave,
        deleting: recordIDsToDelete,
        savePolicy: .ifServerRecordUnchanged,
        atomically: true
      )
    }

    @available(macOS 12, iOS 15, tvOS 15, watchOS 8, *)
    package func records(
      for ids: [CKRecord.ID]
    ) async throws -> [CKRecord.ID: Result<CKRecord, any Error>] {
      try await records(for: ids, desiredKeys: nil)
    }

    @available(iOS 16, macOS 13, tvOS 16, watchOS 9, *)
    package func records(
      for ids: [CKRecord.ID],
      batchSize: Int = 150,
      forEachBatch body: ([CKRecord.ID: Result<CKRecord, any Error>]) async throws -> Void
    ) async throws {
      for start in stride(from: 0, to: ids.count, by: batchSize) {
        let batch = Array(ids[start..<min(start + batchSize, ids.count)])
        try await body(withRateLimiting { try await records(for: batch) })
      }
    }
  }

  extension CKDatabase: CloudDatabase {
    @available(macOS 12, iOS 15, tvOS 15, watchOS 8, *)
    package func recordZoneChanges(
      inZoneWith zoneID: CKRecordZone.ID,
      since changeToken: ServerChangeToken?,
      desiredKeys: [CKRecord.FieldKey]?,
      resultsLimit: Int?
    ) async throws -> RecordZoneChanges {
      let changes = try await recordZoneChanges(
        inZoneWith: zoneID,
        since: changeToken?.rawValue,
        desiredKeys: desiredKeys,
        resultsLimit: resultsLimit
      )
      return RecordZoneChanges(
        modificationResultsByID: changes.modificationResultsByID.mapValues { $0.map(\.record) },
        deletions: changes.deletions.map { (recordID: $0.recordID, recordType: $0.recordType) },
        changeToken: .cloudKit(changes.changeToken),
        moreComing: changes.moreComing
      )
    }
  }

  final class AnyCloudDatabase: CloudDatabase {
    let rawValue: any CloudDatabase
    init(_ rawValue: any CloudDatabase) {
      self.rawValue = rawValue
    }

    var databaseScope: CKDatabase.Scope {
      rawValue.databaseScope
    }

    func record(for recordID: CKRecord.ID) async throws -> CKRecord {
      try await rawValue.record(for: recordID)
    }

    @available(macOS 12, iOS 15, tvOS 15, watchOS 8, *)
    func records(
      for ids: [CKRecord.ID],
      desiredKeys: [CKRecord.FieldKey]?
    ) async throws -> [CKRecord.ID: Result<CKRecord, any Error>] {
      try await rawValue.records(for: ids, desiredKeys: desiredKeys)
    }

    @available(macOS 12, iOS 15, tvOS 15, watchOS 8, *)
    func recordZoneChanges(
      inZoneWith zoneID: CKRecordZone.ID,
      since changeToken: ServerChangeToken?,
      desiredKeys: [CKRecord.FieldKey]?,
      resultsLimit: Int?
    ) async throws -> RecordZoneChanges {
      try await rawValue.recordZoneChanges(
        inZoneWith: zoneID,
        since: changeToken,
        desiredKeys: desiredKeys,
        resultsLimit: resultsLimit
      )
    }

    @available(macOS 12, iOS 15, tvOS 15, watchOS 8, *)
    func modifyRecords(
      saving recordsToSave: [CKRecord],
      deleting recordIDsToDelete: [CKRecord.ID],
      savePolicy: CKModifyRecordsOperation.RecordSavePolicy,
      atomically: Bool
    ) async throws -> (
      saveResults: [CKRecord.ID: Result<CKRecord, any Error>],
      deleteResults: [CKRecord.ID: Result<Void, any Error>]
    ) {
      try await rawValue.modifyRecords(
        saving: recordsToSave,
        deleting: recordIDsToDelete,
        savePolicy: savePolicy,
        atomically: atomically
      )
    }

    @available(macOS 12, iOS 15, tvOS 15, watchOS 8, *)
    func modifyRecordZones(
      saving recordZonesToSave: [CKRecordZone],
      deleting recordZoneIDsToDelete: [CKRecordZone.ID]
    ) async throws -> (
      saveResults: [CKRecordZone.ID: Result<CKRecordZone, any Error>],
      deleteResults: [CKRecordZone.ID: Result<Void, any Error>]
    ) {
      try await rawValue.modifyRecordZones(
        saving: recordZonesToSave,
        deleting: recordZoneIDsToDelete
      )
    }

    static func == (lhs: AnyCloudDatabase, rhs: AnyCloudDatabase) -> Bool {
      lhs.rawValue === rhs.rawValue
    }

    func hash(into hasher: inout Hasher) {
      hasher.combine(ObjectIdentifier(rawValue))
    }
  }
#endif
