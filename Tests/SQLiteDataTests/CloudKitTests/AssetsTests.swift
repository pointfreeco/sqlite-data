#if canImport(CloudKit)
  import CloudKit
  import ConcurrencyExtras
  import CustomDump
  import InlineSnapshotTesting
  import OrderedCollections
  import SQLiteData
  import SQLiteDataTestSupport
  import SnapshotTestingCustomDump
  import Testing

  extension BaseCloudKitTests {
    @MainActor
    final class AssetsTests: BaseCloudKitTests, @unchecked Sendable {
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func basics() async throws {
        try await userDatabase.userWrite { db in
          try db.seed {
            RemindersList(id: 1, title: "Personal")
            RemindersListAsset(remindersListID: 1, coverImage: Data("image".utf8))
          }
        }

        try await syncEngine.processPendingRecordZoneChanges(scope: .private)

        assertInlineSnapshot(of: container, as: .customDump) {
          """
          MockCloudContainer(
            privateCloudDatabase: MockCloudDatabase(
              databaseScope: .private,
              storage: [
                [0]: CKRecord(
                  recordID: CKRecord.ID(1:remindersListAssets/zone/__defaultOwner__),
                  recordType: "remindersListAssets",
                  parent: CKReference(recordID: CKRecord.ID(1:remindersLists/zone/__defaultOwner__)),
                  share: nil,
                  coverImage_hash: Data(32 bytes),
                  remindersListID: 1,
                  coverImage: CKAsset(
                    fileURL: URL(file:///tmp/6105d6cc76af400325e94d588ce511be5bfdbb73b437dc51eca43917d7a43e3d),
                    dataString: "image"
                  )
                ),
                [1]: CKRecord(
                  recordID: CKRecord.ID(1:remindersLists/zone/__defaultOwner__),
                  recordType: "remindersLists",
                  parent: nil,
                  share: nil,
                  id: 1,
                  title: "Personal"
                )
              ]
            ),
            sharedCloudDatabase: MockCloudDatabase(
              databaseScope: .shared,
              storage: []
            )
          )
          """
        }

        inMemoryDataManager.storage.withValue { storage in
          let url = URL(
            string: "file:///tmp/6105d6cc76af400325e94d588ce511be5bfdbb73b437dc51eca43917d7a43e3d"
          )!
          #expect(storage[url] == Data("image".utf8))
        }

        try await withDependencies {
          $0.currentTime.now += 1
        } operation: {
          try await userDatabase.userWrite { db in
            try RemindersListAsset
              .find(1)
              .update { $0.coverImage = #bind(Data("new-image".utf8)) }
              .execute(db)
          }
        }

        try await syncEngine.processPendingRecordZoneChanges(scope: .private)

        assertInlineSnapshot(of: container, as: .customDump) {
          """
          MockCloudContainer(
            privateCloudDatabase: MockCloudDatabase(
              databaseScope: .private,
              storage: [
                [0]: CKRecord(
                  recordID: CKRecord.ID(1:remindersListAssets/zone/__defaultOwner__),
                  recordType: "remindersListAssets",
                  parent: CKReference(recordID: CKRecord.ID(1:remindersLists/zone/__defaultOwner__)),
                  share: nil,
                  coverImage_hash: Data(32 bytes),
                  remindersListID: 1,
                  coverImage: CKAsset(
                    fileURL: URL(file:///tmp/97e67a5645969953f1a4cfe2ea75649864ff99789189cdd3f6db03e59f8a8ebf),
                    dataString: "new-image"
                  )
                ),
                [1]: CKRecord(
                  recordID: CKRecord.ID(1:remindersLists/zone/__defaultOwner__),
                  recordType: "remindersLists",
                  parent: nil,
                  share: nil,
                  id: 1,
                  title: "Personal"
                )
              ]
            ),
            sharedCloudDatabase: MockCloudDatabase(
              databaseScope: .shared,
              storage: []
            )
          )
          """
        }

        inMemoryDataManager.storage.withValue { storage in
          let url = URL(
            string: "file:///tmp/97e67a5645969953f1a4cfe2ea75649864ff99789189cdd3f6db03e59f8a8ebf"
          )!
          #expect(storage[url] == Data("new-image".utf8))
        }
      }

      // * Receive record with CKAsset from CloudKit
      // => Stored in database as bytes
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func receiveAsset() async throws {
        let remindersListRecord = CKRecord(
          recordType: RemindersList.tableName,
          recordID: RemindersList.recordID(for: 1)
        )
        remindersListRecord.setValue("1", forKey: "id", at: now)
        remindersListRecord.setValue("Personal", forKey: "title", at: now)

        let fileURL = URL(fileURLWithPath: UUID().uuidString)
        try inMemoryDataManager.save(Data("image".utf8), to: fileURL)
        let remindersListAssetRecord = CKRecord(
          recordType: RemindersListAsset.tableName,
          recordID: RemindersListAsset.recordID(for: 1)
        )
        remindersListAssetRecord.setValue("1", forKey: "id", at: now)
        remindersListAssetRecord.setAsset(CKAsset(fileURL: fileURL), forKey: "coverImage", at: now)
        remindersListAssetRecord.setValue("1", forKey: "remindersListID", at: now)
        remindersListAssetRecord.parent = CKRecord.Reference(
          record: remindersListRecord,
          action: .none
        )

        try await syncEngine.modifyRecords(
          scope: .private,
          saving: [remindersListAssetRecord, remindersListRecord]
        )
        .notify()

        try await userDatabase.read { db in
          let remindersListAsset = try #require(
            try RemindersListAsset.find(1).fetchOne(db)
          )
          #expect(remindersListAsset.coverImage == Data("image".utf8))
        }
      }

      // * Receive record with CKAsset from CloudKit when local asset exists
      // => Stored in database as bytes
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func receiveUpdatedAsset() async throws {
        try await userDatabase.userWrite { db in
          try db.seed {
            RemindersList(id: 1, title: "Personal")
            RemindersListAsset(remindersListID: 1, coverImage: Data("image".utf8))
          }
        }
        try await syncEngine.processPendingRecordZoneChanges(scope: .private)

        try await withDependencies {
          $0.currentTime.now += 1
        } operation: {
          let fileURL = URL(fileURLWithPath: UUID().uuidString)
          try inMemoryDataManager.save(Data("new-image".utf8), to: fileURL)
          let remindersListAssetRecord = try syncEngine.private.database.record(
            for: RemindersListAsset.recordID(for: 1)
          )
          remindersListAssetRecord.setAsset(
            CKAsset(fileURL: fileURL),
            forKey: "coverImage",
            at: now
          )
          try await syncEngine.modifyRecords(
            scope: .private,
            saving: [remindersListAssetRecord]
          )
          .notify()
        }

        try await userDatabase.read { db in
          let remindersListAsset = try #require(
            try RemindersListAsset.find(1).fetchOne(db)
          )
          #expect(remindersListAsset.coverImage == Data("new-image".utf8))
        }
      }

      // * Receive record with CKAsset from CloudKit when local asset does not exist
      // * Receive updated asset from CloudKit
      // => Local database has freshest asset
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func receiveAssetThenReceiveUpdate() async throws {
        do {
          let remindersListRecord = CKRecord(
            recordType: RemindersList.tableName,
            recordID: RemindersList.recordID(for: 1)
          )
          remindersListRecord.setValue("1", forKey: "id", at: now)
          remindersListRecord.setValue("Personal", forKey: "title", at: now)

          let fileURL = URL(fileURLWithPath: UUID().uuidString)
          try inMemoryDataManager.save(Data("image".utf8), to: fileURL)
          let remindersListAssetRecord = CKRecord(
            recordType: RemindersListAsset.tableName,
            recordID: RemindersListAsset.recordID(for: 1)
          )
          remindersListAssetRecord.setValue("1", forKey: "id", at: now)
          remindersListAssetRecord.setAsset(
            CKAsset(fileURL: fileURL),
            forKey: "coverImage",
            at: now
          )
          remindersListAssetRecord.setValue("1", forKey: "remindersListID", at: now)
          remindersListAssetRecord.parent = CKRecord.Reference(
            record: remindersListRecord,
            action: .none
          )

          try await syncEngine.modifyRecords(
            scope: .private,
            saving: [remindersListAssetRecord, remindersListRecord]
          )
          .notify()
        }

        try await withDependencies {
          $0.currentTime.now += 1
        } operation: {
          let fileURL = URL(fileURLWithPath: UUID().uuidString)
          try inMemoryDataManager.save(Data("new-image".utf8), to: fileURL)
          let remindersListAssetRecord = try syncEngine.private.database.record(
            for: RemindersListAsset.recordID(for: 1)
          )
          remindersListAssetRecord.setAsset(
            CKAsset(fileURL: fileURL),
            forKey: "coverImage",
            at: now
          )
          try await syncEngine.modifyRecords(
            scope: .private,
            saving: [remindersListAssetRecord]
          )
          .notify()
        }

        try await userDatabase.read { db in
          let remindersListAsset = try #require(
            try RemindersListAsset.find(1).fetchOne(db)
          )
          #expect(remindersListAsset.coverImage == Data("new-image".utf8))
        }
      }

      // * Client receives RemindersListAsset with image data
      // * A moment later client receives the parent RemindersList
      // => Both records (and the image data) should be synchronized
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func assetReceivedBeforeParentRecord() async throws {
        let remindersListRecord = CKRecord(
          recordType: RemindersList.tableName,
          recordID: RemindersList.recordID(for: 1)
        )
        remindersListRecord.setValue("1", forKey: "id", at: now)
        remindersListRecord.setValue("Personal", forKey: "title", at: now)

        let remindersListAssetRecord = CKRecord(
          recordType: RemindersListAsset.tableName,
          recordID: RemindersListAsset.recordID(for: 1)
        )
        remindersListAssetRecord.setValue("1", forKey: "id", at: now)
        remindersListAssetRecord.setBytes(
          Array("image".utf8),
          forKey: "coverImage",
          at: now
        )
        remindersListAssetRecord.setValue(
          "1",
          forKey: "remindersListID",
          at: now
        )
        remindersListAssetRecord.parent = CKRecord.Reference(
          record: remindersListRecord,
          action: .none
        )

        let remindersListModification = try syncEngine.modifyRecords(
          scope: .private,
          saving: [remindersListRecord]
        )
        try await syncEngine.modifyRecords(scope: .private, saving: [remindersListAssetRecord])
          .notify()
        await remindersListModification.notify()

        assertQuery(RemindersList.all, database: userDatabase.database) {
          """
          ┌─────────────────────┐
          │ RemindersList(      │
          │   id: 1,            │
          │   title: "Personal" │
          │ )                   │
          └─────────────────────┘
          """
        }
        assertQuery(RemindersListAsset.all, database: userDatabase.database) {
          """
          ┌─────────────────────────────┐
          │ RemindersListAsset(         │
          │   remindersListID: 1,       │
          │   coverImage: Data(5 bytes) │
          │ )                           │
          └─────────────────────────────┘
          """
        }
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func assetReceivedBeforeParentRecord_RecordNotCached() async throws {
        let remindersListRecord = CKRecord(
          recordType: RemindersList.tableName,
          recordID: RemindersList.recordID(for: 1)
        )
        remindersListRecord.setValue(1, forKey: "id", at: now)
        remindersListRecord.setValue("Personal", forKey: "title", at: now)

        let remindersListAssetRecord = CKRecord(
          recordType: RemindersListAsset.tableName,
          recordID: RemindersListAsset.recordID(for: 1)
        )
        remindersListAssetRecord.setValue(1, forKey: "id", at: now)
        remindersListAssetRecord.setBytes(
          Array("image".utf8),
          forKey: "coverImage",
          at: now
        )
        remindersListAssetRecord.setValue(
          1,
          forKey: "remindersListID",
          at: now
        )
        remindersListAssetRecord.parent = CKRecord.Reference(
          record: remindersListRecord,
          action: .none
        )

        let remindersListModification = try syncEngine.modifyRecords(
          scope: .private,
          saving: [remindersListRecord]
        )
        try await syncEngine.modifyRecords(scope: .private, saving: [remindersListAssetRecord])
          .notify()

        assertQuery(
          UnsyncedRecordID.select { ($0.recordName, $0.record) },
          database: syncEngine.metadatabase
        ) {
          """
          ┌─────────────────────────┬───────────────────────────────────────────────────────────────────────────────────────┐
          │ "1:remindersListAssets" │ CKRecord(                                                                             │
          │                         │   recordID: CKRecord.ID(1:remindersListAssets/zone/__defaultOwner__),                 │
          │                         │   recordType: "remindersListAssets",                                                  │
          │                         │   parent: CKReference(recordID: CKRecord.ID(1:remindersLists/zone/__defaultOwner__)), │
          │                         │   share: nil,                                                                         │
          │                         │   coverImage_hash: Data(32 bytes),                                                    │
          │                         │   id: 1,                                                                              │
          │                         │   remindersListID: 1,                                                                 │
          │                         │   coverImage: CKAsset(                                                                │
          │                         │     fileURL: URL(file:///tmp/00000000-0000-0000-0000-000000000000),                   │
          │                         │     dataString: "image"                                                               │
          │                         │   )                                                                                   │
          │                         │ )                                                                                     │
          └─────────────────────────┴───────────────────────────────────────────────────────────────────────────────────────┘
          """
        }

        await expectDifference(syncEngine.private.database.state.fetchedRecordIDs) {
          await remindersListModification.notify()
        } changes: {
          $0.append(
            RemindersList.recordID(for: 1)
          )
        }
        assertQuery(RemindersListAsset.all, database: userDatabase.database) {
          """
          ┌─────────────────────────────┐
          │ RemindersListAsset(         │
          │   remindersListID: 1,       │
          │   coverImage: Data(5 bytes) │
          │ )                           │
          └─────────────────────────────┘
          """
        }
        assertQuery(UnsyncedRecordID.all, database: syncEngine.metadatabase) {
          """
          (No results)
          """
        }
      }
      
      // * Delete asset row, then insert a new asset row with the same primary key before sending
      // => New asset is saved to CloudKit
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/418"))
      func deleteThenReinsertAsset() async throws {
        try await seedRemindersListWithAsset()

        try await userDatabase.userWrite { db in
          try RemindersListAsset.find(1).delete().execute(db)
        }
        try await userDatabase.userWrite { db in
          try RemindersListAsset.insert {
            RemindersListAsset(remindersListID: 1, coverImage: Data("new-image".utf8))
          }
          .execute(db)
        }
        try await syncEngine.processPendingRecordZoneChanges(scope: .private)

        #expect(try cloudKitCoverImage(remindersListID: 1) == Data("new-image".utf8))
      }

      // * Delete and reinsert asset row in a single transaction before sending
      // => New asset is saved to CloudKit
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/418"))
      func deleteThenReinsertAsset_SameTransaction() async throws {
        try await seedRemindersListWithAsset()

        try await userDatabase.userWrite { db in
          try RemindersListAsset.find(1).delete().execute(db)
          try RemindersListAsset.insert {
            RemindersListAsset(remindersListID: 1, coverImage: Data("new-image".utf8))
          }
          .execute(db)
        }
        try await syncEngine.processPendingRecordZoneChanges(scope: .private)

        #expect(try cloudKitCoverImage(remindersListID: 1) == Data("new-image".utf8))
      }

      // * Delete reminders list (cascading to its asset), then reinsert both before sending
      // => List and new asset are saved to CloudKit
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/418"))
      func deleteThenReinsertParentAndAsset() async throws {
        try await seedRemindersListWithAsset()

        try await userDatabase.userWrite { db in
          try RemindersList.find(1).delete().execute(db)
        }
        try await userDatabase.userWrite { db in
          try db.seed {
            RemindersList(id: 1, title: "Personal")
            RemindersListAsset(remindersListID: 1, coverImage: Data("new-image".utf8))
          }
        }
        try await syncEngine.processPendingRecordZoneChanges(scope: .private)

        #expect(
          try container.privateCloudDatabase.record(for: RemindersList.recordID(for: 1))
            .encryptedValues["title"] as? String == "Personal"
        )
        #expect(try cloudKitCoverImage(remindersListID: 1) == Data("new-image".utf8))
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/584"))
      func conflictRetryWhoseServerAssetFileIsMissing_NotNullBlob() async throws {
        try await seedRemindersListWithAsset()

        // Another device saves a newer asset.
        let fileURL = URL(fileURLWithPath: UUID().uuidString)
        try inMemoryDataManager.save(Data("other-device-image".utf8), to: fileURL)
        let record = try syncEngine.private.database.record(
          for: RemindersListAsset.recordID(for: 1)
        )
        record.setAsset(CKAsset(fileURL: fileURL), forKey: "coverImage", at: 60)
        let modificationCallback = try syncEngine.modifyRecords(scope: .private, saving: [record])

        // This device has an older, unsent edit.
        try await withDependencies { $0.currentTime.now += 30 } operation: {
          try await userDatabase.userWrite { db in
            try RemindersListAsset.find(1)
              .update { $0.coverImage = #bind(Data("local-edit".utf8)) }
              .execute(db)
          }
        }
        // The newer asset's file isn't loadable on this device (as on CKError.serverRecord).
        inMemoryDataManager.storage.withValue { $0[fileURL] = nil }

        try await syncEngine.processPendingRecordZoneChanges(scope: .private)
        try await syncEngine.processPendingRecordZoneChanges(scope: .private)
        await modificationCallback.notify()

        let local = try await userDatabase.read { db in
          try RemindersListAsset.find(1).fetchOne(db)
        }
        #expect(local?.coverImage == Data("other-device-image".utf8))
        #expect(try cloudKitCoverImage(remindersListID: 1) == Data("other-device-image".utf8))
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/584"))
      func fetchWhoseServerAssetFileIsMissing_NotNullBlob() async throws {
        try await seedRemindersListWithAsset()

        let fileURL = URL(fileURLWithPath: UUID().uuidString)
        try inMemoryDataManager.save(Data("other-device-image".utf8), to: fileURL)
        let record = try syncEngine.private.database.record(
          for: RemindersListAsset.recordID(for: 1)
        )
        record.setAsset(CKAsset(fileURL: fileURL), forKey: "coverImage", at: 60)
        _ = try syncEngine.modifyRecords(scope: .private, saving: [record])

        inMemoryDataManager.storage.withValue { $0[fileURL] = nil }
        await syncEngine.handleFetchedRecordZoneChanges(
          modifications: [record],
          syncEngine: syncEngine.private
        )

        let local = try await userDatabase.read { db in
          try RemindersListAsset.find(1).fetchOne(db)
        }
        #expect(local?.coverImage == Data("other-device-image".utf8))
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/584"))
      func conflictRetryWhoseServerAssetFileIsMissing_NullableBlob_OtherColumnConflict()
        async throws
      {
        let (customDB, customContainer, customSyncEngine) = try await makeCustomAssetSyncEngine(
          schema: """
            CREATE TABLE "nullableAssetItems" (
              "id" INT PRIMARY KEY NOT NULL,
              "title" TEXT NOT NULL DEFAULT '',
              "coverImage" BLOB
            ) STRICT
            """,
          tables: NullableAssetItem.self
        )

        try await customDB.userWrite { db in
          try NullableAssetItem.insert {
            NullableAssetItem(id: 1, title: "v1", coverImage: Data("image".utf8))
          }
          .execute(db)
        }
        try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)

        // Another device updates only `title` (leaving `coverImage` untouched).
        let serverRecord = try customContainer.privateCloudDatabase.record(
          for: NullableAssetItem.recordID(for: 1)
        )
        serverRecord.setValue("server-v2", forKey: "title", at: 60)
        let modificationCallback = try customSyncEngine.modifyRecords(
          scope: .private,
          saving: [serverRecord]
        )

        // This device updates `title` locally (leaving `coverImage` untouched).
        try await withDependencies { $0.currentTime.now += 30 } operation: {
          try await customDB.userWrite { db in
            try NullableAssetItem.find(1)
              .update { $0.title = "local-v2" }
              .execute(db)
          }
        }

        // Evict the server record's asset file to simulate CKError.serverRecord having no file on disk.
        if let assetURL = (serverRecord["coverImage"] as? CKAsset)?.fileURL {
          inMemoryDataManager.storage.withValue { $0[assetURL] = nil }
        }

        try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)
        try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)
        await modificationCallback.notify()

        let local = try await customDB.read { db in
          try NullableAssetItem.find(1).fetchOne(db)
        }
        #expect(local?.title == "server-v2")
        #expect(local?.coverImage == Data("image".utf8))

        let finalServerRecord = try customContainer.privateCloudDatabase.record(
          for: NullableAssetItem.recordID(for: 1)
        )
        let serverBytes = (finalServerRecord["coverImage"] as? CKAsset)?.fileURL
          .flatMap { url in inMemoryDataManager.storage.withValue { $0[url] } }
        #expect(serverBytes == Data("image".utf8))
        #expect(customSyncEngine.private.state.pendingRecordZoneChanges.isEmpty)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/584"))
      func conflictRetryWhoseServerAssetFileIsMissing_NullableBlob_NewerServerAsset() async throws {
        let (customDB, customContainer, customSyncEngine) = try await makeCustomAssetSyncEngine(
          schema: """
            CREATE TABLE "nullableAssetItems" (
              "id" INT PRIMARY KEY NOT NULL,
              "title" TEXT NOT NULL DEFAULT '',
              "coverImage" BLOB
            ) STRICT
            """,
          tables: NullableAssetItem.self
        )

        try await customDB.userWrite { db in
          try NullableAssetItem.insert {
            NullableAssetItem(id: 1, title: "v1", coverImage: Data("image".utf8))
          }
          .execute(db)
        }
        try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)

        // Another device saves a newer asset.
        let fileURL = URL(fileURLWithPath: UUID().uuidString)
        try inMemoryDataManager.save(Data("other-device-image".utf8), to: fileURL)
        let serverRecord = try customContainer.privateCloudDatabase.record(
          for: NullableAssetItem.recordID(for: 1)
        )
        serverRecord.setAsset(CKAsset(fileURL: fileURL), forKey: "coverImage", at: 60)
        let modificationCallback = try customSyncEngine.modifyRecords(
          scope: .private,
          saving: [serverRecord]
        )

        // This device has an older, unsent edit.
        try await withDependencies { $0.currentTime.now += 30 } operation: {
          try await customDB.userWrite { db in
            try NullableAssetItem.find(1)
              .update { $0.coverImage = #bind(Data("local-edit".utf8)) }
              .execute(db)
          }
        }
        inMemoryDataManager.storage.withValue { $0[fileURL] = nil }

        try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)
        try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)
        await modificationCallback.notify()

        let local = try await customDB.read { db in
          try NullableAssetItem.find(1).fetchOne(db)
        }
        #expect(local?.coverImage == Data("other-device-image".utf8))

        let finalServerRecord = try customContainer.privateCloudDatabase.record(
          for: NullableAssetItem.recordID(for: 1)
        )
        let serverBytes = (finalServerRecord["coverImage"] as? CKAsset)?.fileURL
          .flatMap { url in inMemoryDataManager.storage.withValue { $0[url] } }
        #expect(serverBytes == Data("other-device-image".utf8))
        #expect(customSyncEngine.private.state.pendingRecordZoneChanges.isEmpty)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/584"))
      func conflictRetryWhoseServerAssetFileIsMissing_DefaultEmptyBlob() async throws {
        let (customDB, customContainer, customSyncEngine) = try await makeCustomAssetSyncEngine(
          schema: """
            CREATE TABLE "defaultEmptyAssetItems" (
              "id" INT PRIMARY KEY NOT NULL,
              "coverImage" BLOB NOT NULL ON CONFLICT REPLACE DEFAULT (x'')
            ) STRICT
            """,
          tables: DefaultEmptyAssetItem.self
        )

        try await customDB.userWrite { db in
          try DefaultEmptyAssetItem.insert {
            DefaultEmptyAssetItem(id: 1, coverImage: Data("image".utf8))
          }
          .execute(db)
        }
        try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)

        // Another device saves a newer asset.
        let fileURL = URL(fileURLWithPath: UUID().uuidString)
        try inMemoryDataManager.save(Data("other-device-image".utf8), to: fileURL)
        let serverRecord = try customContainer.privateCloudDatabase.record(
          for: DefaultEmptyAssetItem.recordID(for: 1)
        )
        serverRecord.setAsset(CKAsset(fileURL: fileURL), forKey: "coverImage", at: 60)
        let modificationCallback = try customSyncEngine.modifyRecords(
          scope: .private,
          saving: [serverRecord]
        )

        // This device has an older, unsent edit.
        try await withDependencies { $0.currentTime.now += 30 } operation: {
          try await customDB.userWrite { db in
            try DefaultEmptyAssetItem.find(1)
              .update { $0.coverImage = #bind(Data("local-edit".utf8)) }
              .execute(db)
          }
        }
        inMemoryDataManager.storage.withValue { $0[fileURL] = nil }

        try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)
        try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)
        await modificationCallback.notify()

        let local = try await customDB.read { db in
          try DefaultEmptyAssetItem.find(1).fetchOne(db)
        }
        #expect(local?.coverImage == Data("other-device-image".utf8))

        let finalServerRecord = try customContainer.privateCloudDatabase.record(
          for: DefaultEmptyAssetItem.recordID(for: 1)
        )
        let serverBytes = (finalServerRecord["coverImage"] as? CKAsset)?.fileURL
          .flatMap { url in inMemoryDataManager.storage.withValue { $0[url] } }
        #expect(serverBytes == Data("other-device-image".utf8))
        #expect(customSyncEngine.private.state.pendingRecordZoneChanges.isEmpty)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/584"))
      func fetchWhoseServerAssetFileIsMissing_NullableAndDefaultEmptyBlob() async throws {
        // Nullable BLOB plain fetch path
        do {
          let (customDB, customContainer, customSyncEngine) = try await makeCustomAssetSyncEngine(
            schema: """
              CREATE TABLE "nullableAssetItems" (
                "id" INT PRIMARY KEY NOT NULL,
                "title" TEXT NOT NULL DEFAULT '',
                "coverImage" BLOB
              ) STRICT
              """,
            tables: NullableAssetItem.self
          )
          try await customDB.userWrite { db in
            try NullableAssetItem.insert {
              NullableAssetItem(id: 1, title: "v1", coverImage: Data("image".utf8))
            }
            .execute(db)
          }
          try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)

          let fileURL = URL(fileURLWithPath: UUID().uuidString)
          try inMemoryDataManager.save(Data("other-device-image".utf8), to: fileURL)
          let serverRecord = try customContainer.privateCloudDatabase.record(
            for: NullableAssetItem.recordID(for: 1)
          )
          serverRecord.setAsset(CKAsset(fileURL: fileURL), forKey: "coverImage", at: 60)
          _ = try customSyncEngine.modifyRecords(
            scope: .private,
            saving: [serverRecord]
          )

          inMemoryDataManager.storage.withValue { $0[fileURL] = nil }
          await customSyncEngine.handleFetchedRecordZoneChanges(
            modifications: [serverRecord],
            syncEngine: customSyncEngine.private
          )

          let local = try await customDB.read { db in
            try NullableAssetItem.find(1).fetchOne(db)
          }
          #expect(local?.coverImage == Data("other-device-image".utf8))
        }

        // BLOB NOT NULL ON CONFLICT REPLACE DEFAULT (x'') plain fetch path
        do {
          let (customDB, customContainer, customSyncEngine) = try await makeCustomAssetSyncEngine(
            schema: """
              CREATE TABLE "defaultEmptyAssetItems" (
                "id" INT PRIMARY KEY NOT NULL,
                "coverImage" BLOB NOT NULL ON CONFLICT REPLACE DEFAULT (x'')
              ) STRICT
              """,
            tables: DefaultEmptyAssetItem.self
          )
          try await customDB.userWrite { db in
            try DefaultEmptyAssetItem.insert {
              DefaultEmptyAssetItem(id: 1, coverImage: Data("image".utf8))
            }
            .execute(db)
          }
          try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)

          let fileURL = URL(fileURLWithPath: UUID().uuidString)
          try inMemoryDataManager.save(Data("other-device-image".utf8), to: fileURL)
          let serverRecord = try customContainer.privateCloudDatabase.record(
            for: DefaultEmptyAssetItem.recordID(for: 1)
          )
          serverRecord.setAsset(CKAsset(fileURL: fileURL), forKey: "coverImage", at: 60)
          _ = try customSyncEngine.modifyRecords(
            scope: .private,
            saving: [serverRecord]
          )

          inMemoryDataManager.storage.withValue { $0[fileURL] = nil }
          await customSyncEngine.handleFetchedRecordZoneChanges(
            modifications: [serverRecord],
            syncEngine: customSyncEngine.private
          )

          let local = try await customDB.read { db in
            try DefaultEmptyAssetItem.find(1).fetchOne(db)
          }
          #expect(local?.coverImage == Data("other-device-image".utf8))
        }
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/584"))
      func explicitAssetDeletionClearsNullableBlob() async throws {
        let (customDB, customContainer, customSyncEngine) = try await makeCustomAssetSyncEngine(
          schema: """
            CREATE TABLE "nullableAssetItems" (
              "id" INT PRIMARY KEY NOT NULL,
              "title" TEXT NOT NULL DEFAULT '',
              "coverImage" BLOB
            ) STRICT
            """,
          tables: NullableAssetItem.self
        )

        try await customDB.userWrite { db in
          try NullableAssetItem.insert {
            NullableAssetItem(id: 1, title: "v1", coverImage: Data("image".utf8))
          }
          .execute(db)
        }
        try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)

        // Another device explicitly clears the nullable BLOB (`serverRecord["coverImage"] = nil`).
        let serverRecord = try customContainer.privateCloudDatabase.record(
          for: NullableAssetItem.recordID(for: 1)
        )
        serverRecord.removeValue(forKey: "coverImage", at: 60)
        let modificationCallback = try customSyncEngine.modifyRecords(
          scope: .private,
          saving: [serverRecord]
        )

        // Also test on the conflict path: this device updates `title` locally.
        try await withDependencies { $0.currentTime.now += 30 } operation: {
          try await customDB.userWrite { db in
            try NullableAssetItem.find(1)
              .update { $0.title = "local-v2" }
              .execute(db)
          }
        }

        try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)
        try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)
        await modificationCallback.notify()

        let local = try await customDB.read { db in
          try NullableAssetItem.find(1).fetchOne(db)
        }
        #expect(local?.title == "local-v2")
        #expect(local?.coverImage == nil)

        let finalServerRecord = try customContainer.privateCloudDatabase.record(
          for: NullableAssetItem.recordID(for: 1)
        )
        #expect(finalServerRecord["coverImage"] == nil)
        #expect(customSyncEngine.private.state.pendingRecordZoneChanges.isEmpty)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      private func makeCustomAssetSyncEngine<T: PrimaryKeyedTable & _SendableMetatype>(
        schema: String,
        tables: T.Type
      ) async throws -> (UserDatabase, MockCloudContainer, SyncEngine)
      where
        T.PrimaryKey.QueryOutput: IdentifierStringConvertible,
        T.TableColumns.PrimaryColumn: WritableTableColumnExpression
      {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).sqlite")
        let database = try DatabasePool(path: url.path())
        try await database.write { db in
          try db.execute(sql: schema)
        }
        let userDB = UserDatabase(database: database)
        let privateDatabase = MockCloudDatabase(databaseScope: .private)
        let sharedDatabase = MockCloudDatabase(databaseScope: .shared)
        let mockContainer = MockCloudContainer(
          containerIdentifier: "iCloud.co.pointfree.Testing.\(UUID())",
          privateCloudDatabase: privateDatabase,
          sharedCloudDatabase: sharedDatabase
        )
        privateDatabase.set(container: mockContainer)
        sharedDatabase.set(container: mockContainer)
        let engine = try await SyncEngine(
          container: mockContainer,
          userDatabase: userDB,
          tables: tables
        )
        let userRecordID = CKRecord.ID(recordName: "currentUser")
        await engine.handleEvent(
          .accountChange(changeType: .signIn(currentUser: userRecordID)),
          syncEngine: engine.private
        )
        await engine.handleEvent(
          .accountChange(changeType: .signIn(currentUser: userRecordID)),
          syncEngine: engine.shared
        )
        try await engine.processPendingDatabaseChanges(scope: .private)
        return (userDB, mockContainer, engine)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      private func seedRemindersListWithAsset() async throws {
        try await userDatabase.userWrite { db in
          try db.seed {
            RemindersList(id: 1, title: "Personal")
            RemindersListAsset(remindersListID: 1, coverImage: Data("image".utf8))
          }
        }
        try await syncEngine.processPendingRecordZoneChanges(scope: .private)
        #expect(try cloudKitCoverImage(remindersListID: 1) == Data("image".utf8))
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/584"))
      func unrecoverableMissingAssetDoesNotWipeLocalBlob() async throws {
        let (customDB, customContainer, customSyncEngine) = try await makeCustomAssetSyncEngine(
          schema: """
            CREATE TABLE "nullableAssetItems" (
              "id" INT PRIMARY KEY NOT NULL,
              "title" TEXT NOT NULL DEFAULT '',
              "coverImage" BLOB
            ) STRICT
            """,
          tables: NullableAssetItem.self
        )

        try await customDB.userWrite { db in
          try NullableAssetItem.insert {
            NullableAssetItem(id: 1, title: "v1", coverImage: Data("image".utf8))
          }
          .execute(db)
        }
        try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)

        // Simulate a fetched record whose CKAsset file is missing AND the server has no stored
        // asset bytes (e.g., offline / asset unavailable when re-fetching).
        let missingURL = URL(fileURLWithPath: UUID().uuidString)
        try inMemoryDataManager.save(Data("other-device-image".utf8), to: missingURL)
        let incomingRecord = try customContainer.privateCloudDatabase.record(
          for: NullableAssetItem.recordID(for: 1)
        )
        incomingRecord.setAsset(CKAsset(fileURL: missingURL), forKey: "coverImage", at: 60)
        inMemoryDataManager.storage.withValue { $0[missingURL] = nil }
        // Make the account temporarily unavailable so the re-fetch fails.
        customContainer._accountStatus.withValue { $0 = .temporarilyUnavailable }

        await withKnownIssue {
          await customSyncEngine.handleFetchedRecordZoneChanges(
            modifications: [incomingRecord],
            syncEngine: customSyncEngine.private
          )
        }

        let local = try await customDB.read { db in
          try NullableAssetItem.find(1).fetchOne(db)
        }
        #expect(local?.coverImage == Data("image".utf8))
        let unsyncedCount = try await customSyncEngine.metadatabase.read { db in
          try UnsyncedRecordID.fetchCount(db)
        }
        #expect(unsyncedCount == 1)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/584"))
      func unrecoverableMissingAssetOnLocallyModifiedNotNullBlobDoesNotFail() async throws {
        let (customDB, customContainer, customSyncEngine) = try await makeCustomAssetSyncEngine(
          schema: """
            CREATE TABLE "notNullAssetItems" (
              "id" INT PRIMARY KEY NOT NULL,
              "title" TEXT NOT NULL DEFAULT '',
              "coverImage" BLOB NOT NULL
            ) STRICT
            """,
          tables: NotNullAssetItem.self
        )

        try await customDB.userWrite { db in
          try NotNullAssetItem.insert {
            NotNullAssetItem(id: 1, title: "v1", coverImage: Data("image".utf8))
          }
          .execute(db)
        }
        try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)

        // Another device updates `title` (leaving `coverImage` untouched).
        let serverRecord = try customContainer.privateCloudDatabase.record(
          for: NotNullAssetItem.recordID(for: 1)
        )
        serverRecord.setValue("server-v2", forKey: "title", at: 60)
        _ = try customSyncEngine.modifyRecords(scope: .private, saving: [serverRecord])

        // This device modifies `coverImage` locally so `serverRecord.update` removes `coverImage`
        // from the `ON CONFLICT DO UPDATE` column list.
        try await withDependencies { $0.currentTime.now += 30 } operation: {
          try await customDB.userWrite { db in
            try NotNullAssetItem.find(1)
              .update { $0.coverImage = #bind(Data("local-edit".utf8)) }
              .execute(db)
          }
        }

        // Evict the incoming record's asset file and make the account temporarily unavailable so
        // the refetch fails.
        if let assetURL = (serverRecord["coverImage"] as? CKAsset)?.fileURL {
          inMemoryDataManager.storage.withValue { $0[assetURL] = nil }
        }
        customContainer._accountStatus.withValue { $0 = .temporarilyUnavailable }

        await withKnownIssue {
          await customSyncEngine.handleFetchedRecordZoneChanges(
            modifications: [serverRecord],
            syncEngine: customSyncEngine.private
          )
        } matching: { issue in
          issue.description.contains("CKErrorDomain")
        }

        let unsyncedCountBeforeRecovery = try await customSyncEngine.metadatabase.read { db in
          try UnsyncedRecordID.fetchCount(db)
        }
        #expect(unsyncedCountBeforeRecovery == 1)

        // Once CloudKit is reachable again, the deferred record refetches and applies `title`
        // while preserving the locally modified `coverImage`.
        customContainer._accountStatus.withValue { $0 = .available }
        await customSyncEngine.handleFetchedRecordZoneChanges(
          modifications: [],
          syncEngine: customSyncEngine.private
        )

        let local = try await customDB.read { db in
          try NotNullAssetItem.find(1).fetchOne(db)
        }
        #expect(local?.title == "server-v2")
        #expect(local?.coverImage == Data("local-edit".utf8))
        let unsyncedCountAfterRecovery = try await customSyncEngine.metadatabase.read { db in
          try UnsyncedRecordID.fetchCount(db)
        }
        #expect(unsyncedCountAfterRecovery == 0)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/584"))
      func unrecoverableMissingOneOfTwoBlobsRecoversCleanly() async throws {
        let (customDB, customContainer, customSyncEngine) = try await makeCustomAssetSyncEngine(
          schema: """
            CREATE TABLE "twoBlobAssetItems" (
              "id" INT PRIMARY KEY NOT NULL,
              "coverImage" BLOB NOT NULL,
              "thumbnail" BLOB
            ) STRICT
            """,
          tables: TwoBlobAssetItem.self
        )

        try await customDB.userWrite { db in
          try TwoBlobAssetItem.insert {
            TwoBlobAssetItem(
              id: 1,
              coverImage: Data("cover-v1".utf8),
              thumbnail: Data("thumb-v1".utf8)
            )
          }
          .execute(db)
        }
        try await customSyncEngine.processPendingRecordZoneChanges(scope: .private)

        // Another device updates `thumbnail` while `coverImage` is unchanged.
        let thumbURL = URL(fileURLWithPath: UUID().uuidString)
        try inMemoryDataManager.save(Data("thumb-server".utf8), to: thumbURL)
        let serverRecord = try customContainer.privateCloudDatabase.record(
          for: TwoBlobAssetItem.recordID(for: 1)
        )
        serverRecord.setAsset(CKAsset(fileURL: thumbURL), forKey: "thumbnail", at: 60)
        _ = try customSyncEngine.modifyRecords(scope: .private, saving: [serverRecord])

        // This device edits `coverImage` locally.
        try await withDependencies { $0.currentTime.now += 30 } operation: {
          try await customDB.userWrite { db in
            try TwoBlobAssetItem.find(1)
              .update { $0.coverImage = #bind(Data("cover-local".utf8)) }
              .execute(db)
          }
        }

        // Evict only `coverImage`'s file on the incoming record while `thumbnail` stays readable.
        if let coverURL = (serverRecord["coverImage"] as? CKAsset)?.fileURL {
          inMemoryDataManager.storage.withValue { $0[coverURL] = nil }
        }
        customContainer._accountStatus.withValue { $0 = .temporarilyUnavailable }

        await withKnownIssue {
          await customSyncEngine.handleFetchedRecordZoneChanges(
            modifications: [serverRecord],
            syncEngine: customSyncEngine.private
          )
        } matching: { issue in
          issue.description.contains("CKErrorDomain")
        }

        let unsyncedCountBeforeRecovery = try await customSyncEngine.metadatabase.read { db in
          try UnsyncedRecordID.fetchCount(db)
        }
        #expect(unsyncedCountBeforeRecovery == 1)

        customContainer._accountStatus.withValue { $0 = .available }
        await customSyncEngine.handleFetchedRecordZoneChanges(
          modifications: [],
          syncEngine: customSyncEngine.private
        )

        let local = try await customDB.read { db in
          try TwoBlobAssetItem.find(1).fetchOne(db)
        }
        #expect(local?.coverImage == Data("cover-local".utf8))
        #expect(local?.thumbnail == Data("thumb-server".utf8))
        let unsyncedCountAfterRecovery = try await customSyncEngine.metadatabase.read { db in
          try UnsyncedRecordID.fetchCount(db)
        }
        #expect(unsyncedCountAfterRecovery == 0)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/584"))
      func receiveAssetReadsAssetOnceWithoutHashing() async throws {
        let countingDataManager = CountingDataManager(base: inMemoryDataManager)
        try await withDependencies {
          $0.dataManager = countingDataManager
        } operation: {
          let (customDB, _, customSyncEngine) = try await makeCustomAssetSyncEngine(
            schema: """
              CREATE TABLE "notNullAssetItems" (
                "id" INT PRIMARY KEY NOT NULL,
                "title" TEXT NOT NULL DEFAULT '',
                "coverImage" BLOB NOT NULL
              ) STRICT
              """,
            tables: NotNullAssetItem.self
          )

          let fileURL = URL(fileURLWithPath: UUID().uuidString)
          try countingDataManager.save(Data("image".utf8), to: fileURL)
          let record = CKRecord(
            recordType: NotNullAssetItem.tableName,
            recordID: NotNullAssetItem.recordID(for: 1)
          )
          record.setValue(1, forKey: "id", at: now)
          record.setValue("Personal", forKey: "title", at: now)
          record.setAsset(CKAsset(fileURL: fileURL), forKey: "coverImage", at: now)

          countingDataManager.resetCounts()
          await customSyncEngine.handleFetchedRecordZoneChanges(
            modifications: [record],
            syncEngine: customSyncEngine.private
          )

          let local = try await customDB.read { db in
            try NotNullAssetItem.find(1).fetchOne(db)
          }
          #expect(local?.coverImage == Data("image".utf8))
          #expect(countingDataManager.sha256Count.value == 0)
          #expect(countingDataManager.loadCount.value == 1)
        }
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      private func cloudKitCoverImage(remindersListID: Int) throws -> Data? {
        let record = try container.privateCloudDatabase.record(
          for: RemindersListAsset.recordID(for: remindersListID)
        )
        guard let asset = record["coverImage"] as? CKAsset, let fileURL = asset.fileURL
        else { return nil }
        return inMemoryDataManager.storage.withValue { $0[fileURL] }
      }
    }
  }

  @Table
  private struct NullableAssetItem: Equatable, Identifiable {
    let id: Int
    var title = ""
    var coverImage: Data?
  }

  @Table
  private struct DefaultEmptyAssetItem: Equatable, Identifiable {
    let id: Int
    var coverImage: Data
  }

  @Table
  private struct NotNullAssetItem: Equatable, Identifiable {
    let id: Int
    var title = ""
    var coverImage: Data
  }

  @Table
  private struct TwoBlobAssetItem: Equatable, Identifiable {
    let id: Int
    var coverImage: Data
    var thumbnail: Data?
  }

  @available(iOS 16, macOS 13, tvOS 16, watchOS 9, *)
  private struct CountingDataManager: DataManager {
    let base: InMemoryDataManager
    let loadCount = LockIsolated(0)
    let sha256Count = LockIsolated(0)

    func load(_ url: URL) throws -> Data {
      loadCount.withValue { $0 += 1 }
      return try base.load(url)
    }

    func save(_ data: Data, to url: URL) throws {
      try base.save(data, to: url)
    }

    func sha256(of fileURL: URL) -> Data? {
      sha256Count.withValue { $0 += 1 }
      return base.sha256(of: fileURL)
    }

    var temporaryDirectory: URL {
      base.temporaryDirectory
    }

    func resetCounts() {
      loadCount.setValue(0)
      sha256Count.setValue(0)
    }
  }
#endif
