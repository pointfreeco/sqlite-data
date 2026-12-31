#if canImport(CloudKit)
  import CloudKit
  import ConcurrencyExtras
  import CustomDump
  import DependenciesTestSupport
  import Foundation
  import InlineSnapshotTesting
  import OSLog
  import Observation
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
      @Test nonisolated func startDoesNotBlockIsRunningDuringEngineInitialization() async throws {
        let tempDirectory = try makeTemporaryDatabaseDirectory()
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let privateDatabase = MockCloudDatabase(databaseScope: .private)
        let sharedDatabase = MockCloudDatabase(databaseScope: .shared)
        let container = MockCloudContainer(
          containerIdentifier: "test.startDoesNotBlockIsRunning",
          privateCloudDatabase: privateDatabase,
          sharedCloudDatabase: sharedDatabase
        )
        let enteredDefaultSyncEngines = DispatchSemaphore(value: 0)
        let allowDefaultSyncEnginesToFinish = DispatchSemaphore(value: 0)
        let syncEngine = try SyncEngine(
          container: container,
          defaultZone: SyncEngine.defaultTestZone,
          defaultSyncEngines: { _, syncEngine in
            enteredDefaultSyncEngines.signal()
            _ = allowDefaultSyncEnginesToFinish.wait(timeout: .now() + 30)
            return (
              MockSyncEngine(
                database: privateDatabase,
                parentSyncEngine: syncEngine,
                state: MockSyncEngineState()
              ),
              MockSyncEngine(
                database: sharedDatabase,
                parentSyncEngine: syncEngine,
                state: MockSyncEngineState()
              )
            )
          },
          userDatabase: UserDatabase(
            database: try DatabaseQueue(
              path: tempDirectory.appending(path: "user.sqlite").path()
            )
          ),
          logger: Logger(.disabled),
          delegate: nil,
          tables: []
        )
        try syncEngine.setUpSyncEngine()

        let startTask = Task {
          try await syncEngine.start()
        }
        defer {
          allowDefaultSyncEnginesToFinish.signal()
        }

        #expect(await waitForSemaphore(enteredDefaultSyncEngines, timeout: 30) == .success)

        let probeFinished = DispatchSemaphore(value: 0)
        let observedIsRunning = LockIsolated<Bool?>(nil)
        let observedHasEngines = LockIsolated<Bool?>(nil)
        DispatchQueue.global().async {
          let running = syncEngine.isRunning
          let hasEngines = syncEngine.syncEngines.withValue {
            $0.private != nil || $0.shared != nil
          }
          observedIsRunning.setValue(running)
          observedHasEngines.setValue(hasEngines)
          probeFinished.signal()
        }

        let probeResult = await waitForSemaphore(probeFinished, timeout: 2)
        allowDefaultSyncEnginesToFinish.signal()
        try await startTask.value

        #expect(probeResult == .success)
        #expect(observedIsRunning.value == false)
        #expect(observedHasEngines.value == false)
        #expect(syncEngine.isRunning == true)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test nonisolated func stopWhileStartingCancelsInFlightStart() async throws {
        let tempDirectory = try makeTemporaryDatabaseDirectory()
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let privateDatabase = MockCloudDatabase(databaseScope: .private)
        let sharedDatabase = MockCloudDatabase(databaseScope: .shared)
        let container = MockCloudContainer(
          containerIdentifier: "test.stopWhileStarting",
          privateCloudDatabase: privateDatabase,
          sharedCloudDatabase: sharedDatabase
        )
        let enteredDefaultSyncEngines = DispatchSemaphore(value: 0)
        let allowDefaultSyncEnginesToFinish = DispatchSemaphore(value: 0)
        let syncEngine = try SyncEngine(
          container: container,
          defaultZone: SyncEngine.defaultTestZone,
          defaultSyncEngines: { _, syncEngine in
            enteredDefaultSyncEngines.signal()
            _ = allowDefaultSyncEnginesToFinish.wait(timeout: .now() + 30)
            return (
              MockSyncEngine(
                database: privateDatabase,
                parentSyncEngine: syncEngine,
                state: MockSyncEngineState()
              ),
              MockSyncEngine(
                database: sharedDatabase,
                parentSyncEngine: syncEngine,
                state: MockSyncEngineState()
              )
            )
          },
          userDatabase: UserDatabase(
            database: try DatabaseQueue(
              path: tempDirectory.appending(path: "user.sqlite").path()
            )
          ),
          logger: Logger(.disabled),
          delegate: nil,
          tables: []
        )
        try syncEngine.setUpSyncEngine()

        let didMutateIsRunning = LockIsolated(false)
        withObservationTracking {
          _ = syncEngine.isRunning
        } onChange: {
          didMutateIsRunning.setValue(true)
        }

        let startTask = Task {
          try await syncEngine.start()
        }
        defer {
          allowDefaultSyncEnginesToFinish.signal()
        }

        #expect(await waitForSemaphore(enteredDefaultSyncEngines, timeout: 30) == .success)

        let stopFinished = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
          syncEngine.stop()
          stopFinished.signal()
        }

        let stopResult = await waitForSemaphore(stopFinished, timeout: 2)
        allowDefaultSyncEnginesToFinish.signal()
        try await startTask.value

        #expect(stopResult == .success)
        #expect(syncEngine.isRunning == false)
        #expect(syncEngine.syncEngines.withValue { $0.private == nil && $0.shared == nil })
        #expect(didMutateIsRunning.value == false)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test nonisolated func concurrentStartInvokesDefaultSyncEnginesOnce() async throws {
        let tempDirectory = try makeTemporaryDatabaseDirectory()
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let privateDatabase = MockCloudDatabase(databaseScope: .private)
        let sharedDatabase = MockCloudDatabase(databaseScope: .shared)
        let container = MockCloudContainer(
          containerIdentifier: "test.concurrentStart",
          privateCloudDatabase: privateDatabase,
          sharedCloudDatabase: sharedDatabase
        )
        let callCount = LockIsolated(0)
        let enteredDefaultSyncEngines = DispatchSemaphore(value: 0)
        let allowDefaultSyncEnginesToFinish = DispatchSemaphore(value: 0)
        let syncEngine = try SyncEngine(
          container: container,
          defaultZone: SyncEngine.defaultTestZone,
          defaultSyncEngines: { _, syncEngine in
            callCount.withValue { $0 += 1 }
            enteredDefaultSyncEngines.signal()
            _ = allowDefaultSyncEnginesToFinish.wait(timeout: .now() + 30)
            return (
              MockSyncEngine(
                database: privateDatabase,
                parentSyncEngine: syncEngine,
                state: MockSyncEngineState()
              ),
              MockSyncEngine(
                database: sharedDatabase,
                parentSyncEngine: syncEngine,
                state: MockSyncEngineState()
              )
            )
          },
          userDatabase: UserDatabase(
            database: try DatabaseQueue(
              path: tempDirectory.appending(path: "user.sqlite").path()
            )
          ),
          logger: Logger(.disabled),
          delegate: nil,
          tables: []
        )
        try syncEngine.setUpSyncEngine()

        let startTask1 = Task {
          try await syncEngine.start()
        }
        defer {
          allowDefaultSyncEnginesToFinish.signal()
        }

        #expect(await waitForSemaphore(enteredDefaultSyncEngines, timeout: 30) == .success)

        let secondStartReturnedEarly = LockIsolated(false)
        let secondStartObservedRunning = LockIsolated(false)
        let startTask2 = Task {
          try await syncEngine.start()
          secondStartObservedRunning.setValue(syncEngine.isRunning)
          if callCount.value == 1 && !syncEngine.isRunning {
            secondStartReturnedEarly.setValue(true)
          }
        }

        // Give startTask2 a chance to enter start() while startTask1 is still blocked.
        try await Task.sleep(for: .milliseconds(50))
        #expect(callCount.value == 1)

        allowDefaultSyncEnginesToFinish.signal()
        try await startTask1.value
        try await startTask2.value

        #expect(callCount.value == 1)
        #expect(secondStartReturnedEarly.value == false)
        #expect(secondStartObservedRunning.value == true)
        #expect(syncEngine.isRunning == true)
      }

      @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
      @Test nonisolated func startStopRestartTransitionsAndObservesIsRunning() async throws {
        let tempDirectory = try makeTemporaryDatabaseDirectory()
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let privateDatabase = MockCloudDatabase(databaseScope: .private)
        let sharedDatabase = MockCloudDatabase(databaseScope: .shared)
        let container = MockCloudContainer(
          containerIdentifier: "test.startStopRestart",
          privateCloudDatabase: privateDatabase,
          sharedCloudDatabase: sharedDatabase
        )
        let callCount = LockIsolated(0)
        let enteredDefaultSyncEngines = DispatchSemaphore(value: 0)
        let allowDefaultSyncEnginesToFinish = DispatchSemaphore(value: 0)
        let shouldGateFirstStart = LockIsolated(true)
        let syncEngine = try SyncEngine(
          container: container,
          defaultZone: SyncEngine.defaultTestZone,
          defaultSyncEngines: { _, syncEngine in
            callCount.withValue { $0 += 1 }
            if shouldGateFirstStart.value {
              enteredDefaultSyncEngines.signal()
              _ = allowDefaultSyncEnginesToFinish.wait(timeout: .now() + 30)
            }
            return (
              MockSyncEngine(
                database: privateDatabase,
                parentSyncEngine: syncEngine,
                state: MockSyncEngineState()
              ),
              MockSyncEngine(
                database: sharedDatabase,
                parentSyncEngine: syncEngine,
                state: MockSyncEngineState()
              )
            )
          },
          userDatabase: UserDatabase(
            database: try DatabaseQueue(
              path: tempDirectory.appending(path: "user.sqlite").path()
            )
          ),
          logger: Logger(.disabled),
          delegate: nil,
          tables: []
        )
        try syncEngine.setUpSyncEngine()
        #expect(syncEngine.isRunning == false)

        let startMutationFired = LockIsolated(false)
        withObservationTracking {
          _ = syncEngine.isRunning
        } onChange: {
          startMutationFired.setValue(true)
        }

        let startTask = Task {
          try await syncEngine.start()
        }
        defer {
          allowDefaultSyncEnginesToFinish.signal()
        }

        #expect(await waitForSemaphore(enteredDefaultSyncEngines, timeout: 30) == .success)
        #expect(startMutationFired.value == false)

        allowDefaultSyncEnginesToFinish.signal()
        try await startTask.value

        #expect(startMutationFired.value == true)
        #expect(syncEngine.isRunning == true)
        #expect(callCount.value == 1)

        let stopMutationFired = LockIsolated(false)
        withObservationTracking {
          _ = syncEngine.isRunning
        } onChange: {
          stopMutationFired.setValue(true)
        }
        syncEngine.stop()
        #expect(stopMutationFired.value == true)
        #expect(syncEngine.isRunning == false)

        shouldGateFirstStart.setValue(false)
        let restartMutationFired = LockIsolated(false)
        withObservationTracking {
          _ = syncEngine.isRunning
        } onChange: {
          restartMutationFired.setValue(true)
        }
        try await syncEngine.start()
        #expect(restartMutationFired.value == true)
        #expect(syncEngine.isRunning == true)
        #expect(callCount.value == 2)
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

  private func makeTemporaryDatabaseDirectory() throws -> URL {
    let directory = URL.temporaryDirectory.appending(
      path: "sqlite-data-sync-engine-tests-\(UUID().uuidString)",
      directoryHint: .isDirectory
    )
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  private func waitForSemaphore(
    _ semaphore: DispatchSemaphore,
    timeout: TimeInterval
  ) async -> DispatchTimeoutResult {
    await withCheckedContinuation { continuation in
      DispatchQueue.global().async {
        continuation.resume(returning: semaphore.wait(timeout: .now() + timeout))
      }
    }
  }
#endif
