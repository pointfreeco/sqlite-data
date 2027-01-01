#if canImport(CloudKit)
  import Clocks
  import CloudKit
  import ConcurrencyExtrasTestSupport
  import DependenciesTestSupport
  import OrderedCollections
  import SQLiteData
  import SnapshotTesting
  import Testing
  import TestLocals
  import os

  @Suite(
    .snapshots(record: .missing),
    .dependencies {
      $0.currentTime.now = 0
      $0.continuousClock = TestClock<Duration>()
      $0.cloudKitClock = TestClock<Duration>()
      $0.dataManager = InMemoryDataManager()
      $0.uuid = .incrementing
    },
    .taskLocal($attachMetadatabase, false)
  )
  class BaseCloudKitTests: @unchecked Sendable {
    let userDatabase: UserDatabase
    private let _syncEngine: any Sendable
    private let _container: any Sendable
    private let filePath: StaticString
    private let fileID: StaticString
    private let line: UInt
    private let column: UInt

    @Dependency(\.continuousClock) var clock
    @Dependency(\.currentTime.now) var now
    @Dependency(\.dataManager) var dataManager
    var inMemoryDataManager: InMemoryDataManager {
      dataManager as! InMemoryDataManager
    }
    var testClock: TestClock<Duration> {
      clock as! TestClock<Duration>
    }
    @Dependency(\.cloudKitClock, as: TestClock<Duration>.self) var cloudKitClock

    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    var container: MockCloudContainer {
      _container as! MockCloudContainer
    }

    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    var syncEngine: SyncEngine {
      _syncEngine as! SyncEngine
    }

    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    init(
      fileID: StaticString = #fileID,
      filePath: StaticString = #filePath,
      line: UInt = #line,
      column: UInt = #column
    ) async throws {
      self.fileID = fileID
      self.filePath = filePath
      self.line = line
      self.column = column
      let testContainerIdentifier = "iCloud.co.pointfree.Testing.\(UUID())"

      self.userDatabase = UserDatabase(
        database: try SQLiteDataTests.database(
          containerIdentifier: testContainerIdentifier,
          attachMetadatabase: attachMetadatabase
        )
      )
      try await prepareDatabase(userDatabase)
      let privateDatabase = MockCloudDatabase(
        databaseScope: .private,
        quota: quota,
        rateLimit: rateLimit,
        rateLimitDuration: rateLimitDuration
      )
      let sharedDatabase = MockCloudDatabase(
        databaseScope: .shared,
        quota: quota,
        rateLimit: rateLimit,
        rateLimitDuration: rateLimitDuration
      )
      let container = MockCloudContainer(
        accountStatus: accountStatus,
        containerIdentifier: testContainerIdentifier,
        privateCloudDatabase: privateDatabase,
        sharedCloudDatabase: sharedDatabase
      )
      _container = container
      privateDatabase.set(container: container)
      sharedDatabase.set(container: container)
      _syncEngine = try await SyncEngine(
        container: container,
        userDatabase: self.userDatabase,
        delegate: syncEngineDelegate,
        tables: Reminder.self,
        RemindersList.self,
        RemindersListAsset.self,
        Tag.self,
        ReminderTag.self,
        Parent.self,
        ChildWithOnDeleteSetNull.self,
        ChildWithOnDeleteSetDefault.self,
        ModelA.self,
        ModelB.self,
        ModelC.self,
        ScopedModel.self,
        privateTables: RemindersListPrivate.self,
        startImmediately: startImmediately
      )
      if startImmediately, accountStatus == .available {
        await syncEngine.handleEvent(
          .accountChange(changeType: .signIn(currentUser: currentUserRecordID)),
          syncEngine: syncEngine.private
        )
        await syncEngine.handleEvent(
          .accountChange(changeType: .signIn(currentUser: currentUserRecordID)),
          syncEngine: syncEngine.shared
        )
        try await syncEngine.processPendingDatabaseChanges(scope: .private)
      }
    }

    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    func signOut() async {
      container._accountStatus.withValue { $0 = .noAccount }
      await syncEngine.handleEvent(
        .accountChange(changeType: .signOut(previousUser: previousUserRecordID)),
        syncEngine: syncEngine.private
      )
      await syncEngine.handleEvent(
        .accountChange(changeType: .signOut(previousUser: previousUserRecordID)),
        syncEngine: syncEngine.shared
      )
    }

    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    func softSignOut() async {
      container._accountStatus.withValue { $0 = .temporarilyUnavailable }
    }

    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    func signIn() async {
      container._accountStatus.withValue { $0 = .available }
      // NB: Emulates what CKSyncEngine does when signing in
      syncEngine.private.state.removePendingChanges()
      syncEngine.shared.state.removePendingChanges()
      await syncEngine.acknowledgeHandedOffPendingRecordZoneChanges(
        rowIDs: syncEngine.snapshotHandedOffPendingRecordZoneChangeRowIDs(scope: .private),
        scope: .private
      )
      await syncEngine.acknowledgeHandedOffPendingRecordZoneChanges(
        rowIDs: syncEngine.snapshotHandedOffPendingRecordZoneChangeRowIDs(scope: .shared),
        scope: .shared
      )
      await syncEngine.handleEvent(
        .accountChange(changeType: .signIn(currentUser: currentUserRecordID)),
        syncEngine: syncEngine.private
      )
      await syncEngine.handleEvent(
        .accountChange(changeType: .signIn(currentUser: currentUserRecordID)),
        syncEngine: syncEngine.shared
      )
    }

    deinit {
      if #available(iOS 17, macOS 14, tvOS 17, watchOS 10, *) {
        guard syncEngine.isRunning
        else { return }

        syncEngine.shared.assertFetchChangesScopes(
          [],
          fileID: fileID,
          filePath: filePath,
          line: line,
          column: column
        )
        syncEngine.shared.state.assertPendingDatabaseChanges(
          [],
          fileID: fileID,
          filePath: filePath,
          line: line,
          column: column
        )
        syncEngine.shared.state.assertPendingRecordZoneChanges(
          [],
          fileID: fileID,
          filePath: filePath,
          line: line,
          column: column
        )
        syncEngine.shared.assertAcceptedShareMetadata(
          [],
          fileID: fileID,
          filePath: filePath,
          line: line,
          column: column
        )
        syncEngine.private.assertFetchChangesScopes(
          [],
          fileID: fileID,
          filePath: filePath,
          line: line,
          column: column
        )
        syncEngine.private.state.assertPendingDatabaseChanges(
          [],
          fileID: fileID,
          filePath: filePath,
          line: line,
          column: column
        )
        syncEngine.private.state.assertPendingRecordZoneChanges(
          [],
          fileID: fileID,
          filePath: filePath,
          line: line,
          column: column
        )
        syncEngine.private.assertAcceptedShareMetadata(
          [],
          fileID: fileID,
          filePath: filePath,
          line: line,
          column: column
        )
        #expect(
          !syncEngine.private.state.hasPendingUntrackedChanges,
          sourceLocation: SourceLocation(
            fileID: String(describing: fileID),
            filePath: String(describing: filePath),
            line: Int(line),
            column: Int(column)
          )
        )
        #expect(
          !syncEngine.shared.state.hasPendingUntrackedChanges,
          sourceLocation: SourceLocation(
            fileID: String(describing: fileID),
            filePath: String(describing: filePath),
            line: Int(line),
            column: Int(column)
          )
        )

        try! syncEngine.metadatabase.read { db in
          try #expect(UnsyncedRecordID.fetchCount(db) == 0)
          try #expect(PendingRecordZoneChange.fetchCount(db) == 0)
        }
      } else {
        Issue.record("Tests must be run on iOS 17+, macOS 14+, tvOS 17+ and watchOS 10+.")
      }
    }
  }

  @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
  extension SyncEngine {
    var `private`: MockSyncEngine {
      syncEngines.private as! MockSyncEngine
    }
    var shared: MockSyncEngine {
      syncEngines.shared as! MockSyncEngine
    }
    static nonisolated let defaultTestZone = CKRecordZone(
      zoneName: "zone"
    )
    convenience init<
      each T1: PrimaryKeyedTable & _SendableMetatype,
      each T2: PrimaryKeyedTable & _SendableMetatype
    >(
      container: any CloudContainer,
      userDatabase: UserDatabase,
      delegate: (any SyncEngineDelegate)? = nil,
      tables: repeat (each T1).Type,
      privateTables: repeat (each T2).Type,
      startImmediately: Bool = true
    ) async throws
    where
      repeat (each T1).PrimaryKey.QueryOutput: IdentifierStringConvertible,
      repeat (each T1).TableColumns.PrimaryColumn: WritableTableColumnExpression,
      repeat (each T2).PrimaryKey.QueryOutput: IdentifierStringConvertible,
      repeat (each T2).TableColumns.PrimaryColumn: WritableTableColumnExpression
    {
      var allTables: [any SynchronizableTable] = []
      var allPrivateTables: [any SynchronizableTable] = []
      for table in repeat each tables {
        allTables.append(SynchronizedTable(for: table))
      }
      for privateTable in repeat each privateTables {
        allPrivateTables.append(SynchronizedTable(for: privateTable))
      }
      try await self.init(
        container: container,
        userDatabase: userDatabase,
        delegate: delegate,
        tables: allTables,
        privateTables: allPrivateTables,
        startImmediately: startImmediately
      )
    }
    convenience init(
      container: any CloudContainer,
      userDatabase: UserDatabase,
      delegate: (any SyncEngineDelegate)? = nil,
      tables: [any SynchronizableTable],
      privateTables: [any SynchronizableTable] = [],
      startImmediately: Bool = true
    ) async throws {
      try self.init(
        container: container,
        defaultZone: Self.defaultTestZone,
        defaultSyncEngines: { _, syncEngine in
          (
            MockSyncEngine(
              database: container.privateCloudDatabase as! MockCloudDatabase,
              parentSyncEngine: syncEngine,
              state: MockSyncEngineState()
            ),
            MockSyncEngine(
              database: container.sharedCloudDatabase as! MockCloudDatabase,
              parentSyncEngine: syncEngine,
              state: MockSyncEngineState()
            )
          )
        },
        userDatabase: userDatabase,
        logger: Logger(.disabled),
        delegate: delegate,
        tables: tables,
        privateTables: privateTables
      )
      try setUpSyncEngine()
      if startImmediately {
        try await start()
      }
    }
  }

  private let previousUserRecordID = CKRecord.ID(
    recordName: "previousUser"
  )
  private let currentUserRecordID = CKRecord.ID(
    recordName: "currentUser"
  )

  // NB: This conformance is only used for ease of testing. In general it is not appropriate to
  // conform integer types to this protocol.
  extension Int: IdentifierStringConvertible {}
#endif
