#if canImport(CompilationTesting)
  import CompilationTesting
  import Testing

  extension BaseCompilationTests {
    @Suite struct FetchCompilationTests {
      @Test func `@FetchOne: deprecated scheduler on '@Selection'`() async {
        await assertCompilation {
          """
          @Selection struct Row {
            let id: Int
          }
          func fetch(scheduler: some ValueObservationScheduler & Hashable) {
            @FetchOne(scheduler: scheduler) var optionalRow: Row?
            @FetchOne(scheduler: scheduler) var row = Row(id: 1)
          }
          """
        } diagnostics: {
          """
          import SQLiteData

          @Selection struct Row {
            let id: Int
          }
          func fetch(scheduler: some ValueObservationScheduler & Hashable) {
            @FetchOne(scheduler: scheduler) var optionalRow: Row?
             ˄
             ╰─ warning: 'init(wrappedValue:database:scheduler:)' is deprecated: Remove unused parameters: 'database', 'scheduler'. [#DeprecatedDeclaration]
            @FetchOne(scheduler: scheduler) var row = Row(id: 1)
             ˄
             ╰─ warning: 'init(wrappedValue:database:scheduler:)' is deprecated: '@Selection' type requires a query to be fetched; provide one or remove unused parameters: 'database', 'scheduler'. [#DeprecatedDeclaration]
          }
          """
        }
      }

      @Test func `@FetchOne: deprecated animation on '@Selection'`() async {
        await assertCompilation(imports: ["SwiftUI"]) {
          """
          @Selection struct Row {
            let id: Int
          }
          struct Model {
            @FetchOne(animation: .default) var optionalRow: Row?
            @FetchOne(animation: .default) var row = Row(id: 1)
          }
          """
        } diagnostics: {
          """
          import SQLiteData
          import SwiftUI

          @Selection struct Row {
            let id: Int
          }
          struct Model {
            @FetchOne(animation: .default) var optionalRow: Row?
             ˄
             ╰─ warning: 'init(wrappedValue:database:animation:)' is deprecated: Remove unused parameters: 'database', 'animation'. [#DeprecatedDeclaration]
            @FetchOne(animation: .default) var row = Row(id: 1)
             ˄
             ╰─ warning: 'init(wrappedValue:database:animation:)' is deprecated: '@Selection' type requires a query to be fetched; provide one or remove unused parameters: 'database', 'animation'. [#DeprecatedDeclaration]
          }
          """
        }
      }

      @Test func `@FetchAll: deprecated scheduler on '@Selection'`() async {
        await assertCompilation {
          """
          @Selection struct Row {
            let id: Int
          }
          func fetch(scheduler: some ValueObservationScheduler & Hashable) {
            @FetchAll(scheduler: scheduler) var rows: [Row]
          }
          """
        } diagnostics: {
          """
          import SQLiteData

          @Selection struct Row {
            let id: Int
          }
          func fetch(scheduler: some ValueObservationScheduler & Hashable) {
            @FetchAll(scheduler: scheduler) var rows: [Row]
             ˄
             ╰─ warning: 'init(wrappedValue:database:scheduler:)' is deprecated: '@Selection' type requires a query to be fetched; provide one or remove unused parameters: 'database', 'scheduler'. [#DeprecatedDeclaration]
          }
          """
        }
      }

      @Test func `@FetchAll: deprecated animation on '@Selection'`() async {
        await assertCompilation(imports: ["SwiftUI"]) {
          """
          @Selection struct Row {
            let id: Int
          }
          struct Model {
            @FetchAll(animation: .default) var rows: [Row]
          }
          """
        } diagnostics: {
          """
          import SQLiteData
          import SwiftUI

          @Selection struct Row {
            let id: Int
          }
          struct Model {
            @FetchAll(animation: .default) var rows: [Row]
             ˄
             ╰─ warning: 'init(wrappedValue:database:animation:)' is deprecated: '@Selection' type requires a query to be fetched; provide one or remove unused parameters: 'database', 'animation'. [#DeprecatedDeclaration]
          }
          """
        }
      }

      @Test func `'@Selection' without unused parameters`() async {
        await assertCompilation {
          """
          @Selection struct Row {
            let id: Int
          }
          struct Model {
            @FetchAll var rows: [Row]
            @FetchOne var optionalRow: Row?
            @FetchOne var row = Row(id: 1)
          }
          """
        } diagnostics: {
          ""
        }
      }

      @Test func `'@Table' with scheduler and animation`() async {
        await assertCompilation(imports: ["SwiftUI"]) {
          """
          @Table struct Reminder {
            let id: Int
          }
          struct Model {
            @FetchAll(animation: .default) var reminders: [Reminder]
            @FetchOne(animation: .default) var optionalReminder: Reminder? = nil
            @FetchOne(animation: .default) var reminder = Reminder(id: 1)
          }
          func fetch(scheduler: some ValueObservationScheduler & Hashable) {
            @FetchAll(scheduler: scheduler) var reminders: [Reminder]
            @FetchOne(scheduler: scheduler) var optionalReminder: Reminder? = nil
            @FetchOne(scheduler: scheduler) var reminder = Reminder(id: 1)
          }
          """
        } diagnostics: {
          ""
        }
      }

      @Test func `@FetchOne: optional '@Table' with parameters`() async {
        await assertCompilation(imports: ["SwiftUI"]) {
          """
          @Table struct Reminder {
            let id: Int
          }
          @Table struct Tag {
            var title = ""
          }
          func fetch(
            database: any DatabaseReader,
            scheduler: some ValueObservationScheduler & Hashable
          ) {
            @FetchOne var reminder: Reminder?
            @FetchOne(database: database) var reminderFromDatabase: Reminder?
            @FetchOne(scheduler: scheduler) var scheduledReminder: Reminder?
            @FetchOne(animation: .default) var animatedReminder: Reminder?
            @FetchOne var tag: Tag?
            @FetchOne(database: database) var tagFromDatabase: Tag?
            @FetchOne(scheduler: scheduler) var scheduledTag: Tag?
            @FetchOne(animation: .default) var animatedTag: Tag?
          }
          """
        } diagnostics: {
          ""
        }
      }

      @Test func `@FetchOne: delayed assignment`() async {
        await assertCompilation {
          """
          @Table struct Reminder {
            let id: Int
          }
          struct Model {
            @FetchOne var reminder: Reminder
            @FetchOne var optionalReminder: Reminder?
            init(database: any DatabaseReader) {
              _reminder = FetchOne(wrappedValue: Reminder(id: 1), database: database)
              _optionalReminder = FetchOne(database: database)
            }
          }
          """
        } diagnostics: {
          ""
        }
      }

      @Test func `@FetchAll: inferred values`() async {
        await assertCompilation {
          """
          @Table struct Reminder {
            let id: Int
            var title = ""
            var priority: Int?
          }
          func fetch() {
            @FetchAll(Reminder.all) var reminders
            let _: Never = reminders
            @FetchAll(Reminder.select(\\.title)) var titles
            let _: Never = titles
            @FetchAll(Reminder.select(\\.priority)) var priorities
            let _: Never = priorities
          }
          """
        } diagnostics: {
          #"""
          import SQLiteData

          @Table struct Reminder {
            let id: Int
            var title = ""
            var priority: Int?
          }
          func fetch() {
            @FetchAll(Reminder.all) var reminders
            let _: Never = reminders
                           ˄
                           ╰─ error: cannot convert value of type '[Reminder]' to specified type 'Never'
            @FetchAll(Reminder.select(\.title)) var titles
            let _: Never = titles
                           ˄
                           ╰─ error: cannot convert value of type '[String]' to specified type 'Never'
            @FetchAll(Reminder.select(\.priority)) var priorities
            let _: Never = priorities
                           ˄
                           ╰─ error: cannot convert value of type '[Optional<Int>.QueryOutput]' (aka 'Array<Optional<Int>>') to specified type 'Never'
          }
          """#
        }
      }

      @Test func `@FetchOne: inferred values`() async {
        await assertCompilation {
          """
          @Table struct Reminder {
            let id: Int
            var title = ""
            var priority: Int?
          }
          func fetch() {
            @FetchOne(Reminder.all) var reminder
            let _: Never = reminder
            @FetchOne(Reminder.select(\\.title)) var title
            let _: Never = title
            @FetchOne(Reminder.select(\\.priority)) var priority
            let _: Never = priority
            @FetchOne(Reminder.count()) var count = 0
            let _: Never = count
            @FetchOne(Reminder.count()) var optionalCount
            let _: Never = optionalCount
          }
          """
        } diagnostics: {
          #"""
          import SQLiteData

          @Table struct Reminder {
            let id: Int
            var title = ""
            var priority: Int?
          }
          func fetch() {
            @FetchOne(Reminder.all) var reminder
            let _: Never = reminder
                           ˄
                           ╰─ error: cannot convert value of type 'Reminder?' to specified type 'Never'
            @FetchOne(Reminder.select(\.title)) var title
            let _: Never = title
                           ˄
                           ╰─ error: cannot convert value of type 'String?' to specified type 'Never'
            @FetchOne(Reminder.select(\.priority)) var priority
            let _: Never = priority
                           ˄
                           ╰─ error: cannot convert value of type 'Optional<Int>.QueryOutput' (aka 'Optional<Int>') to specified type 'Never'
            @FetchOne(Reminder.count()) var count = 0
            let _: Never = count
                           ˄
                           ╰─ error: cannot convert value of type 'Int' to specified type 'Never'
            @FetchOne(Reminder.count()) var optionalCount
            let _: Never = optionalCount
                           ˄
                           ╰─ error: cannot convert value of type 'Int?' to specified type 'Never'
          }
          """#
        }
      }

      @Test func `@FetchOne: non-optional value requires default`() async {
        await assertCompilation {
          """
          @Table struct Reminder {
            let id: Int
          }
          struct Model {
            @FetchOne var optionalReminder: Reminder?
            @FetchOne var reminder: Reminder
            @FetchOne(Reminder.count()) var count: Int
          }
          """
        } diagnostics: {
          """
          import SQLiteData

          @Table struct Reminder {
            let id: Int
          }
          struct Model {
            @FetchOne var optionalReminder: Reminder?
            @FetchOne var reminder: Reminder
            @FetchOne(Reminder.count()) var count: Int
             ˄
             ╰─ error: initializer 'init(wrappedValue:_:database:)' requires the types 'Int' and 'Int?' be equivalent
          }
          """
        }
      }

      @Test func `non-table without query`() async {
        await assertCompilation {
          """
          struct Model {
            @FetchAll var titles: [String]
            @FetchOne var count = 0
          }
          """
        } diagnostics: {
          ""
        }
      }

      @Test func `@Fetch: requests`() async {
        await assertCompilation {
          """
          struct Request: FetchKeyRequest {
            func fetch(_ db: Database) throws -> [String] { [] }
          }
          struct Model {
            @Fetch var unfetched: [String] = []
            @Fetch(Request()) var fetched = [String]()
            @Fetch(Request()) var missingDefault
            @Fetch(Request()) var mismatched = 0
          }
          """
        } diagnostics: {
          """
          import SQLiteData

          struct Request: FetchKeyRequest {
            func fetch(_ db: Database) throws -> [String] { [] }
          }
          struct Model {
            @Fetch var unfetched: [String] = []
            @Fetch(Request()) var fetched = [String]()
            @Fetch(Request()) var missingDefault
                   ˄
                   ╰─ error: missing argument label 'wrappedValue:' in call
                   ╰─ fix-it: wrappedValue:
            @Fetch(Request()) var mismatched = 0
                                               ˄
                                               ╰─ error: cannot convert value of type 'Int' to expected argument type '[String]'
          }
          """
        }
      }
    }
  }
#endif
