#if canImport(CloudKit)
  import CloudKit
  import ConcurrencyExtras
  import CustomDump
  import DependenciesTestSupport
  import Foundation
  import InlineSnapshotTesting
  import OSLog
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
      @Test func sendChanges_PrivateFailureDoesNotCancelShared() async throws {
        struct PrivateError: Error, Equatable {}

        let sharedStarted = AsyncStream.makeStream(of: Void.self)
        let allowSharedToFinish = AsyncStream.makeStream(of: Void.self)
        let sharedWasCancelled = LockIsolated(false)
        let sharedFinished = LockIsolated(false)
        let sharedHasPendingUntrackedDuringSend = LockIsolated(false)

        let privateEngine = LockIsolated<TestSyncEngine?>(nil)
        let sharedEngine = LockIsolated<TestSyncEngine?>(nil)

        let syncEngine = try await makeTestSyncEngine(
          onPrivateSend: { _ in
            var iterator = sharedStarted.stream.makeAsyncIterator()
            _ = await iterator.next()
            Task {
              try? await Task.sleep(for: .milliseconds(50))
              allowSharedToFinish.continuation.finish()
            }
            throw PrivateError()
          },
          onSharedSend: { _ in
            sharedStarted.continuation.yield()
            try await withTaskCancellationHandler {
              var iterator = allowSharedToFinish.stream.makeAsyncIterator()
              _ = await iterator.next()
              try Task.checkCancellation()
              sharedHasPendingUntrackedDuringSend.setValue(
                sharedEngine.value?.state.hasPendingUntrackedChanges ?? false
              )
              sharedFinished.setValue(true)
            } onCancel: {
              sharedWasCancelled.setValue(true)
              allowSharedToFinish.continuation.finish()
            }
          },
          captureEngines: { `private`, shared in
            privateEngine.setValue(`private`)
            sharedEngine.setValue(shared)
          }
        )

        await #expect(throws: PrivateError.self) {
          try await syncEngine.sendChanges()
        }
        #expect(!sharedWasCancelled.value)
        #expect(sharedFinished.value)
        #expect(sharedHasPendingUntrackedDuringSend.value)
        #expect(privateEngine.value?.state.hasPendingUntrackedChanges == false)
        #expect(sharedEngine.value?.state.hasPendingUntrackedChanges == false)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func sendChanges_SharedFailureDoesNotCancelPrivate() async throws {
        struct SharedError: Error, Equatable {}

        let privateStarted = AsyncStream.makeStream(of: Void.self)
        let allowPrivateToFinish = AsyncStream.makeStream(of: Void.self)
        let privateWasCancelled = LockIsolated(false)
        let privateFinished = LockIsolated(false)

        let syncEngine = try await makeTestSyncEngine(
          onPrivateSend: { _ in
            privateStarted.continuation.yield()
            try await withTaskCancellationHandler {
              var iterator = allowPrivateToFinish.stream.makeAsyncIterator()
              _ = await iterator.next()
              try Task.checkCancellation()
              privateFinished.setValue(true)
            } onCancel: {
              privateWasCancelled.setValue(true)
              allowPrivateToFinish.continuation.finish()
            }
          },
          onSharedSend: { _ in
            var iterator = privateStarted.stream.makeAsyncIterator()
            _ = await iterator.next()
            Task {
              try? await Task.sleep(for: .milliseconds(50))
              allowPrivateToFinish.continuation.finish()
            }
            throw SharedError()
          }
        )

        await #expect(throws: SharedError.self) {
          try await syncEngine.sendChanges()
        }
        #expect(!privateWasCancelled.value)
        #expect(privateFinished.value)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func sendChanges_BothFailThrowsPrivateError() async throws {
        struct PrivateError: Error, Equatable {}
        struct SharedError: Error, Equatable {}

        let sharedStarted = AsyncStream.makeStream(of: Void.self)
        let allowSharedToFinish = AsyncStream.makeStream(of: Void.self)
        let sharedWasCancelled = LockIsolated(false)
        let sharedThrew = LockIsolated(false)

        let syncEngine = try await makeTestSyncEngine(
          onPrivateSend: { _ in
            var iterator = sharedStarted.stream.makeAsyncIterator()
            _ = await iterator.next()
            Task {
              try? await Task.sleep(for: .milliseconds(50))
              allowSharedToFinish.continuation.finish()
            }
            throw PrivateError()
          },
          onSharedSend: { _ in
            sharedStarted.continuation.yield()
            try await withTaskCancellationHandler {
              var iterator = allowSharedToFinish.stream.makeAsyncIterator()
              _ = await iterator.next()
              try Task.checkCancellation()
              sharedThrew.setValue(true)
              throw SharedError()
            } onCancel: {
              sharedWasCancelled.setValue(true)
              allowSharedToFinish.continuation.finish()
            }
          }
        )

        await #expect(throws: PrivateError.self) {
          try await syncEngine.sendChanges()
        }
        #expect(!sharedWasCancelled.value)
        #expect(sharedThrew.value)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func fetchChanges_PrivateFailureDoesNotCancelShared() async throws {
        struct PrivateError: Error, Equatable {}

        let sharedStarted = AsyncStream.makeStream(of: Void.self)
        let allowSharedToFinish = AsyncStream.makeStream(of: Void.self)
        let sharedWasCancelled = LockIsolated(false)
        let sharedFinished = LockIsolated(false)

        let syncEngine = try await makeTestSyncEngine(
          onPrivateFetch: { _ in
            var iterator = sharedStarted.stream.makeAsyncIterator()
            _ = await iterator.next()
            Task {
              try? await Task.sleep(for: .milliseconds(50))
              allowSharedToFinish.continuation.finish()
            }
            throw PrivateError()
          },
          onSharedFetch: { _ in
            sharedStarted.continuation.yield()
            try await withTaskCancellationHandler {
              var iterator = allowSharedToFinish.stream.makeAsyncIterator()
              _ = await iterator.next()
              try Task.checkCancellation()
              sharedFinished.setValue(true)
            } onCancel: {
              sharedWasCancelled.setValue(true)
              allowSharedToFinish.continuation.finish()
            }
          }
        )

        await #expect(throws: PrivateError.self) {
          try await syncEngine.fetchChanges()
        }
        #expect(!sharedWasCancelled.value)
        #expect(sharedFinished.value)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func fetchChanges_SharedFailureDoesNotCancelPrivate() async throws {
        struct SharedError: Error, Equatable {}

        let privateStarted = AsyncStream.makeStream(of: Void.self)
        let allowPrivateToFinish = AsyncStream.makeStream(of: Void.self)
        let privateWasCancelled = LockIsolated(false)
        let privateFinished = LockIsolated(false)

        let syncEngine = try await makeTestSyncEngine(
          onPrivateFetch: { _ in
            privateStarted.continuation.yield()
            try await withTaskCancellationHandler {
              var iterator = allowPrivateToFinish.stream.makeAsyncIterator()
              _ = await iterator.next()
              try Task.checkCancellation()
              privateFinished.setValue(true)
            } onCancel: {
              privateWasCancelled.setValue(true)
              allowPrivateToFinish.continuation.finish()
            }
          },
          onSharedFetch: { _ in
            var iterator = privateStarted.stream.makeAsyncIterator()
            _ = await iterator.next()
            Task {
              try? await Task.sleep(for: .milliseconds(50))
              allowPrivateToFinish.continuation.finish()
            }
            throw SharedError()
          }
        )

        await #expect(throws: SharedError.self) {
          try await syncEngine.fetchChanges()
        }
        #expect(!privateWasCancelled.value)
        #expect(privateFinished.value)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func fetchChanges_BothFailThrowsPrivateError() async throws {
        struct PrivateError: Error, Equatable {}
        struct SharedError: Error, Equatable {}

        let sharedStarted = AsyncStream.makeStream(of: Void.self)
        let allowSharedToFinish = AsyncStream.makeStream(of: Void.self)
        let sharedWasCancelled = LockIsolated(false)
        let sharedThrew = LockIsolated(false)

        let syncEngine = try await makeTestSyncEngine(
          onPrivateFetch: { _ in
            var iterator = sharedStarted.stream.makeAsyncIterator()
            _ = await iterator.next()
            Task {
              try? await Task.sleep(for: .milliseconds(50))
              allowSharedToFinish.continuation.finish()
            }
            throw PrivateError()
          },
          onSharedFetch: { _ in
            sharedStarted.continuation.yield()
            try await withTaskCancellationHandler {
              var iterator = allowSharedToFinish.stream.makeAsyncIterator()
              _ = await iterator.next()
              try Task.checkCancellation()
              sharedThrew.setValue(true)
              throw SharedError()
            } onCancel: {
              sharedWasCancelled.setValue(true)
              allowSharedToFinish.continuation.finish()
            }
          }
        )

        await #expect(throws: PrivateError.self) {
          try await syncEngine.fetchChanges()
        }
        #expect(!sharedWasCancelled.value)
        #expect(sharedThrew.value)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func syncChanges_SendFailureStillFetchesChanges() async throws {
        struct SendError: Error, Equatable {}

        let privateFetched = LockIsolated(false)
        let sharedFetched = LockIsolated(false)

        let syncEngine = try await makeTestSyncEngine(
          onPrivateSend: { _ in throw SendError() },
          onPrivateFetch: { _ in privateFetched.setValue(true) },
          onSharedFetch: { _ in sharedFetched.setValue(true) }
        )

        await #expect(throws: SendError.self) {
          try await syncEngine.syncChanges()
        }
        #expect(privateFetched.value)
        #expect(sharedFetched.value)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func syncChanges_SendAndFetchBothFailThrowsSendError() async throws {
        struct SendError: Error, Equatable {}
        struct FetchError: Error, Equatable {}

        let fetchAttempted = LockIsolated(false)

        let syncEngine = try await makeTestSyncEngine(
          onPrivateSend: { _ in throw SendError() },
          onPrivateFetch: { _ in
            fetchAttempted.setValue(true)
            throw FetchError()
          }
        )

        await #expect(throws: SendError.self) {
          try await syncEngine.syncChanges()
        }
        #expect(fetchAttempted.value)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func syncChanges_FetchFailureThrowsFetchError() async throws {
        struct FetchError: Error, Equatable {}

        let syncEngine = try await makeTestSyncEngine(
          onSharedFetch: { _ in throw FetchError() }
        )

        await #expect(throws: FetchError.self) {
          try await syncEngine.syncChanges()
        }
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func syncChanges_CallerCancellationCancelsChildrenAndSkipsFetch() async throws {
        let privateStarted = AsyncStream.makeStream(of: Void.self)
        let sharedStarted = AsyncStream.makeStream(of: Void.self)
        let privateCancelled = LockIsolated(false)
        let sharedCancelled = LockIsolated(false)
        let fetchCalled = LockIsolated(false)

        let syncEngine = try await makeTestSyncEngine(
          onPrivateSend: { _ in
            let release = AsyncStream.makeStream(of: Void.self)
            privateStarted.continuation.yield()
            try await withTaskCancellationHandler {
              var iterator = release.stream.makeAsyncIterator()
              _ = await iterator.next()
              try Task.checkCancellation()
            } onCancel: {
              privateCancelled.setValue(true)
              release.continuation.finish()
            }
          },
          onSharedSend: { _ in
            let release = AsyncStream.makeStream(of: Void.self)
            sharedStarted.continuation.yield()
            try await withTaskCancellationHandler {
              var iterator = release.stream.makeAsyncIterator()
              _ = await iterator.next()
              try Task.checkCancellation()
            } onCancel: {
              sharedCancelled.setValue(true)
              release.continuation.finish()
            }
          },
          onPrivateFetch: { _ in fetchCalled.setValue(true) },
          onSharedFetch: { _ in fetchCalled.setValue(true) }
        )

        let task = Task {
          try await syncEngine.syncChanges()
        }
        var privateIterator = privateStarted.stream.makeAsyncIterator()
        var sharedIterator = sharedStarted.stream.makeAsyncIterator()
        _ = await privateIterator.next()
        _ = await sharedIterator.next()

        task.cancel()

        await #expect(throws: CancellationError.self) {
          try await task.value
        }
        #expect(privateCancelled.value)
        #expect(sharedCancelled.value)
        #expect(!fetchCalled.value)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test func fetchChanges_CallerCancellationCancelsChildren() async throws {
        let privateStarted = AsyncStream.makeStream(of: Void.self)
        let sharedStarted = AsyncStream.makeStream(of: Void.self)
        let privateCancelled = LockIsolated(false)
        let sharedCancelled = LockIsolated(false)

        let syncEngine = try await makeTestSyncEngine(
          onPrivateFetch: { _ in
            let release = AsyncStream.makeStream(of: Void.self)
            privateStarted.continuation.yield()
            try await withTaskCancellationHandler {
              var iterator = release.stream.makeAsyncIterator()
              _ = await iterator.next()
              try Task.checkCancellation()
            } onCancel: {
              privateCancelled.setValue(true)
              release.continuation.finish()
            }
          },
          onSharedFetch: { _ in
            let release = AsyncStream.makeStream(of: Void.self)
            sharedStarted.continuation.yield()
            try await withTaskCancellationHandler {
              var iterator = release.stream.makeAsyncIterator()
              _ = await iterator.next()
              try Task.checkCancellation()
            } onCancel: {
              sharedCancelled.setValue(true)
              release.continuation.finish()
            }
          }
        )

        let task = Task {
          try await syncEngine.fetchChanges()
        }
        var privateIterator = privateStarted.stream.makeAsyncIterator()
        var sharedIterator = sharedStarted.stream.makeAsyncIterator()
        _ = await privateIterator.next()
        _ = await sharedIterator.next()

        task.cancel()

        await #expect(throws: CancellationError.self) {
          try await task.value
        }
        #expect(privateCancelled.value)
        #expect(sharedCancelled.value)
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

  @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
  private func makeTestSyncEngine(
    onPrivateSend: @escaping @Sendable (CKSyncEngine.SendChangesOptions) async throws -> Void = {
      _ in
    },
    onSharedSend: @escaping @Sendable (CKSyncEngine.SendChangesOptions) async throws -> Void = {
      _ in
    },
    onPrivateFetch: @escaping @Sendable (CKSyncEngine.FetchChangesOptions) async throws -> Void = {
      _ in
    },
    onSharedFetch: @escaping @Sendable (CKSyncEngine.FetchChangesOptions) async throws -> Void = {
      _ in
    },
    captureEngines: @escaping @Sendable (TestSyncEngine, TestSyncEngine) -> Void = { _, _ in }
  ) async throws -> SyncEngine {
    let privateDatabase = MockCloudDatabase(databaseScope: .private)
    let sharedDatabase = MockCloudDatabase(databaseScope: .shared)
    let container = MockCloudContainer(
      containerIdentifier: "iCloud.co.pointfree.SQLiteData.Tests.\(UUID())",
      privateCloudDatabase: privateDatabase,
      sharedCloudDatabase: sharedDatabase
    )
    privateDatabase.set(container: container)
    sharedDatabase.set(container: container)
    let syncEngine = try SyncEngine(
      container: container,
      defaultZone: CKRecordZone(zoneName: "zone"),
      defaultSyncEngines: { _, _ in
        let privateEngine = TestSyncEngine(
          database: privateDatabase,
          onFetchChanges: onPrivateFetch,
          onSendChanges: onPrivateSend
        )
        let sharedEngine = TestSyncEngine(
          database: sharedDatabase,
          onFetchChanges: onSharedFetch,
          onSendChanges: onSharedSend
        )
        captureEngines(privateEngine, sharedEngine)
        return (private: privateEngine, shared: sharedEngine)
      },
      userDatabase: UserDatabase(database: DatabaseQueue()),
      logger: Logger(.disabled),
      delegate: nil,
      tables: []
    )
    try syncEngine.setUpSyncEngine()
    try await syncEngine.start()
    return syncEngine
  }

  @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
  private final class TestSyncEngine: SyncEngineProtocol {
    let database: MockCloudDatabase
    let state = MockSyncEngineState()
    let onFetchChanges: @Sendable (CKSyncEngine.FetchChangesOptions) async throws -> Void
    let onSendChanges: @Sendable (CKSyncEngine.SendChangesOptions) async throws -> Void

    init(
      database: MockCloudDatabase,
      onFetchChanges: @escaping @Sendable (CKSyncEngine.FetchChangesOptions) async throws -> Void,
      onSendChanges: @escaping @Sendable (CKSyncEngine.SendChangesOptions) async throws -> Void
    ) {
      self.database = database
      self.onFetchChanges = onFetchChanges
      self.onSendChanges = onSendChanges
    }

    func cancelOperations() async {}

    func fetchChanges(_ options: CKSyncEngine.FetchChangesOptions) async throws {
      try await onFetchChanges(options)
    }

    func recordZoneChangeBatch(
      pendingChanges: [CKSyncEngine.PendingRecordZoneChange],
      recordProvider: @Sendable (CKRecord.ID) async -> CKRecord?
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
      nil
    }

    func sendChanges(_ options: CKSyncEngine.SendChangesOptions) async throws {
      try await onSendChanges(options)
    }
  }
#endif
