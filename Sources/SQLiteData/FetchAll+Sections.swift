import ConcurrencyExtras
public import GRDB
import Sharing
public import StructuredQueriesCore

#if canImport(SwiftUI)
  public import SwiftUI
#endif

extension FetchAll {
  /// The results of the query, grouped into sections.
  ///
  /// This collection is populated when the property is initialized with a `sectionBy:` expression:
  ///
  /// ```swift
  /// @FetchAll(Reminder.order(by: \.title), sectionBy: \.category)
  /// var reminders
  ///
  /// var body: some View {
  ///   List {
  ///     ForEach($reminders.sections) { section in
  ///       Section(section.name) {
  ///         ForEach(section) { reminder in
  ///           Text(reminder.title)
  ///         }
  ///       }
  ///     }
  ///   }
  /// }
  /// ```
  ///
  /// See ``ResultsSectionCollection`` for more information.
  public var sections: ResultsSectionCollection<Element, String?> {
    guard sectioning.value != nil else {
      return ResultsSectionCollection(elements: sharedReader.wrappedValue, sectionName: nil)
    }
    return sectionedReader.wrappedValue
  }

  /// Initializes this property with a query that fetches every row from a table, grouping results
  /// into sections.
  ///
  /// Results are ordered by the given expression and grouped into a section for each of its
  /// distinct values. The expression is evaluated by the database, and its value, formatted as
  /// text, names each section. Access the sections from the projected value's ``sections``
  /// property.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default collection to associate with this property.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init(
    wrappedValue: [Element] = [],
    @_SectionBuilder<String?> sectionBy sectioning: (Element.TableColumns) -> _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil
  )
  where Element: StructuredQueriesCore.Table, Element.QueryOutput == Element {
    let statement: Select<(), Element, ()> = Element.all.asSelect()
    guard let sectioning = sectioning(Element.columns) else {
      self.init(wrappedValue: wrappedValue, statement, database: database)
      return
    }
    self.init(
      wrappedValue: wrappedValue,
      statement: statement,
      sectionBy: sectioning,
      database: database,
      scheduler: nil
    )
  }

  /// Initializes this property with a query associated with the wrapped value, grouping results
  /// into sections.
  ///
  /// Results are ordered by the given expression and grouped into a section for each of its
  /// distinct values:
  ///
  /// ```swift
  /// @FetchAll(Reminder.order(by: \.title), sectionBy: \.category)
  /// var reminders
  /// ```
  ///
  /// The expression is prepended to the query's `ORDER BY` clause so that sections are ordered by
  /// the expression, and elements within a section follow the query's order. Sections are ordered
  /// ascending by default, and the expression can be ordered explicitly to control the direction
  /// and `NULL` ordering of sections:
  ///
  /// ```swift
  /// @FetchAll(Reminder.order(by: \.title), sectionBy: { $0.category.desc() })
  /// var reminders
  /// ```
  ///
  /// The expression is evaluated by the database, and its value, formatted as text, names each
  /// section. Access the sections from the projected value's ``sections`` property.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default collection to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init<S: SelectStatement>(
    wrappedValue: [Element] = [],
    _ statement: S,
    @_SectionBuilder<String?> sectionBy sectioning: (S.From.TableColumns) -> _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil
  )
  where
    Element == S.From.QueryOutput,
    S.QueryValue == (),
    S.From.QueryOutput: Sendable,
    S.Joins == ()
  {
    let statement: Select<(), S.From, ()> = statement.asSelect()
    guard let sectioning = sectioning(S.From.columns) else {
      self.init(wrappedValue: wrappedValue, statement, database: database)
      return
    }
    self.init(
      wrappedValue: wrappedValue,
      statement: statement,
      sectionBy: sectioning,
      database: database,
      scheduler: nil
    )
  }

  /// Initializes this property with a query that fetches every row from a table, grouping results
  /// into sections.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default collection to associate with this property.
  ///   - sectionKeyPath: A key path to a string column to group results by.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init(
    wrappedValue: [Element] = [],
    sectionBy sectionKeyPath: KeyPath<
      Element.TableColumns, some QueryExpression<some _OptionalPromotable<String?>>
    >,
    database: (any DatabaseReader)? = nil
  )
  where Element: StructuredQueriesCore.Table, Element.QueryOutput == Element {
    self.init(
      wrappedValue: wrappedValue,
      sectionBy: { $0[keyPath: sectionKeyPath] },
      database: database
    )
  }

  /// Initializes this property with a query associated with the wrapped value, grouping results
  /// into sections.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default collection to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - sectionKeyPath: A key path to a string column to group results by.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init<S: SelectStatement>(
    wrappedValue: [Element] = [],
    _ statement: S,
    sectionBy sectionKeyPath: KeyPath<
      S.From.TableColumns, some QueryExpression<some _OptionalPromotable<String?>>
    >,
    database: (any DatabaseReader)? = nil
  )
  where
    Element == S.From.QueryOutput,
    S.QueryValue == (),
    S.From.QueryOutput: Sendable,
    S.Joins == ()
  {
    self.init(
      wrappedValue: wrappedValue,
      statement,
      sectionBy: { $0[keyPath: sectionKeyPath] },
      database: database
    )
  }

  /// Initializes this property with a query associated with the wrapped value, grouping results
  /// into sections.
  ///
  /// The query can select custom values and join other tables. The sectioning closure is handed
  /// the columns of every table in the query.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default collection to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init<
    V: QueryRepresentable,
    From: StructuredQueriesCore.Table
  >(
    wrappedValue: [Element] = [],
    _ statement: Select<V, From, ()>,
    @_SectionBuilder<String?> sectionBy sectioning: (From.TableColumns) -> _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil
  )
  where
    Element == V.QueryOutput,
    V.QueryOutput: Sendable
  {
    guard let sectioning = sectioning(From.columns) else {
      self.init(wrappedValue: wrappedValue, statement, database: database)
      return
    }
    self.init(
      wrappedValue: wrappedValue,
      request: FetchAllSectionedStatementValueRequest(statement: statement, sectionBy: sectioning),
      sectionBy: sectioning,
      database: database,
      scheduler: nil
    )
  }

  /// Initializes this property with a query associated with the wrapped value, grouping results
  /// into sections.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default collection to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  @_documentation(visibility: private)
  public init<
    V: QueryRepresentable,
    From: StructuredQueriesCore.Table,
    J: StructuredQueriesCore.Table
  >(
    wrappedValue: [Element] = [],
    _ statement: Select<V, From, J>,
    @_SectionBuilder<String?> sectionBy sectioning: (From.TableColumns, J.TableColumns) ->
      _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil
  )
  where
    Element == V.QueryOutput,
    V.QueryOutput: Sendable
  {
    guard let sectioning = sectioning(From.columns, J.columns) else {
      self.init(wrappedValue: wrappedValue, statement, database: database)
      return
    }
    self.init(
      wrappedValue: wrappedValue,
      request: FetchAllSectionedStatementValueRequest(statement: statement, sectionBy: sectioning),
      sectionBy: sectioning,
      database: database,
      scheduler: nil
    )
  }

  /// Initializes this property with a query associated with the wrapped value, grouping results
  /// into sections.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default collection to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  @_documentation(visibility: private)
  public init<
    V: QueryRepresentable,
    From: StructuredQueriesCore.Table,
    J1: StructuredQueriesCore.Table,
    each J2: StructuredQueriesCore.Table
  >(
    wrappedValue: [Element] = [],
    _ statement: Select<V, From, (J1, repeat each J2)>,
    @_SectionBuilder<String?> sectionBy sectioning: (
      From.TableColumns, J1.TableColumns, repeat (each J2).TableColumns
    ) -> _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil
  )
  where
    Element == V.QueryOutput,
    V.QueryOutput: Sendable
  {
    guard let sectioning = sectioning(From.columns, J1.columns, repeat (each J2).columns) else {
      self.init(wrappedValue: wrappedValue, statement, database: database)
      return
    }
    self.init(
      wrappedValue: wrappedValue,
      request: FetchAllSectionedStatementValueRequest(statement: statement, sectionBy: sectioning),
      sectionBy: sectioning,
      database: database,
      scheduler: nil
    )
  }

  /// Replaces the wrapped value with data from the given query, grouping results into sections.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<S: SelectStatement>(
    _ statement: S,
    @_SectionBuilder<String?> sectionBy sectioning: (S.From.TableColumns) -> _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil
  ) async throws -> FetchSubscription
  where
    Element == S.From.QueryOutput,
    S.QueryValue == (),
    S.From.QueryOutput: Sendable,
    S.Joins == ()
  {
    let statement: Select<(), S.From, ()> = statement.asSelect()
    return try await loadSections(
      statement: statement,
      sectionBy: sectioning(S.From.columns),
      database: database,
      scheduler: nil
    )
  }

  /// Replaces the wrapped value with data from the given query, grouping results into sections.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - sectionKeyPath: A key path to a string column to group results by.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<S: SelectStatement>(
    _ statement: S,
    sectionBy sectionKeyPath: KeyPath<
      S.From.TableColumns, some QueryExpression<some _OptionalPromotable<String?>>
    >,
    database: (any DatabaseReader)? = nil
  ) async throws -> FetchSubscription
  where
    Element == S.From.QueryOutput,
    S.QueryValue == (),
    S.From.QueryOutput: Sendable,
    S.Joins == ()
  {
    try await load(
      statement,
      sectionBy: { $0[keyPath: sectionKeyPath] },
      database: database
    )
  }

  /// Replaces the wrapped value with data from the given query, grouping results into sections.
  ///
  /// The query can select custom values and join other tables. The sectioning closure is handed
  /// the columns of every table in the query.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<
    V: QueryRepresentable,
    From: StructuredQueriesCore.Table
  >(
    _ statement: Select<V, From, ()>,
    @_SectionBuilder<String?> sectionBy sectioning: (From.TableColumns) -> _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil
  ) async throws -> FetchSubscription
  where
    Element == V.QueryOutput,
    V.QueryOutput: Sendable
  {
    guard let sectioning = sectioning(From.columns) else {
      return try await load(statement, database: database)
    }
    return try await loadSections(
      request: FetchAllSectionedStatementValueRequest(statement: statement, sectionBy: sectioning),
      sectionBy: sectioning,
      database: database,
      scheduler: nil
    )
  }

  /// Replaces the wrapped value with data from the given query, grouping results into sections.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  /// - Returns: A subscription associated with the observation.
  @_documentation(visibility: private)
  @discardableResult
  public func load<
    V: QueryRepresentable,
    From: StructuredQueriesCore.Table,
    J: StructuredQueriesCore.Table
  >(
    _ statement: Select<V, From, J>,
    @_SectionBuilder<String?> sectionBy sectioning: (From.TableColumns, J.TableColumns) ->
      _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil
  ) async throws -> FetchSubscription
  where
    Element == V.QueryOutput,
    V.QueryOutput: Sendable
  {
    guard let sectioning = sectioning(From.columns, J.columns) else {
      return try await load(statement, database: database)
    }
    return try await loadSections(
      request: FetchAllSectionedStatementValueRequest(statement: statement, sectionBy: sectioning),
      sectionBy: sectioning,
      database: database,
      scheduler: nil
    )
  }

  /// Replaces the wrapped value with data from the given query, grouping results into sections.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  /// - Returns: A subscription associated with the observation.
  @_documentation(visibility: private)
  @discardableResult
  public func load<
    V: QueryRepresentable,
    From: StructuredQueriesCore.Table,
    J1: StructuredQueriesCore.Table,
    each J2: StructuredQueriesCore.Table
  >(
    _ statement: Select<V, From, (J1, repeat each J2)>,
    @_SectionBuilder<String?> sectionBy sectioning: (
      From.TableColumns, J1.TableColumns, repeat (each J2).TableColumns
    ) -> _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil
  ) async throws -> FetchSubscription
  where
    Element == V.QueryOutput,
    V.QueryOutput: Sendable
  {
    guard let sectioning = sectioning(From.columns, J1.columns, repeat (each J2).columns) else {
      return try await load(statement, database: database)
    }
    return try await loadSections(
      request: FetchAllSectionedStatementValueRequest(statement: statement, sectionBy: sectioning),
      sectionBy: sectioning,
      database: database,
      scheduler: nil
    )
  }

  fileprivate init<From: StructuredQueriesCore.Table>(
    wrappedValue: [Element],
    statement: Select<(), From, ()>,
    sectionBy: _Sectioning<String?>,
    database: (any DatabaseReader)?,
    scheduler: (any ValueObservationScheduler & Hashable)?
  )
  where
    Element == From.QueryOutput,
    From.QueryOutput: Sendable
  {
    self.init(
      wrappedValue: wrappedValue,
      request: FetchAllSectionedStatementValueRequest(statement: statement, sectionBy: sectionBy),
      sectionBy: sectionBy,
      database: database,
      scheduler: scheduler
    )
  }

  fileprivate init<Value: QueryRepresentable>(
    wrappedValue: [Element],
    request: FetchAllSectionedStatementValueRequest<Value, String?>,
    sectionBy: _Sectioning<String?>,
    database: (any DatabaseReader)?,
    scheduler: (any ValueObservationScheduler & Hashable)?
  )
  where
    Element == Value.QueryOutput,
    Value.QueryOutput: Sendable
  {
    let sectionedReader = SharedReader(
      wrappedValue: ResultsSectionCollection(elements: wrappedValue, sectionName: nil),
      FetchKey(
        request: request,
        database: database,
        scheduler: scheduler
      )
    )
    sharedReader = sectionedReader.elements
    self.sectionedReader.projectedValue = sectionedReader.projectedValue
    sectioning.setValue(sectionBy)
    setFetchKeyID(for: request, database: database, scheduler: scheduler)
  }

  func loadSections<From: StructuredQueriesCore.Table>(
    statement: Select<(), From, ()>,
    sectionBy sectioning: _Sectioning<String?>?,
    database: (any DatabaseReader)?,
    scheduler: (any ValueObservationScheduler & Hashable)?
  ) async throws -> FetchSubscription
  where
    Element == From.QueryOutput,
    From.QueryOutput: Sendable
  {
    guard let sectioning else {
      removeSections()
      let statement: Select<From, From, ()> = statement.selectStar()
      return try await withSubscription {
        try await sharedReader.load(
          FetchKey(
            request: FetchAllStatementValueRequest(statement: statement),
            database: database,
            scheduler: scheduler
          )
        )
      }
    }
    return try await loadSections(
      request: FetchAllSectionedStatementValueRequest(statement: statement, sectionBy: sectioning),
      sectionBy: sectioning,
      database: database,
      scheduler: scheduler
    )
  }

  private func loadSections<Value: QueryRepresentable>(
    request: FetchAllSectionedStatementValueRequest<Value, String?>,
    sectionBy sectioning: _Sectioning<String?>,
    database: (any DatabaseReader)?,
    scheduler: (any ValueObservationScheduler & Hashable)?
  ) async throws -> FetchSubscription
  where
    Element == Value.QueryOutput,
    Value.QueryOutput: Sendable
  {
    self.sectioning.setValue(sectioning)
    defer {
      sharedReader.projectedValue = sectionedReader.elements.projectedValue
    }
    return try await withSubscription {
      try await sectionedReader.load(
        FetchKey(
          request: request,
          database: database,
          scheduler: scheduler
        )
      )
    }
  }
}

extension FetchAll {
  /// Initializes this property with a query that fetches every row from a table, grouping results
  /// into sections.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default collection to associate with this property.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init(
    wrappedValue: [Element] = [],
    @_SectionBuilder<String?> sectionBy sectioning: (Element.TableColumns) -> _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where Element: StructuredQueriesCore.Table, Element.QueryOutput == Element {
    let statement: Select<(), Element, ()> = Element.all.asSelect()
    guard let sectioning = sectioning(Element.columns) else {
      self.init(wrappedValue: wrappedValue, statement, database: database, scheduler: scheduler)
      return
    }
    self.init(
      wrappedValue: wrappedValue,
      statement: statement,
      sectionBy: sectioning,
      database: database,
      scheduler: scheduler
    )
  }

  /// Initializes this property with a query associated with the wrapped value, grouping results
  /// into sections.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default collection to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init<S: SelectStatement>(
    wrappedValue: [Element] = [],
    _ statement: S,
    @_SectionBuilder<String?> sectionBy sectioning: (S.From.TableColumns) -> _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Element == S.From.QueryOutput,
    S.QueryValue == (),
    S.From.QueryOutput: Sendable,
    S.Joins == ()
  {
    let statement: Select<(), S.From, ()> = statement.asSelect()
    guard let sectioning = sectioning(S.From.columns) else {
      self.init(wrappedValue: wrappedValue, statement, database: database, scheduler: scheduler)
      return
    }
    self.init(
      wrappedValue: wrappedValue,
      statement: statement,
      sectionBy: sectioning,
      database: database,
      scheduler: scheduler
    )
  }

  /// Initializes this property with a query that fetches every row from a table, grouping results
  /// into sections.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default collection to associate with this property.
  ///   - sectionKeyPath: A key path to a string column to group results by.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init(
    wrappedValue: [Element] = [],
    sectionBy sectionKeyPath: KeyPath<
      Element.TableColumns, some QueryExpression<some _OptionalPromotable<String?>>
    >,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where Element: StructuredQueriesCore.Table, Element.QueryOutput == Element {
    self.init(
      wrappedValue: wrappedValue,
      sectionBy: { $0[keyPath: sectionKeyPath] },
      database: database,
      scheduler: scheduler
    )
  }

  /// Initializes this property with a query associated with the wrapped value, grouping results
  /// into sections.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default collection to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - sectionKeyPath: A key path to a string column to group results by.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init<S: SelectStatement>(
    wrappedValue: [Element] = [],
    _ statement: S,
    sectionBy sectionKeyPath: KeyPath<
      S.From.TableColumns, some QueryExpression<some _OptionalPromotable<String?>>
    >,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Element == S.From.QueryOutput,
    S.QueryValue == (),
    S.From.QueryOutput: Sendable,
    S.Joins == ()
  {
    self.init(
      wrappedValue: wrappedValue,
      statement,
      sectionBy: { $0[keyPath: sectionKeyPath] },
      database: database,
      scheduler: scheduler
    )
  }

  /// Initializes this property with a query associated with the wrapped value, grouping results
  /// into sections.
  ///
  /// The query can select custom values and join other tables. The sectioning closure is handed
  /// the columns of every table in the query.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default collection to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init<
    V: QueryRepresentable,
    From: StructuredQueriesCore.Table
  >(
    wrappedValue: [Element] = [],
    _ statement: Select<V, From, ()>,
    @_SectionBuilder<String?> sectionBy sectioning: (From.TableColumns) -> _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Element == V.QueryOutput,
    V.QueryOutput: Sendable
  {
    guard let sectioning = sectioning(From.columns) else {
      self.init(wrappedValue: wrappedValue, statement, database: database, scheduler: scheduler)
      return
    }
    self.init(
      wrappedValue: wrappedValue,
      request: FetchAllSectionedStatementValueRequest(statement: statement, sectionBy: sectioning),
      sectionBy: sectioning,
      database: database,
      scheduler: scheduler
    )
  }

  /// Initializes this property with a query associated with the wrapped value, grouping results
  /// into sections.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default collection to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  @_documentation(visibility: private)
  public init<
    V: QueryRepresentable,
    From: StructuredQueriesCore.Table,
    J: StructuredQueriesCore.Table
  >(
    wrappedValue: [Element] = [],
    _ statement: Select<V, From, J>,
    @_SectionBuilder<String?> sectionBy sectioning: (From.TableColumns, J.TableColumns) ->
      _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Element == V.QueryOutput,
    V.QueryOutput: Sendable
  {
    guard let sectioning = sectioning(From.columns, J.columns) else {
      self.init(wrappedValue: wrappedValue, statement, database: database, scheduler: scheduler)
      return
    }
    self.init(
      wrappedValue: wrappedValue,
      request: FetchAllSectionedStatementValueRequest(statement: statement, sectionBy: sectioning),
      sectionBy: sectioning,
      database: database,
      scheduler: scheduler
    )
  }

  /// Initializes this property with a query associated with the wrapped value, grouping results
  /// into sections.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default collection to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  @_documentation(visibility: private)
  public init<
    V: QueryRepresentable,
    From: StructuredQueriesCore.Table,
    J1: StructuredQueriesCore.Table,
    each J2: StructuredQueriesCore.Table
  >(
    wrappedValue: [Element] = [],
    _ statement: Select<V, From, (J1, repeat each J2)>,
    @_SectionBuilder<String?> sectionBy sectioning: (
      From.TableColumns, J1.TableColumns, repeat (each J2).TableColumns
    ) -> _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Element == V.QueryOutput,
    V.QueryOutput: Sendable
  {
    guard let sectioning = sectioning(From.columns, J1.columns, repeat (each J2).columns) else {
      self.init(wrappedValue: wrappedValue, statement, database: database, scheduler: scheduler)
      return
    }
    self.init(
      wrappedValue: wrappedValue,
      request: FetchAllSectionedStatementValueRequest(statement: statement, sectionBy: sectioning),
      sectionBy: sectioning,
      database: database,
      scheduler: scheduler
    )
  }

  /// Replaces the wrapped value with data from the given query, grouping results into sections.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<S: SelectStatement>(
    _ statement: S,
    @_SectionBuilder<String?> sectionBy sectioning: (S.From.TableColumns) -> _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  ) async throws -> FetchSubscription
  where
    Element == S.From.QueryOutput,
    S.QueryValue == (),
    S.From.QueryOutput: Sendable,
    S.Joins == ()
  {
    let statement: Select<(), S.From, ()> = statement.asSelect()
    return try await loadSections(
      statement: statement,
      sectionBy: sectioning(S.From.columns),
      database: database,
      scheduler: scheduler
    )
  }

  /// Replaces the wrapped value with data from the given query, grouping results into sections.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - sectionKeyPath: A key path to a string column to group results by.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<S: SelectStatement>(
    _ statement: S,
    sectionBy sectionKeyPath: KeyPath<
      S.From.TableColumns, some QueryExpression<some _OptionalPromotable<String?>>
    >,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  ) async throws -> FetchSubscription
  where
    Element == S.From.QueryOutput,
    S.QueryValue == (),
    S.From.QueryOutput: Sendable,
    S.Joins == ()
  {
    try await load(
      statement,
      sectionBy: { $0[keyPath: sectionKeyPath] },
      database: database,
      scheduler: scheduler
    )
  }

  /// Replaces the wrapped value with data from the given query, grouping results into sections.
  ///
  /// The query can select custom values and join other tables. The sectioning closure is handed
  /// the columns of every table in the query.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<
    V: QueryRepresentable,
    From: StructuredQueriesCore.Table
  >(
    _ statement: Select<V, From, ()>,
    @_SectionBuilder<String?> sectionBy sectioning: (From.TableColumns) -> _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  ) async throws -> FetchSubscription
  where
    Element == V.QueryOutput,
    V.QueryOutput: Sendable
  {
    guard let sectioning = sectioning(From.columns) else {
      return try await load(statement, database: database, scheduler: scheduler)
    }
    return try await loadSections(
      request: FetchAllSectionedStatementValueRequest(statement: statement, sectionBy: sectioning),
      sectionBy: sectioning,
      database: database,
      scheduler: scheduler
    )
  }

  /// Replaces the wrapped value with data from the given query, grouping results into sections.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  /// - Returns: A subscription associated with the observation.
  @_documentation(visibility: private)
  @discardableResult
  public func load<
    V: QueryRepresentable,
    From: StructuredQueriesCore.Table,
    J: StructuredQueriesCore.Table
  >(
    _ statement: Select<V, From, J>,
    @_SectionBuilder<String?> sectionBy sectioning: (From.TableColumns, J.TableColumns) ->
      _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  ) async throws -> FetchSubscription
  where
    Element == V.QueryOutput,
    V.QueryOutput: Sendable
  {
    guard let sectioning = sectioning(From.columns, J.columns) else {
      return try await load(statement, database: database, scheduler: scheduler)
    }
    return try await loadSections(
      request: FetchAllSectionedStatementValueRequest(statement: statement, sectionBy: sectioning),
      sectionBy: sectioning,
      database: database,
      scheduler: scheduler
    )
  }

  /// Replaces the wrapped value with data from the given query, grouping results into sections.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
  ///     results by, or `nil` for no grouping.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  /// - Returns: A subscription associated with the observation.
  @_documentation(visibility: private)
  @discardableResult
  public func load<
    V: QueryRepresentable,
    From: StructuredQueriesCore.Table,
    J1: StructuredQueriesCore.Table,
    each J2: StructuredQueriesCore.Table
  >(
    _ statement: Select<V, From, (J1, repeat each J2)>,
    @_SectionBuilder<String?> sectionBy sectioning: (
      From.TableColumns, J1.TableColumns, repeat (each J2).TableColumns
    ) -> _Sectioning<String?>?,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  ) async throws -> FetchSubscription
  where
    Element == V.QueryOutput,
    V.QueryOutput: Sendable
  {
    guard let sectioning = sectioning(From.columns, J1.columns, repeat (each J2).columns) else {
      return try await load(statement, database: database, scheduler: scheduler)
    }
    return try await loadSections(
      request: FetchAllSectionedStatementValueRequest(statement: statement, sectionBy: sectioning),
      sectionBy: sectioning,
      database: database,
      scheduler: scheduler
    )
  }
}

#if canImport(SwiftUI)
  extension FetchAll {
    /// Initializes this property with a query that fetches every row from a table, grouping
    /// results into sections.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default collection to associate with this property.
    ///   - sectioning: A closure that returns a string expression, or an ordering of one, to
    ///     group results by, or `nil` for no grouping.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init(
      wrappedValue: [Element] = [],
      @_SectionBuilder<String?> sectionBy sectioning: (Element.TableColumns) -> _Sectioning<
        String?
      >?,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where Element: StructuredQueriesCore.Table, Element.QueryOutput == Element {
      self.init(
        wrappedValue: wrappedValue,
        sectionBy: sectioning,
        database: database,
        scheduler: .animation(animation)
      )
    }

    /// Initializes this property with a query associated with the wrapped value, grouping results
    /// into sections.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default collection to associate with this property.
    ///   - statement: A query associated with the wrapped value.
    ///   - sectioning: A closure that returns a string expression, or an ordering of one, to
    ///     group results by, or `nil` for no grouping.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init<S: SelectStatement>(
      wrappedValue: [Element] = [],
      _ statement: S,
      @_SectionBuilder<String?> sectionBy sectioning: (S.From.TableColumns) -> _Sectioning<
        String?
      >?,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Element == S.From.QueryOutput,
      S.QueryValue == (),
      S.From.QueryOutput: Sendable,
      S.Joins == ()
    {
      self.init(
        wrappedValue: wrappedValue,
        statement,
        sectionBy: sectioning,
        database: database,
        scheduler: .animation(animation)
      )
    }

    /// Initializes this property with a query that fetches every row from a table, grouping
    /// results into sections.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default collection to associate with this property.
    ///   - sectionKeyPath: A key path to a string column to group results by.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init(
      wrappedValue: [Element] = [],
      sectionBy sectionKeyPath: KeyPath<
        Element.TableColumns, some QueryExpression<some _OptionalPromotable<String?>>
      >,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where Element: StructuredQueriesCore.Table, Element.QueryOutput == Element {
      self.init(
        wrappedValue: wrappedValue,
        sectionBy: { $0[keyPath: sectionKeyPath] },
        database: database,
        animation: animation
      )
    }

    /// Initializes this property with a query associated with the wrapped value, grouping results
    /// into sections.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default collection to associate with this property.
    ///   - statement: A query associated with the wrapped value.
    ///   - sectionKeyPath: A key path to a string column to group results by.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init<S: SelectStatement>(
      wrappedValue: [Element] = [],
      _ statement: S,
      sectionBy sectionKeyPath: KeyPath<
        S.From.TableColumns, some QueryExpression<some _OptionalPromotable<String?>>
      >,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Element == S.From.QueryOutput,
      S.QueryValue == (),
      S.From.QueryOutput: Sendable,
      S.Joins == ()
    {
      self.init(
        wrappedValue: wrappedValue,
        statement,
        sectionBy: { $0[keyPath: sectionKeyPath] },
        database: database,
        animation: animation
      )
    }

    /// Initializes this property with a query associated with the wrapped value, grouping results
    /// into sections.
    ///
    /// The query can select custom values and join other tables. The sectioning closure is handed
    /// the columns of every table in the query.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default collection to associate with this property.
    ///   - statement: A query associated with the wrapped value.
    ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
    ///     results by, or `nil` for no grouping.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init<
      V: QueryRepresentable,
      From: StructuredQueriesCore.Table
    >(
      wrappedValue: [Element] = [],
      _ statement: Select<V, From, ()>,
      @_SectionBuilder<String?> sectionBy sectioning: (From.TableColumns) -> _Sectioning<String?>?,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Element == V.QueryOutput,
      V.QueryOutput: Sendable
    {
      self.init(
        wrappedValue: wrappedValue,
        statement,
        sectionBy: sectioning,
        database: database,
        scheduler: .animation(animation)
      )
    }

    /// Initializes this property with a query associated with the wrapped value, grouping results
    /// into sections.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default collection to associate with this property.
    ///   - statement: A query associated with the wrapped value.
    ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
    ///     results by, or `nil` for no grouping.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @_documentation(visibility: private)
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init<
      V: QueryRepresentable,
      From: StructuredQueriesCore.Table,
      J: StructuredQueriesCore.Table
    >(
      wrappedValue: [Element] = [],
      _ statement: Select<V, From, J>,
      @_SectionBuilder<String?> sectionBy sectioning: (From.TableColumns, J.TableColumns) ->
        _Sectioning<String?>?,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Element == V.QueryOutput,
      V.QueryOutput: Sendable
    {
      self.init(
        wrappedValue: wrappedValue,
        statement,
        sectionBy: sectioning,
        database: database,
        scheduler: .animation(animation)
      )
    }

    /// Initializes this property with a query associated with the wrapped value, grouping results
    /// into sections.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default collection to associate with this property.
    ///   - statement: A query associated with the wrapped value.
    ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
    ///     results by, or `nil` for no grouping.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @_documentation(visibility: private)
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init<
      V: QueryRepresentable,
      From: StructuredQueriesCore.Table,
      J1: StructuredQueriesCore.Table,
      each J2: StructuredQueriesCore.Table
    >(
      wrappedValue: [Element] = [],
      _ statement: Select<V, From, (J1, repeat each J2)>,
      @_SectionBuilder<String?> sectionBy sectioning: (
        From.TableColumns, J1.TableColumns, repeat (each J2).TableColumns
      ) -> _Sectioning<String?>?,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Element == V.QueryOutput,
      V.QueryOutput: Sendable
    {
      self.init(
        wrappedValue: wrappedValue,
        statement,
        sectionBy: sectioning,
        database: database,
        scheduler: .animation(animation)
      )
    }

    /// Replaces the wrapped value with data from the given query, grouping results into sections.
    ///
    /// - Parameters:
    ///   - statement: A query associated with the wrapped value.
    ///   - sectioning: A closure that returns a string expression, or an ordering of one, to
    ///     group results by, or `nil` for no grouping.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    /// - Returns: A subscription associated with the observation.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    @discardableResult
    public func load<S: SelectStatement>(
      _ statement: S,
      @_SectionBuilder<String?> sectionBy sectioning: (S.From.TableColumns) -> _Sectioning<
        String?
      >?,
      database: (any DatabaseReader)? = nil,
      animation: Animation?
    ) async throws -> FetchSubscription
    where
      Element == S.From.QueryOutput,
      S.QueryValue == (),
      S.From.QueryOutput: Sendable,
      S.Joins == ()
    {
      try await load(
        statement,
        sectionBy: sectioning,
        database: database,
        scheduler: .animation(animation)
      )
    }

    /// Replaces the wrapped value with data from the given query, grouping results into sections.
    ///
    /// - Parameters:
    ///   - statement: A query associated with the wrapped value.
    ///   - sectionKeyPath: A key path to a string column to group results by.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    /// - Returns: A subscription associated with the observation.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    @discardableResult
    public func load<S: SelectStatement>(
      _ statement: S,
      sectionBy sectionKeyPath: KeyPath<
        S.From.TableColumns, some QueryExpression<some _OptionalPromotable<String?>>
      >,
      database: (any DatabaseReader)? = nil,
      animation: Animation?
    ) async throws -> FetchSubscription
    where
      Element == S.From.QueryOutput,
      S.QueryValue == (),
      S.From.QueryOutput: Sendable,
      S.Joins == ()
    {
      try await load(
        statement,
        sectionBy: { $0[keyPath: sectionKeyPath] },
        database: database,
        animation: animation
      )
    }

    /// Replaces the wrapped value with data from the given query, grouping results into sections.
    ///
    /// The query can select custom values and join other tables. The sectioning closure is handed
    /// the columns of every table in the query.
    ///
    /// - Parameters:
    ///   - statement: A query associated with the wrapped value.
    ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
    ///     results by, or `nil` for no grouping.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    /// - Returns: A subscription associated with the observation.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    @discardableResult
    public func load<
      V: QueryRepresentable,
      From: StructuredQueriesCore.Table
    >(
      _ statement: Select<V, From, ()>,
      @_SectionBuilder<String?> sectionBy sectioning: (From.TableColumns) -> _Sectioning<String?>?,
      database: (any DatabaseReader)? = nil,
      animation: Animation?
    ) async throws -> FetchSubscription
    where
      Element == V.QueryOutput,
      V.QueryOutput: Sendable
    {
      try await load(
        statement,
        sectionBy: sectioning,
        database: database,
        scheduler: .animation(animation)
      )
    }

    /// Replaces the wrapped value with data from the given query, grouping results into sections.
    ///
    /// - Parameters:
    ///   - statement: A query associated with the wrapped value.
    ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
    ///     results by, or `nil` for no grouping.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    /// - Returns: A subscription associated with the observation.
    @_documentation(visibility: private)
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    @discardableResult
    public func load<
      V: QueryRepresentable,
      From: StructuredQueriesCore.Table,
      J: StructuredQueriesCore.Table
    >(
      _ statement: Select<V, From, J>,
      @_SectionBuilder<String?> sectionBy sectioning: (From.TableColumns, J.TableColumns) ->
        _Sectioning<String?>?,
      database: (any DatabaseReader)? = nil,
      animation: Animation?
    ) async throws -> FetchSubscription
    where
      Element == V.QueryOutput,
      V.QueryOutput: Sendable
    {
      try await load(
        statement,
        sectionBy: sectioning,
        database: database,
        scheduler: .animation(animation)
      )
    }

    /// Replaces the wrapped value with data from the given query, grouping results into sections.
    ///
    /// - Parameters:
    ///   - statement: A query associated with the wrapped value.
    ///   - sectioning: A closure that returns a string expression, or an ordering of one, to group
    ///     results by, or `nil` for no grouping.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    /// - Returns: A subscription associated with the observation.
    @_documentation(visibility: private)
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    @discardableResult
    public func load<
      V: QueryRepresentable,
      From: StructuredQueriesCore.Table,
      J1: StructuredQueriesCore.Table,
      each J2: StructuredQueriesCore.Table
    >(
      _ statement: Select<V, From, (J1, repeat each J2)>,
      @_SectionBuilder<String?> sectionBy sectioning: (
        From.TableColumns, J1.TableColumns, repeat (each J2).TableColumns
      ) -> _Sectioning<String?>?,
      database: (any DatabaseReader)? = nil,
      animation: Animation?
    ) async throws -> FetchSubscription
    where
      Element == V.QueryOutput,
      V.QueryOutput: Sendable
    {
      try await load(
        statement,
        sectionBy: sectioning,
        database: database,
        scheduler: .animation(animation)
      )
    }
  }
#endif

func sectionedColumns<From: StructuredQueriesCore.Table, Key: QueryRepresentable>(
  of _: From.Type,
  _ sectionBy: _Sectioning<Key>
) -> Select<(From, Key), From, ()> {
  From.unscoped
    .select { ($0, SQLQueryExpression(sectionBy.select, as: Key.self)) }
    .order { _ in SQLQueryExpression(sectionBy.order) }
}

func sectionedColumn<From: StructuredQueriesCore.Table, Key: QueryRepresentable>(
  of _: From.Type,
  _ sectionBy: _Sectioning<Key>
) -> Select<Key, From, ()> {
  From.unscoped.asSelect()
    .select { _ in SQLQueryExpression(sectionBy.select, as: Key.self) }
}

func sectionedOrder<From: StructuredQueriesCore.Table, Key>(
  of _: From.Type,
  _ sectionBy: _Sectioning<Key>
) -> Select<(), From, ()> {
  From.unscoped.asSelect()
    .order { _ in SQLQueryExpression(sectionBy.order) }
}

public struct _Sectioning<Key>: Hashable, Sendable {
  let select: QueryFragment
  let order: QueryFragment

  package init(_ expression: some QueryExpression) {
    self.select = expression.queryFragment
    self.order = expression.queryFragment
  }

  package init<Value>(_ orderingTerm: _OrderingTerm<Value>) {
    self.select = orderingTerm.baseQueryFragment
    self.order = orderingTerm.queryFragment
  }
}

@resultBuilder
public enum _RequiredSectionBuilder<Key> {
  public static func buildExpression(
    _ expression: some QueryExpression<Key>
  ) -> _Sectioning<Key> {
    _Sectioning(expression)
  }

  public static func buildExpression(
    _ orderingTerm: _OrderingTerm<Key>
  ) -> _Sectioning<Key> {
    _Sectioning(orderingTerm)
  }

  public static func buildBlock(_ component: _Sectioning<Key>) -> _Sectioning<Key> {
    component
  }

  @available(*, unavailable, message: "Sectioning is required here. Add an 'else' branch.")
  public static func buildOptional(_ component: _Sectioning<Key>?) -> _Sectioning<Key> {
    fatalError()
  }

  public static func buildEither(first component: _Sectioning<Key>) -> _Sectioning<Key> {
    component
  }

  public static func buildEither(second component: _Sectioning<Key>) -> _Sectioning<Key> {
    component
  }
}

@resultBuilder
public enum _SectionBuilder<Key> {
  public static func buildExpression(
    _ expression: some QueryExpression<Key>
  ) -> _Sectioning<Key> {
    _Sectioning(expression)
  }

  public static func buildExpression(
    _ orderingTerm: _OrderingTerm<Key>
  ) -> _Sectioning<Key> {
    _Sectioning(orderingTerm)
  }

  public static func buildBlock(_ component: _Sectioning<Key>) -> _Sectioning<Key> {
    component
  }

  public static func buildEither(first component: _Sectioning<Key>) -> _Sectioning<Key> {
    component
  }

  public static func buildEither(second component: _Sectioning<Key>) -> _Sectioning<Key> {
    component
  }
}

extension _SectionBuilder where Key: _OptionalProtocol {
  public static func buildExpression(
    _ expression: Never?
  ) -> _Sectioning<Key>? {
    nil
  }

  @_disfavoredOverload
  public static func buildExpression(
    _ expression: some QueryExpression<some _OptionalPromotable<Key>>
  ) -> _Sectioning<Key>? {
    _Sectioning(expression)
  }

  @_disfavoredOverload
  public static func buildExpression(
    _ orderingTerm: _OrderingTerm<some _OptionalPromotable<Key>>
  ) -> _Sectioning<Key>? {
    _Sectioning(orderingTerm)
  }

  @_disfavoredOverload
  public static func buildBlock(_ component: _Sectioning<Key>?) -> _Sectioning<Key>? {
    component
  }

  public static func buildOptional(_ component: _Sectioning<Key>??) -> _Sectioning<Key>? {
    component ?? nil
  }

  @_disfavoredOverload
  public static func buildEither(first component: _Sectioning<Key>?) -> _Sectioning<Key>? {
    component
  }

  @_disfavoredOverload
  public static func buildEither(second component: _Sectioning<Key>?) -> _Sectioning<Key>? {
    component
  }
}

struct FetchAllSectionedStatementValueRequest<
  Value: QueryRepresentable,
  Key: QueryRepresentable
>: FetchKeyRequest
where Value.QueryOutput: Sendable, Key.QueryOutput: Hashable & Sendable {
  let prepared: PreparedQuery

  init(
    statement: Select<(), Value, ()>,
    sectionBy: _Sectioning<Key>
  ) where Value: StructuredQueriesCore.Table {
    let prefix: Select<(Value, Key), Value, ()> = sectionedColumns(of: Value.self, sectionBy)
    let sectioned: Select<(Value, Key), Value, ()> = prefix + statement
    self.prepared = PreparedQuery(sectioned.query)
  }

  init<From: StructuredQueriesCore.Table, each J: StructuredQueriesCore.Table>(
    statement: Select<Value, From, (repeat each J)>,
    sectionBy: _Sectioning<Key>
  ) {
    let ordered: Select<Value, From, (repeat each J)> =
      sectionedOrder(of: From.self, sectionBy) + statement
    let sectioned: Select<(Value, Key), From, (repeat each J)> =
      ordered + sectionedColumn(of: From.self, sectionBy)
    self.prepared = PreparedQuery(sectioned.query)
  }

  func fetch(_ db: Database) throws -> ResultsSectionCollection<Value.QueryOutput, Key.QueryOutput>
  {
    try ResultsSectionCollection(
      cursor: QuerySectionedCursor<Value, Key>(db: db, prepared: prepared, cached: true)
    )
  }

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.prepared == rhs.prepared
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(prepared)
  }
}
