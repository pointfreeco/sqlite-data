#if canImport(CompilationTesting)
  import CompilationTesting
  import Testing

  extension BaseCompilationTests {
    @Suite struct SectionBuilderCompilationTests {
      @Test func `fetchAll: 'if' without 'else'`() async {
        await assertCompilation {
          """
          @Table struct Reminder {
            let id: Int
            var category = ""
          }
          func sections(_ db: Database, isSectioned: Bool) throws {
            _ = try Reminder.all.fetchAll(
              db,
              sectionBy: {
                if isSectioned {
                  $0.category
                }
              }
            )
          }
          """
        } diagnostics: {
          """
          import SQLiteData

          @Table struct Reminder {
            let id: Int
            var category = ""
          }
          func sections(_ db: Database, isSectioned: Bool) throws {
            _ = try Reminder.all.fetchAll(
              db,
              sectionBy: {
                if isSectioned {
                               ˄
                               ╰─ error: 'buildOptional' is unavailable: Sectioning is required here. Add an 'else' branch.
                  $0.category
                }
                ˄
                ╰─ error: 'buildOptional' is unavailable: Sectioning is required here. Add an 'else' branch.
              }
            )
          }
          """
        }
      }

      @Test func `fetchAll: 'if' without 'else', optional key`() async {
        await assertCompilation {
          """
          @Table struct Reminder {
            let id: Int
            var priority: String?
          }
          func sections(_ db: Database, isSectioned: Bool) throws {
            _ = try Reminder.all.fetchAll(
              db,
              sectionBy: {
                if isSectioned {
                  $0.priority
                }
              }
            )
          }
          """
        } diagnostics: {
          """
          import SQLiteData

          @Table struct Reminder {
            let id: Int
            var priority: String?
          }
          func sections(_ db: Database, isSectioned: Bool) throws {
            _ = try Reminder.all.fetchAll(
              db,
              sectionBy: {
                if isSectioned {
                               ˄
                               ╰─ error: 'buildOptional' is unavailable: Sectioning is required here. Add an 'else' branch.
                  $0.priority
                }
                ˄
                ╰─ error: 'buildOptional' is unavailable: Sectioning is required here. Add an 'else' branch.
              }
            )
          }
          """
        }
      }

      @Test func `fetchAll: 'if' with 'else'`() async {
        await assertCompilation {
          """
          @Table struct Reminder {
            let id: Int
            var category = ""
            var title = ""
          }
          func sections(_ db: Database, byCategory: Bool) throws {
            _ = try Reminder.all.fetchAll(
              db,
              sectionBy: {
                if byCategory {
                  $0.category
                } else {
                  $0.title.desc()
                }
              }
            )
          }
          """
        } diagnostics: {
          ""
        }
      }

      @Test func `fetchAll: key optionality`() async {
        await assertCompilation {
          """
          @Table struct Reminder {
            let id: Int
            var category = ""
            var priority: String?
          }
          func sections(_ db: Database) throws {
            let byCategory = try Reminder.all.fetchAll(db, sectionBy: \\.category)
            let _: Never = byCategory.sectionNames
            let byPriority = try Reminder.all.fetchAll(db, sectionBy: { $0.priority.desc() })
            let _: Never = byPriority.sectionNames
          }
          """
        } diagnostics: {
          #"""
          import SQLiteData

          @Table struct Reminder {
            let id: Int
            var category = ""
            var priority: String?
          }
          func sections(_ db: Database) throws {
            let byCategory = try Reminder.all.fetchAll(db, sectionBy: \.category)
            let _: Never = byCategory.sectionNames
                                      ˄
                                      ╰─ error: cannot convert value of type '[String]' to specified type 'Never'
            let byPriority = try Reminder.all.fetchAll(db, sectionBy: { $0.priority.desc() })
            let _: Never = byPriority.sectionNames
                                      ˄
                                      ╰─ error: cannot convert value of type '[Optional<String>.QueryOutput]' (aka 'Array<Optional<String>>') to specified type 'Never'
          }
          """#
        }
      }

      @Test func `@FetchAll: 'if' without 'else'`() async {
        await assertCompilation {
          """
          @Table struct Reminder {
            let id: Int
            var category = ""
            var priority: String?
          }
          struct Model {
            @FetchAll var reminders: [Reminder]
            init(isSectioned: Bool) {
              _reminders = FetchAll(
                Reminder.all,
                sectionBy: {
                  if isSectioned {
                    $0.category
                  }
                }
              )
              _reminders = FetchAll(
                Reminder.all,
                sectionBy: {
                  if isSectioned {
                    $0.priority
                  }
                }
              )
            }
          }
          """
        } diagnostics: {
          ""
        }
      }

      @Test func `@FetchAll: non-string key`() async {
        await assertCompilation {
          """
          @Table struct Reminder {
            let id: Int
            var isCompleted = false
          }
          func sections() {
            @FetchAll(Reminder.all, sectionBy: \\.isCompleted) var reminders
          }
          """
        } diagnostics: {
          #"""
          import SQLiteData

          @Table struct Reminder {
            let id: Int
            var isCompleted = false
          }
          func sections() {
            @FetchAll(Reminder.all, sectionBy: \.isCompleted) var reminders
             ˄
             ╰─ error: initializer 'init(wrappedValue:_:sectionBy:database:)' requires the types 'Bool?' and 'String?' be equivalent
          }
          """#
        }
      }
    }
  }
#endif
