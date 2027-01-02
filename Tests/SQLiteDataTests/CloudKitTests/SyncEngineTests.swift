#if canImport(CloudKit)
  import CloudKit
  import CustomDump
  import DependenciesTestSupport
  import Foundation
  import InlineSnapshotTesting
  import SQLiteData
  import SnapshotTestingCustomDump
  import Testing

  extension BaseCloudKitTests {
    @MainActor
    final class SyncEngineTests {
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func inMemory() throws {
        #expect(URL(string: "")?.isInMemory == nil)
        #expect(URL(string: ":memory:")?.isInMemory == true)
        #expect(URL(string: ":memory:?cache=shared")?.isInMemory == true)
        #expect(URL(string: "file::memory:")?.isInMemory == true)
        #expect(URL(string: "file:memdb1?mode=memory&cache=shared")?.isInMemory == true)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func inMemoryUserDatabase() async throws {
        let syncEngine = try await SyncEngine(
          container: MockCloudContainer(
            containerIdentifier: "test",
            privateCloudDatabase: MockCloudDatabase(databaseScope: .private),
            sharedCloudDatabase: MockCloudDatabase(databaseScope: .shared)
          ),
          userDatabase: UserDatabase(database: DatabaseQueue()),
          tables: []
        )

        try await syncEngine.userDatabase.read { db in
          try #sql(
            """
            SELECT 1 FROM "sqlitedata_icloud_metadata"
            """
          )
          .execute(db)
        }
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(arguments: [false, true])
      func metadatabaseInheritsSuspensionNotificationConfiguration(
        _ observesSuspensionNotifications: Bool
      ) async throws {
        var configuration = Configuration()
        configuration.observesSuspensionNotifications = observesSuspensionNotifications
        let syncEngine = try await SyncEngine(
          container: MockCloudContainer(
            containerIdentifier: "test",
            privateCloudDatabase: MockCloudDatabase(databaseScope: .private),
            sharedCloudDatabase: MockCloudDatabase(databaseScope: .shared)
          ),
          userDatabase: UserDatabase(
            database: try DatabaseQueue(configuration: configuration)
          ),
          tables: [],
          startImmediately: false
        )

        #expect(
          syncEngine.metadatabase.configuration.observesSuspensionNotifications
            == observesSuspensionNotifications
        )
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.dependency(\.context, .live))
      func inMemoryUserDatabase_LiveContext() async throws {
        let error = await #expect(throws: (any Error).self) {
          try await SyncEngine(
            container: MockCloudContainer(
              containerIdentifier: "test",
              privateCloudDatabase: MockCloudDatabase(databaseScope: .private),
              sharedCloudDatabase: MockCloudDatabase(databaseScope: .shared)
            ),
            userDatabase: UserDatabase(database: DatabaseQueue()),
            tables: []
          )
        }
        assertInlineSnapshot(of: error, as: .customDump) {
          """
          InMemoryDatabase()
          """
        }
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func metadatabaseMismatch() async throws {
        let error = await #expect(throws: SyncEngine.SchemaError.self) {
          var configuration = Configuration()
          configuration.prepareDatabase { db in
            try db.attachMetadatabase(containerIdentifier: "iCloud.co.pointfree")
          }
          let path = "/tmp/\(UUID()).sqlite"
          let database = try DatabasePool(
            path: path,
            configuration: configuration
          )
          _ = try await SyncEngine(
            container: MockCloudContainer(
              containerIdentifier: "iCloud.co.point-free",
              privateCloudDatabase: MockCloudDatabase(databaseScope: .private),
              sharedCloudDatabase: MockCloudDatabase(databaseScope: .shared)
            ),
            userDatabase: UserDatabase(database: database),
            tables: []
          )
        }

        #expect(
          error?.debugDescription == """
            Metadatabase attached in 'prepareDatabase' does not match metadatabase prepared in \
            'SyncEngine.init'. Are different CloudKit container identifiers being provided?
            """
        )
      }

      @Test func isSynchronizingTriggerWarning() {
        withKnownIssue {
          _ = Reminder.createTemporaryTrigger(
            after: .insert { new in
              Values(SyncEngine.isSynchronizing)
            }
          )
        } matching: { issue in
          issue.description.hasSuffix(
            """
            Invoked 'SyncEngine.isSynchronizing' at trigger creation, which is unexpected. Use \
            'SyncEngine.$isSynchronizing' to invoke at trigger execution, instead.
            """
          )
        }
        _ = Reminder.createTemporaryTrigger(
          after: .insert { new in
            Values(SyncEngine.$isSynchronizing)
          }
        )
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      private func makePersistentTestDatabase(
        directory: URL
      ) throws -> DatabasePool {
        let dbURL = directory.appending(path: "app.sqlite")
        let database = try DatabasePool(path: dbURL.path(percentEncoded: false))
        try database.write { db in
          try #sql(
            """
            CREATE TABLE IF NOT EXISTS "remindersLists" (
              "id" INT PRIMARY KEY NOT NULL,
              "title" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT ''
            ) STRICT
            """
          )
          .execute(db)
          try #sql(
            """
            CREATE TABLE IF NOT EXISTS "reminders" (
              "id" INT PRIMARY KEY NOT NULL,
              "dueDate" TEXT,
              "isCompleted" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT 0,
              "priority" INTEGER,
              "title" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
              "remindersListID" INTEGER NOT NULL,
              FOREIGN KEY("remindersListID") REFERENCES "remindersLists"("id")
                ON DELETE CASCADE ON UPDATE CASCADE
            ) STRICT
            """
          )
          .execute(db)
        }
        return database
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      private func makeMockStateSerialization() throws -> CKSyncEngine.State.Serialization {
        try JSONDecoder().decode(
          CKSyncEngine.State.Serialization.self,
          from: Data(#"{"data":""}"#.utf8)
        )
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      private func makeTestContainer(
        identifier: String
      ) -> MockCloudContainer {
        let privateDatabase = MockCloudDatabase(databaseScope: .private)
        let sharedDatabase = MockCloudDatabase(databaseScope: .shared)
        let container = MockCloudContainer(
          accountStatus: .available,
          containerIdentifier: identifier,
          privateCloudDatabase: privateDatabase,
          sharedCloudDatabase: sharedDatabase
        )
        privateDatabase.set(container: container)
        sharedDatabase.set(container: container)
        return container
      }

      // Case A: New parent record + simulated termination before .stateUpdate -> relaunch recovers
      // pending save and creating a child afterwards succeeds without .referenceViolation.
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/593"))
      func pendingSaveSurvivesTerminationBeforeStateUpdate_NewParentAndChild() async throws {
        let tempDir = FileManager.default.temporaryDirectory
          .appending(path: "sqlite-data-593-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let containerIdentifier = "iCloud.co.pointfree.Testing.593.\(UUID().uuidString)"
        let container = makeTestContainer(identifier: containerIdentifier)

        // First process launch: create parent record, commit, terminate BEFORE .stateUpdate.
        do {
          let db = try makePersistentTestDatabase(directory: tempDir)
          let engine1 = try await SyncEngine(
            container: container,
            userDatabase: UserDatabase(database: db),
            tables: RemindersList.self, Reminder.self
          )
          try await engine1.processPendingDatabaseChanges(scope: .private)

          try await db.write { db in
            try RemindersList.insert { RemindersList(id: 1, title: "Personal") }.execute(db)
          }
          // Pending save is in engine1's in-memory state, but .stateUpdate never ran!
          #expect(engine1.private.state.pendingRecordZoneChanges.count == 1)
          // Simulate abrupt process termination without calling .stateUpdate or sendChanges.
        }

        // Second process launch on same on-disk database & metadatabase (fresh SyncEngine state).
        do {
          let db = try makePersistentTestDatabase(directory: tempDir)
          let engine2 = try await SyncEngine(
            container: container,
            userDatabase: UserDatabase(database: db),
            tables: RemindersList.self, Reminder.self
          )
          try await engine2.processPendingDatabaseChanges(scope: .private)

          // Create child referencing parent #1 and sync.
          try await db.write { db in
            try Reminder.insert {
              Reminder(id: 1, title: "Get milk", remindersListID: 1)
            }
            .execute(db)
          }
          try await engine2.processPendingRecordZoneChanges(scope: .private)

          // Both parent and child must exist locally (no .referenceViolation deletion) and on server.
          try await db.read { db in
            try #expect(RemindersList.all.fetchAll(db) == [RemindersList(id: 1, title: "Personal")])
            try #expect(
              Reminder.all.fetchAll(db) == [
                Reminder(id: 1, title: "Get milk", remindersListID: 1)
              ]
            )
          }
          let serverRecords = container.privateCloudDatabase.state.withValue {
            $0.storage[SyncEngine.defaultTestZone.zoneID]?.records ?? [:]
          }
          #expect(serverRecords[RemindersList.recordID(for: 1)] != nil)
          #expect(serverRecords[Reminder.recordID(for: 1)] != nil)
        }
      }

      // Case B: Edited already-synced record + simulated termination before .stateUpdate ->
      // relaunch still uploads the edit to CloudKit.
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/593"))
      func pendingEditSurvivesTerminationBeforeStateUpdate() async throws {
        let tempDir = FileManager.default.temporaryDirectory
          .appending(path: "sqlite-data-593-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let containerIdentifier = "iCloud.co.pointfree.Testing.593.\(UUID().uuidString)"
        let container = makeTestContainer(identifier: containerIdentifier)

        do {
          let db = try makePersistentTestDatabase(directory: tempDir)
          let engine1 = try await SyncEngine(
            container: container,
            userDatabase: UserDatabase(database: db),
            tables: RemindersList.self, Reminder.self
          )
          try await engine1.processPendingDatabaseChanges(scope: .private)

          try await db.write { db in
            try RemindersList.insert { RemindersList(id: 1, title: "Personal") }.execute(db)
          }
          try await engine1.processPendingRecordZoneChanges(scope: .private)

          // Edit already-synced record and terminate BEFORE .stateUpdate.
          try await withDependencies {
            $0.currentTime.now += 1
          } operation: {
            try await db.write { db in
              try RemindersList.find(1).update { $0.title = "Updated" }.execute(db)
            }
          }
          #expect(engine1.private.state.pendingRecordZoneChanges.count == 1)
        }

        do {
          let db = try makePersistentTestDatabase(directory: tempDir)
          let engine2 = try await SyncEngine(
            container: container,
            userDatabase: UserDatabase(database: db),
            tables: RemindersList.self, Reminder.self
          )
          try await engine2.processPendingDatabaseChanges(scope: .private)
          try await engine2.processPendingRecordZoneChanges(scope: .private)

          let savedTitle = container.privateCloudDatabase.state.withValue {
            $0.storage[SyncEngine.defaultTestZone.zoneID]?.records[RemindersList.recordID(for: 1)]?
              .encryptedValues["title"] as? String
          }
          #expect(savedTitle == "Updated")
        }
      }

      // Case C: Deleted record + simulated termination before .stateUpdate -> relaunch still
      // uploads the deletion to CloudKit.
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/593"))
      func pendingDeleteSurvivesTerminationBeforeStateUpdate() async throws {
        let tempDir = FileManager.default.temporaryDirectory
          .appending(path: "sqlite-data-593-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let containerIdentifier = "iCloud.co.pointfree.Testing.593.\(UUID().uuidString)"
        let container = makeTestContainer(identifier: containerIdentifier)

        do {
          let db = try makePersistentTestDatabase(directory: tempDir)
          let engine1 = try await SyncEngine(
            container: container,
            userDatabase: UserDatabase(database: db),
            tables: RemindersList.self, Reminder.self
          )
          try await engine1.processPendingDatabaseChanges(scope: .private)

          try await db.write { db in
            try RemindersList.insert { RemindersList(id: 1, title: "Personal") }.execute(db)
          }
          try await engine1.processPendingRecordZoneChanges(scope: .private)

          // Delete record and terminate BEFORE .stateUpdate.
          try await db.write { db in
            try RemindersList.find(1).delete().execute(db)
          }
          #expect(engine1.private.state.pendingRecordZoneChanges.count == 1)
        }

        do {
          let db = try makePersistentTestDatabase(directory: tempDir)
          let engine2 = try await SyncEngine(
            container: container,
            userDatabase: UserDatabase(database: db),
            tables: RemindersList.self, Reminder.self
          )
          try await engine2.processPendingDatabaseChanges(scope: .private)
          try await engine2.processPendingRecordZoneChanges(scope: .private)

          let serverRecords = container.privateCloudDatabase.state.withValue {
            $0.storage[SyncEngine.defaultTestZone.zoneID]?.records ?? [:]
          }
          #expect(serverRecords[RemindersList.recordID(for: 1)] == nil)
        }
      }

      // Case D: Normal .stateUpdate persistence cleans up acknowledged rows and does not
      // re-queue them on relaunch.
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/593"))
      func stateUpdateDrainsAcknowledgedPendingChanges() async throws {
        let tempDir = FileManager.default.temporaryDirectory
          .appending(path: "sqlite-data-593-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let containerIdentifier = "iCloud.co.pointfree.Testing.593.\(UUID().uuidString)"
        let container = makeTestContainer(identifier: containerIdentifier)
        let serialization = try makeMockStateSerialization()

        do {
          let db = try makePersistentTestDatabase(directory: tempDir)
          let engine1 = try await SyncEngine(
            container: container,
            userDatabase: UserDatabase(database: db),
            tables: RemindersList.self, Reminder.self
          )

          try await db.write { db in
            try RemindersList.insert { RemindersList(id: 1, title: "Personal") }.execute(db)
          }

          // Before .stateUpdate, the pending row must remain persisted on disk.
          try await engine1.metadatabase.read { db in
            try #expect(PendingRecordZoneChange.fetchCount(db) == 1)
          }

          // Deliver .stateUpdate -> StateSerialization persisted & acknowledged row drained.
          await engine1.handleEvent(
            .stateUpdate(stateSerialization: serialization),
            syncEngine: engine1.private
          )

          try await engine1.metadatabase.read { db in
            try #expect(PendingRecordZoneChange.fetchCount(db) == 0)
            try #expect(StateSerialization.fetchCount(db) == 1)
          }
        }

        // On relaunch, no stale pending rows remain to re-queue.
        do {
          let db = try makePersistentTestDatabase(directory: tempDir)
          let engine2 = try await SyncEngine(
            container: container,
            userDatabase: UserDatabase(database: db),
            tables: RemindersList.self, Reminder.self
          )
          #expect(engine2.private.state.pendingRecordZoneChanges.isEmpty)
        }
      }

      // Case E: Race safety & SQLite rowid reuse:
      // 1) A pending change inserted after a previous batch was handed off (not yet handed off)
      //    must NOT be deleted by the earlier .stateUpdate.
      // 2) After .stateUpdate drains the table (empty), a subsequent write that reuses rowid=1
      //    must still be handed off and persisted.
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/593"))
      func stateUpdatePreservesUnhandedOffChangesAndHandlesRowIDReuse() async throws {
        let tempDir = FileManager.default.temporaryDirectory
          .appending(path: "sqlite-data-593-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let containerIdentifier = "iCloud.co.pointfree.Testing.593.\(UUID().uuidString)"
        let container = makeTestContainer(identifier: containerIdentifier)
        let serialization = try makeMockStateSerialization()

        let db = try makePersistentTestDatabase(directory: tempDir)
        let engine = try await SyncEngine(
          container: container,
          userDatabase: UserDatabase(database: db),
          tables: RemindersList.self, Reminder.self
        )

        // Commit #1 -> handed off to private engine.
        try await db.write { db in
          try RemindersList.insert { RemindersList(id: 1, title: "First") }.execute(db)
        }

        // Simulate a newer un-handed-off pending change arriving in the table before .stateUpdate
        // for Commit #1 runs (e.g., concurrent commit or quotaExceeded re-enqueue).
        try await engine.metadatabase.write { db in
          try PendingRecordZoneChange.insert {
            PendingRecordZoneChange(
              .saveRecord(RemindersList.recordID(for: 2)),
              databaseScope: .private
            )
          }
          .execute(db)
        }

        // .stateUpdate for Commit #1 must delete ONLY Commit #1's handed-off row, not row #2.
        await engine.handleEvent(
          .stateUpdate(stateSerialization: serialization),
          syncEngine: engine.private
        )

        let remainingAfterFirstStateUpdate = try await engine.metadatabase.read { db in
          try PendingRecordZoneChange.select(\.pendingRecordZoneChange).fetchAll(db)
        }
        #expect(remainingAfterFirstStateUpdate == [.saveRecord(RemindersList.recordID(for: 2))])

        // Clean up row #2 so the table becomes empty, forcing SQLite to reuse rowid=1 next.
        try await engine.metadatabase.write { db in
          try PendingRecordZoneChange.delete().execute(db)
        }

        // Commit #3 into the now-empty table (SQLite reuses rowid=1).
        try await db.write { db in
          try RemindersList.insert { RemindersList(id: 3, title: "Third") }.execute(db)
        }

        // Must be handed off to private sync engine AND still persisted on disk.
        #expect(
          engine.private.state.pendingRecordZoneChanges.contains(
            .saveRecord(RemindersList.recordID(for: 3))
          )
        )
        try await engine.metadatabase.read { db in
          try #expect(PendingRecordZoneChange.fetchCount(db) == 1)
        }

        // Subsequent .stateUpdate drains row #3 cleanly.
        await engine.handleEvent(
          .stateUpdate(stateSerialization: serialization),
          syncEngine: engine.private
        )
        try await engine.metadatabase.read { db in
          try #expect(PendingRecordZoneChange.fetchCount(db) == 0)
        }
      }

      // Case F: Private vs Shared scope isolation: .stateUpdate on .private must NOT delete
      // unpersisted .shared pending changes (and vice versa).
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/593"))
      func stateUpdateIsolatesPrivateAndSharedScopes() async throws {
        let tempDir = FileManager.default.temporaryDirectory
          .appending(path: "sqlite-data-593-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let containerIdentifier = "iCloud.co.pointfree.Testing.593.\(UUID().uuidString)"
        let container = makeTestContainer(identifier: containerIdentifier)
        let serialization = try makeMockStateSerialization()

        let db = try makePersistentTestDatabase(directory: tempDir)
        let engine = try await SyncEngine(
          container: container,
          userDatabase: UserDatabase(database: db),
          tables: RemindersList.self, Reminder.self
        )

        // Seed an external shared RemindersList so child reminders live in the .shared scope.
        let externalZoneID = CKRecordZone.ID(
          zoneName: "external.zone",
          ownerName: "external.owner"
        )
        let externalZone = CKRecordZone(zoneID: externalZoneID)
        let sharedListRecord = CKRecord(
          recordType: RemindersList.tableName,
          recordID: RemindersList.recordID(for: 1, zoneID: externalZoneID)
        )
        sharedListRecord.setValue(1, forKey: "id", at: 0)
        sharedListRecord.setValue("Shared List", forKey: "title", at: 0)
        let share = CKShare(
          rootRecord: sharedListRecord,
          shareID: CKRecord.ID(
            recordName: "share-\(sharedListRecord.recordID.recordName)",
            zoneID: externalZoneID
          )
        )
        try await engine.modifyRecordZones(scope: .shared, saving: [externalZone]).notify()
        try await engine.modifyRecords(scope: .shared, saving: [sharedListRecord, share]).notify()

        // Write one private record and one shared record.
        try await db.write { db in
          try RemindersList.insert { RemindersList(id: 2, title: "Private List") }.execute(db)
          try Reminder.insert {
            Reminder(id: 1, title: "Shared Task", remindersListID: 1)
          }
          .execute(db)
        }

        try await engine.metadatabase.read { db in
          try #expect(PendingRecordZoneChange.fetchCount(db) == 2)
        }

        // .stateUpdate on .private must ONLY delete the .private row.
        await engine.handleEvent(
          .stateUpdate(stateSerialization: serialization),
          syncEngine: engine.private
        )

        let remainingScopesAfterPrivateUpdate = try await engine.metadatabase.read { db in
          try PendingRecordZoneChange.select(\.databaseScope).fetchAll(db)
        }
        #expect(remainingScopesAfterPrivateUpdate == [.shared])

        // .stateUpdate on .shared now deletes the .shared row.
        await engine.handleEvent(
          .stateUpdate(stateSerialization: serialization),
          syncEngine: engine.shared
        )

        try await engine.metadatabase.read { db in
          try #expect(PendingRecordZoneChange.fetchCount(db) == 0)
        }
      }

      // Case G: Stale snapshot acknowledgment must NOT delete a newer unsent pending change
      // when SQLite reuses the same rowid for a different record.
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/593"))
      func staleAcknowledgmentDoesNotDeleteReusedRowIDForDifferentRecord() async throws {
        let tempDir = FileManager.default.temporaryDirectory
          .appending(path: "sqlite-data-593-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let containerIdentifier = "iCloud.co.pointfree.Testing.593.\(UUID().uuidString)"
        let container = makeTestContainer(identifier: containerIdentifier)
        let serialization = try makeMockStateSerialization()

        let db = try makePersistentTestDatabase(directory: tempDir)
        let engine = try await SyncEngine(
          container: container,
          userDatabase: UserDatabase(database: db),
          tables: RemindersList.self, Reminder.self
        )

        try await db.write { db in
          try RemindersList.insert { RemindersList(id: 1, title: "First") }.execute(db)
        }
        let firstRowIDs = try await engine.metadatabase.read { db in
          try PendingRecordZoneChange.select { _ in #sql("rowid", as: Int64.self) }.fetchAll(db)
        }
        #expect(firstRowIDs == [1])

        // Simulate a concurrent stateUpdate/send snapshotting handed-off changes outside write.
        let staleSnapshot = engine.snapshotHandedOffPendingRecordZoneChanges(scope: .private)

        // Another stateUpdate completes first and deletes rowid 1.
        await engine.handleEvent(
          .stateUpdate(stateSerialization: serialization),
          syncEngine: engine.private
        )
        try await engine.metadatabase.read { db in
          try #expect(PendingRecordZoneChange.fetchCount(db) == 0)
        }

        // A new unsent change is enqueued and SQLite reuses rowid 1.
        try await db.write { db in
          try RemindersList.insert { RemindersList(id: 2, title: "Second") }.execute(db)
        }
        let reusedRowIDs = try await engine.metadatabase.read { db in
          try PendingRecordZoneChange.select { _ in #sql("rowid", as: Int64.self) }.fetchAll(db)
        }
        #expect(reusedRowIDs == [1])

        // The delayed cleanup from the stale snapshot must NOT delete the reused rowid.
        await engine.acknowledgeHandedOffPendingRecordZoneChanges(
          staleSnapshot,
          scope: .private
        )

        let remainingChanges = try await engine.metadatabase.read { db in
          try PendingRecordZoneChange.select(\.pendingRecordZoneChange).fetchAll(db)
        }
        #expect(remainingChanges == [.saveRecord(RemindersList.recordID(for: 2))])

        // A subsequent stateUpdate drains the newer change cleanly.
        await engine.handleEvent(
          .stateUpdate(stateSerialization: serialization),
          syncEngine: engine.private
        )
        try await engine.metadatabase.read { db in
          try #expect(PendingRecordZoneChange.fetchCount(db) == 0)
        }
      }

      // Case H: Stale snapshot acknowledgment must NOT delete a newer unsent pending change
      // when SQLite reuses the same rowid for an edit to the exact same record.
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/593"))
      func staleAcknowledgmentDoesNotDeleteReusedRowIDForSameRecord() async throws {
        let tempDir = FileManager.default.temporaryDirectory
          .appending(path: "sqlite-data-593-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let containerIdentifier = "iCloud.co.pointfree.Testing.593.\(UUID().uuidString)"
        let container = makeTestContainer(identifier: containerIdentifier)
        let serialization = try makeMockStateSerialization()

        let db = try makePersistentTestDatabase(directory: tempDir)
        let engine = try await SyncEngine(
          container: container,
          userDatabase: UserDatabase(database: db),
          tables: RemindersList.self, Reminder.self
        )

        try await db.write { db in
          try RemindersList.insert { RemindersList(id: 1, title: "First") }.execute(db)
        }
        let staleSnapshot = engine.snapshotHandedOffPendingRecordZoneChanges(scope: .private)

        // First stateUpdate drains rowid 1.
        await engine.handleEvent(
          .stateUpdate(stateSerialization: serialization),
          syncEngine: engine.private
        )

        // User edits the same record, re-inserting .saveRecord(recordID(for: 1)) at rowid 1.
        try await db.write { db in
          try RemindersList.find(1).update { $0.title = "First Edited" }.execute(db)
        }
        let reusedRowIDs = try await engine.metadatabase.read { db in
          try PendingRecordZoneChange.select { _ in #sql("rowid", as: Int64.self) }.fetchAll(db)
        }
        #expect(reusedRowIDs == [1])

        // Delayed cleanup from staleSnapshot must NOT delete the newer edit's row.
        await engine.acknowledgeHandedOffPendingRecordZoneChanges(
          staleSnapshot,
          scope: .private
        )

        let remainingChanges = try await engine.metadatabase.read { db in
          try PendingRecordZoneChange.select(\.pendingRecordZoneChange).fetchAll(db)
        }
        #expect(remainingChanges == [.saveRecord(RemindersList.recordID(for: 1))])
      }

      // Case I: Stale .private snapshot acknowledgment must NOT delete a newer .shared pending
      // change that reused the same rowid.
      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test(.bug("https://github.com/pointfreeco/sqlite-data/issues/593"))
      func stalePrivateAcknowledgmentDoesNotDeleteReusedRowIDForSharedRecord() async throws {
        let tempDir = FileManager.default.temporaryDirectory
          .appending(path: "sqlite-data-593-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let containerIdentifier = "iCloud.co.pointfree.Testing.593.\(UUID().uuidString)"
        let container = makeTestContainer(identifier: containerIdentifier)
        let serialization = try makeMockStateSerialization()

        let db = try makePersistentTestDatabase(directory: tempDir)
        let engine = try await SyncEngine(
          container: container,
          userDatabase: UserDatabase(database: db),
          tables: RemindersList.self, Reminder.self
        )

        let externalZoneID = CKRecordZone.ID(
          zoneName: "external.zone",
          ownerName: "external.owner"
        )
        let externalZone = CKRecordZone(zoneID: externalZoneID)
        let sharedListRecord = CKRecord(
          recordType: RemindersList.tableName,
          recordID: RemindersList.recordID(for: 1, zoneID: externalZoneID)
        )
        sharedListRecord.setValue(1, forKey: "id", at: 0)
        sharedListRecord.setValue("Shared List", forKey: "title", at: 0)
        let share = CKShare(
          rootRecord: sharedListRecord,
          shareID: CKRecord.ID(
            recordName: "share-\(sharedListRecord.recordID.recordName)",
            zoneID: externalZoneID
          )
        )
        try await engine.modifyRecordZones(scope: .shared, saving: [externalZone]).notify()
        try await engine.modifyRecords(scope: .shared, saving: [sharedListRecord, share]).notify()

        // Insert a private record at rowid 1 and snapshot before draining it.
        try await db.write { db in
          try RemindersList.insert { RemindersList(id: 2, title: "Private List") }.execute(db)
        }
        let stalePrivateSnapshot = engine.snapshotHandedOffPendingRecordZoneChanges(
          scope: .private
        )
        await engine.handleEvent(
          .stateUpdate(stateSerialization: serialization),
          syncEngine: engine.private
        )

        // Insert a shared record; SQLite reuses rowid 1.
        try await db.write { db in
          try Reminder.insert {
            Reminder(id: 1, title: "Shared Task", remindersListID: 1)
          }
          .execute(db)
        }
        let reusedRowIDs = try await engine.metadatabase.read { db in
          try PendingRecordZoneChange.select { _ in #sql("rowid", as: Int64.self) }.fetchAll(db)
        }
        #expect(reusedRowIDs == [1])

        // Delayed .private cleanup must NOT delete the .shared row at rowid 1.
        await engine.acknowledgeHandedOffPendingRecordZoneChanges(
          stalePrivateSnapshot,
          scope: .private
        )

        let remainingScopes = try await engine.metadatabase.read { db in
          try PendingRecordZoneChange.select(\.databaseScope).fetchAll(db)
        }
        #expect(remainingScopes == [.shared])
      }
    }

    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    @Test func testSyncEngine() throws {
      @Dependency(\.defaultSyncEngine) var syncEngine
      _ = syncEngine
    }

    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    @Test(.dependency(\.context, .preview)) func previewSyncEngine() throws {
      @Dependency(\.defaultSyncEngine) var syncEngine
      _ = syncEngine
    }
  }

  private func databaseWithForeignKeys() throws -> any DatabaseWriter {
    try DatabaseQueue()
  }
#endif
