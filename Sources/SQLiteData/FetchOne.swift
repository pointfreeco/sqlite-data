public import GRDB
public import Sharing
public import StructuredQueriesCore

#if canImport(Combine)
  public import Combine
#endif
#if canImport(SwiftUI)
  public import SwiftUI
#endif

/// A property that can query for a value in a SQLite database.
///
/// It takes a query built using the StructuredQueries library:
///
/// ```swift
/// @FetchOne(Item.count) var itemsCount = 0
/// ```
///
/// See <doc:Fetching> for more information.
@dynamicMemberLookup
@propertyWrapper
public struct FetchOne<Value: Sendable>: Sendable {
  #if canImport(SwiftUI)
    /// The underlying shared reader powering the property wrapper.
    ///
    /// Shared readers come from the [Sharing](https://github.com/pointfreeco/swift-sharing)
    /// package, a general solution to observing and persisting changes to external data sources.
    public var sharedReader: SharedReader<Value> {
      @storageRestrictions(initializes: box, state)
      init(initialValue) {
        let box = FetchBox(sharedReader: initialValue)
        self.box = box
        state = SwiftUI.State(wrappedValue: box)
      }
      get { state.wrappedValue.sharedReader }
    }

    private let box: FetchBox<Value>
    private let state: SwiftUI.State<FetchBox<Value>>
    private let generation = SwiftUI.State(wrappedValue: 0)

    var loadGeneration: LoadGeneration { state.wrappedValue.loadGeneration }
  #else
    /// The underlying shared reader powering the property wrapper.
    ///
    /// Shared readers come from the [Sharing](https://github.com/pointfreeco/swift-sharing)
    /// package, a general solution to observing and persisting changes to external data sources.
    public let sharedReader: SharedReader<Value>

    let loadGeneration = LoadGeneration()
  #endif

  /// A value associated with the underlying query.
  public var wrappedValue: Value {
    sharedReader.wrappedValue
  }

  /// Returns this property wrapper.
  ///
  /// Useful if you want to access various property wrapper state, like ``loadError``,
  /// ``isLoading``, and ``publisher``.
  public var projectedValue: Self {
    get { self }
    nonmutating set {
      loadGeneration.invalidate()
      sharedReader.projectedValue = newValue.sharedReader.projectedValue
    }
  }

  /// Returns a ``sharedReader`` for the given key path.
  ///
  /// You do not invoke this subscript directly. Instead, Swift calls it for you when chaining into
  /// a member of the underlying data type.
  public subscript<Member>(dynamicMember keyPath: KeyPath<Value, Member>) -> SharedReader<Member> {
    sharedReader[dynamicMember: keyPath]
  }

  /// An error encountered during the most recent attempt to load data.
  public var loadError: (any Error)? {
    sharedReader.loadError
  }

  /// Whether or not data is loading from the database.
  public var isLoading: Bool {
    sharedReader.isLoading
  }

  /// Reloads data from the database.
  public func load() async throws {
    try await sharedReader.load()
  }

  #if canImport(Combine)
    /// A publisher that emits events when the database observes changes to the query.
    public var publisher: some Publisher<Value, Never> {
      sharedReader.publisher
    }
  #endif

  /// Initializes this property with a wrapped value.
  ///
  /// - Parameter wrappedValue: A default value to associate with this property.
  @_disfavoredOverload
  public init(
    wrappedValue: sending Value
  ) {
    sharedReader = SharedReader(value: wrappedValue)
  }

  /// Initializes this property with a wrapped value.
  ///
  /// - Parameter wrappedValue: A default value to associate with this property.
  public init(wrappedValue: sending Value)
  where
    Value: _Selection,
    Value.QueryOutput == Value
  {
    sharedReader = SharedReader(value: wrappedValue)
  }

  /// Initializes this property with a query that fetches the first row from a table.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init(
    wrappedValue: sending Value,
    database: (any DatabaseReader)? = nil
  )
  where
    Value: StructuredQueriesCore.Table & QueryRepresentable, Value.QueryOutput == Value
  {
    let statement = Value.all.selectStar().asSelect().limit(1)
    let request = FetchOneStatementValueRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database)
    )
    setFetchKeyID(for: request, database: database, scheduler: nil)
  }

  /// Initializes this property with a query that fetches the first row from a table.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init(
    wrappedValue: sending Value,
    database: (any DatabaseReader)? = nil
  )
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    Value: StructuredQueriesCore.Table,
    Value.QueryOutput == Value
  {
    let statement = Value.all.selectStar().asSelect().limit(1)
    let request = FetchOneStatementOptionalProtocolRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database)
    )
    setFetchKeyID(for: request, database: database, scheduler: nil)
  }

  /// Initializes this property with a query that fetches the first row from a table.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init(
    wrappedValue: sending Value,
    database: (any DatabaseReader)? = nil
  )
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    Value: PrimaryKeyedTable,
    Value.QueryOutput == Value
  {
    let statement = Value.all.selectStar().asSelect().limit(1)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(FetchOneStatementOptionalProtocolRequest(statement: statement), database: database)
    )
  }

  @_documentation(visibility: private)
  public init(
    wrappedValue: sending Value = Value._none,
    database: any DatabaseReader
  )
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    Value: StructuredQueriesCore.Table,
    Value.QueryOutput == Value
  {
    self.init(wrappedValue: wrappedValue, database: database as (any DatabaseReader)?)
  }

  @_documentation(visibility: private)
  public init(
    wrappedValue: sending Value = Value._none,
    database: any DatabaseReader
  )
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    Value: PrimaryKeyedTable,
    Value.QueryOutput == Value
  {
    self.init(wrappedValue: wrappedValue, database: database as (any DatabaseReader)?)
  }

  /// Initializes this property with a query that observes the given row from a table.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init(
    wrappedValue: sending Value,
    database: (any DatabaseReader)? = nil
  )
  where
    Value: PrimaryKeyedTable & QueryRepresentable, Value.QueryOutput == Value
  {
    let statement = Value.all
      .selectStar()
      .asSelect()
      .find(Value.PrimaryKey(queryOutput: wrappedValue.primaryKey))
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(FetchOneStatementValueRequest(statement: statement), database: database)
    )
  }

  /// Initializes this property with a query associated with the wrapped value.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init<S: SelectStatement>(
    wrappedValue: Value,
    _ statement: S,
    database: (any DatabaseReader)? = nil
  )
  where
    Value == S.From.QueryOutput,
    S.QueryValue == (),
    S.Joins == ()
  {
    let statement = statement.selectStar().asSelect().limit(1)
    self.init(wrappedValue: wrappedValue, statement, database: database)
  }

  /// Initializes this property with a query associated with the wrapped value.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init<V: QueryRepresentable>(
    wrappedValue: Value,
    _ statement: some StructuredQueriesCore.Statement<V>,
    database: (any DatabaseReader)? = nil
  )
  where
    Value == V.QueryOutput
  {
    let request = FetchOneStatementValueRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database)
    )
    setFetchKeyID(for: request, database: database, scheduler: nil)
  }

  /// Initializes this property with a query associated with the wrapped value.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init<V: QueryRepresentable>(
    wrappedValue: Value = nil,
    _ statement: some StructuredQueriesCore.Statement<V>,
    database: (any DatabaseReader)? = nil
  )
  where
    Value == V.QueryOutput?
  {
    let request = FetchOneStatementOptionalValueRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database)
    )
    setFetchKeyID(for: request, database: database, scheduler: nil)
  }

  /// Initializes this property with a query associated with the wrapped value.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init<S: StructuredQueriesCore.Statement<Value>>(
    wrappedValue: Value,
    _ statement: S,
    database: (any DatabaseReader)? = nil
  )
  where
    Value: QueryRepresentable,
    Value == S.QueryValue.QueryOutput
  {
    let request = FetchOneStatementValueRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database)
    )
    setFetchKeyID(for: request, database: database, scheduler: nil)
  }

  /// Initializes this property with a query associated with an optional value.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init<S: SelectStatement>(
    wrappedValue: Value = ._none,
    _ statement: S,
    database: (any DatabaseReader)? = nil
  )
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    Value == S.From.QueryOutput?,
    S.QueryValue == (),
    S.Joins == ()
  {
    let statement = statement.selectStar().asSelect().limit(1)
    let request = FetchOneStatementOptionalValueRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database)
    )
    setFetchKeyID(for: request, database: database, scheduler: nil)
  }

  /// Initializes this property with a query associated with an optional value.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init<S: StructuredQueriesCore.Statement>(
    wrappedValue: Value = ._none,
    _ statement: S,
    database: (any DatabaseReader)? = nil
  )
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    S.QueryValue: QueryRepresentable,
    S.QueryValue: StructuredQueriesCore._OptionalProtocol,
    Value == S.QueryValue.QueryOutput
  {
    let request = FetchOneStatementOptionalProtocolRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database)
    )
    setFetchKeyID(for: request, database: database, scheduler: nil)
  }

  /// Initializes this property with a query associated with an optional value.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  public init(
    wrappedValue: Value = ._none,
    _ statement: some StructuredQueriesCore.Statement<Value>,
    database: (any DatabaseReader)? = nil
  )
  where
    Value: QueryRepresentable,
    Value: StructuredQueriesCore._OptionalProtocol,
    Value.QueryOutput == Value
  {
    let request = FetchOneStatementOptionalProtocolRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database)
    )
    setFetchKeyID(for: request, database: database, scheduler: nil)
  }

  /// Replaces the wrapped value with data from the given query.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<S: SelectStatement>(
    _ statement: S,
    database: (any DatabaseReader)? = nil
  ) async throws -> FetchSubscription
  where
    Value == S.From.QueryOutput,
    S.QueryValue == (),
    S.Joins == ()
  {
    let statement = statement.selectStar().asSelect().limit(1)
    return try await load(statement, database: database)
  }

  /// Replaces the wrapped value with data from the given query.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<V: QueryRepresentable>(
    _ statement: some StructuredQueriesCore.Statement<V>,
    database: (any DatabaseReader)? = nil
  ) async throws -> FetchSubscription
  where
    Value == V.QueryOutput
  {
    try await withSubscription {
      try await sharedReader.load(
        .fetch(FetchOneStatementValueRequest(statement: statement), database: database)
      )
    }
  }

  /// Replaces the wrapped value with data from the given query.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<V: QueryRepresentable>(
    _ statement: some StructuredQueriesCore.Statement<V>,
    database: (any DatabaseReader)? = nil
  ) async throws -> FetchSubscription
  where
    Value == V.QueryOutput?
  {
    try await withSubscription {
      try await sharedReader.load(
        .fetch(FetchOneStatementOptionalValueRequest(statement: statement), database: database)
      )
    }
  }

  /// Replaces the wrapped value with data from the given query.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<S: SelectStatement>(
    _ statement: S,
    database: (any DatabaseReader)? = nil
  ) async throws -> FetchSubscription
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    Value == S.From.QueryOutput?,
    S.QueryValue == (),
    S.Joins == ()
  {
    let statement = statement.selectStar().asSelect().limit(1)
    return try await withSubscription {
      try await sharedReader.load(
        .fetch(FetchOneStatementOptionalValueRequest(statement: statement), database: database)
      )
    }
  }

  /// Replaces the wrapped value with data from the given query.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<S: StructuredQueriesCore.Statement>(
    _ statement: S,
    database: (any DatabaseReader)? = nil
  ) async throws -> FetchSubscription
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    S.QueryValue: QueryRepresentable,
    S.QueryValue: StructuredQueriesCore._OptionalProtocol,
    Value == S.QueryValue.QueryOutput
  {
    try await withSubscription {
      try await sharedReader.load(
        .fetch(FetchOneStatementOptionalProtocolRequest(statement: statement), database: database)
      )
    }
  }

  /// Replaces the wrapped value with data from the given query.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load(
    _ statement: some StructuredQueriesCore.Statement<Value>,
    database: (any DatabaseReader)? = nil
  ) async throws -> FetchSubscription
  where
    Value: QueryRepresentable,
    Value: StructuredQueriesCore._OptionalProtocol,
    Value.QueryOutput == Value
  {
    try await withSubscription {
      try await sharedReader.load(
        .fetch(FetchOneStatementOptionalProtocolRequest(statement: statement), database: database)
      )
    }
  }

  private func withSubscription(_ load: () async throws -> Void) async throws -> FetchSubscription {
    let token = loadGeneration.begin()
    try await load()
    return FetchSubscription(sharedReader: sharedReader, token: token)
  }

  #if !canImport(SwiftUI)
    @_transparent
  #endif
  private func setFetchKeyID<V: Sendable>(
    for request: some FetchKeyRequest<V>,
    database: (any DatabaseReader)?,
    scheduler: (any ValueObservationScheduler & Hashable)?
  ) {
    #if canImport(SwiftUI)
      box.fetchKeyID = FetchKey(request: request, database: database, scheduler: scheduler).id
    #endif
  }
}

extension FetchOne {
  @available(
    *,
    deprecated,
    message: """
      '@Selection' type requires a query to be fetched; provide one or remove unused parameters: 'database', 'scheduler'.
      """
  )
  public init(
    wrappedValue: sending Value,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Value: _Selection,
    Value.QueryOutput == Value
  {
    sharedReader = SharedReader(value: wrappedValue)
  }

  @available(
    *,
    deprecated,
    message: """
      '@Selection' type requires a query to be fetched; provide one or remove unused parameters: 'database', 'scheduler'.
      """
  )
  public init(
    wrappedValue: sending Value,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Value: _Selection,
    Value: PrimaryKeyedTable,
    Value.QueryOutput == Value
  {
    sharedReader = SharedReader(value: wrappedValue)
  }

  @available(*, deprecated, message: "Remove unused parameters: 'database', 'scheduler'.")
  public init(
    wrappedValue: sending Value = Value._none,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    Value: _Selection,
    Value.QueryOutput == Value
  {
    sharedReader = SharedReader(value: wrappedValue)
  }

  @available(*, deprecated, message: "Remove unused parameters: 'database', 'scheduler'.")
  public init(
    wrappedValue: sending Value = Value._none,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    Value: _Selection,
    Value: PrimaryKeyedTable,
    Value.QueryOutput == Value
  {
    sharedReader = SharedReader(value: wrappedValue)
  }

  /// Initializes this property with a query that fetches the first row from a table.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init(
    wrappedValue: sending Value,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Value: StructuredQueriesCore.Table & QueryRepresentable, Value.QueryOutput == Value
  {
    let statement = Value.all.selectStar().asSelect().limit(1)
    let request = FetchOneStatementValueRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database, scheduler: scheduler)
    )
    setFetchKeyID(for: request, database: database, scheduler: scheduler)
  }

  /// Initializes this property with a query that fetches the first row from a table.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init(
    wrappedValue: sending Value = Value._none,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    Value: StructuredQueriesCore.Table,
    Value.QueryOutput == Value
  {
    let statement = Value.all.selectStar().asSelect().limit(1)
    let request = FetchOneStatementOptionalProtocolRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database, scheduler: scheduler)
    )
    setFetchKeyID(for: request, database: database, scheduler: scheduler)
  }

  /// Initializes this property with a query that fetches the first row from a table.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init(
    wrappedValue: sending Value = Value._none,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    Value: PrimaryKeyedTable,
    Value.QueryOutput == Value
  {
    let statement = Value.all.selectStar().asSelect().limit(1)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(
        FetchOneStatementOptionalProtocolRequest(statement: statement),
        database: database,
        scheduler: scheduler
      )
    )
  }

  /// Initializes this property with a query that observes the given row from a table.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init(
    wrappedValue: sending Value,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Value: PrimaryKeyedTable & QueryRepresentable, Value.QueryOutput == Value
  {
    let statement = Value.all
      .selectStar()
      .asSelect()
      .find(Value.PrimaryKey(queryOutput: wrappedValue.primaryKey))
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(
        FetchOneStatementValueRequest(statement: statement),
        database: database,
        scheduler: scheduler
      )
    )
  }

  /// Initializes this property with a query associated with the wrapped value.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init<S: SelectStatement>(
    wrappedValue: Value,
    _ statement: S,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Value == S.From.QueryOutput,
    S.QueryValue == (),
    S.Joins == ()
  {
    let statement = statement.selectStar().asSelect().limit(1)
    self.init(wrappedValue: wrappedValue, statement, database: database, scheduler: scheduler)
  }

  /// Initializes this property with a query associated with the wrapped value.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init<V: QueryRepresentable>(
    wrappedValue: Value,
    _ statement: some StructuredQueriesCore.Statement<V>,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Value == V.QueryOutput
  {
    let request = FetchOneStatementValueRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database, scheduler: scheduler)
    )
    setFetchKeyID(for: request, database: database, scheduler: scheduler)
  }

  /// Initializes this property with a query associated with the wrapped value.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init<V: QueryRepresentable>(
    wrappedValue: Value = nil,
    _ statement: some StructuredQueriesCore.Statement<V>,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Value == V.QueryOutput?
  {
    let request = FetchOneStatementOptionalValueRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database, scheduler: scheduler)
    )
    setFetchKeyID(for: request, database: database, scheduler: scheduler)
  }

  /// Initializes this property with a query associated with the wrapped value.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init<S: StructuredQueriesCore.Statement<Value>>(
    wrappedValue: Value,
    _ statement: S,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Value: QueryRepresentable,
    Value == S.QueryValue.QueryOutput
  {
    let request = FetchOneStatementValueRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database, scheduler: scheduler)
    )
    setFetchKeyID(for: request, database: database, scheduler: scheduler)
  }

  /// Initializes this property with a query associated with an optional value.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init<S: SelectStatement>(
    wrappedValue: Value = ._none,
    _ statement: S,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    Value == S.From.QueryOutput?,
    S.QueryValue == (),
    S.Joins == ()
  {
    let statement = statement.selectStar().asSelect().limit(1)
    let request = FetchOneStatementOptionalValueRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database, scheduler: scheduler)
    )
    setFetchKeyID(for: request, database: database, scheduler: scheduler)
  }

  /// Initializes this property with a query associated with an optional value.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init<S: StructuredQueriesCore.Statement>(
    wrappedValue: Value = ._none,
    _ statement: S,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    S.QueryValue: QueryRepresentable,
    S.QueryValue: StructuredQueriesCore._OptionalProtocol,
    Value == S.QueryValue.QueryOutput
  {
    let request = FetchOneStatementOptionalProtocolRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database, scheduler: scheduler)
    )
    setFetchKeyID(for: request, database: database, scheduler: scheduler)
  }

  /// Initializes this property with a query associated with an optional value.
  ///
  /// - Parameters:
  ///   - wrappedValue: A default value to associate with this property.
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  public init(
    wrappedValue: Value = ._none,
    _ statement: some StructuredQueriesCore.Statement<Value>,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  )
  where
    Value: QueryRepresentable,
    Value: StructuredQueriesCore._OptionalProtocol,
    Value.QueryOutput == Value
  {
    let request = FetchOneStatementOptionalProtocolRequest(statement: statement)
    sharedReader = SharedReader(
      wrappedValue: wrappedValue,
      .fetch(request, database: database, scheduler: scheduler)
    )
    setFetchKeyID(for: request, database: database, scheduler: scheduler)
  }

  /// Replaces the wrapped value with data from the given query.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<S: SelectStatement>(
    _ statement: S,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  ) async throws -> FetchSubscription
  where
    Value == S.From.QueryOutput,
    S.QueryValue == (),
    S.Joins == ()
  {
    let statement = statement.selectStar().asSelect().limit(1)
    return try await load(statement, database: database, scheduler: scheduler)
  }

  /// Replaces the wrapped value with data from the given query.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<V: QueryRepresentable>(
    _ statement: some StructuredQueriesCore.Statement<V>,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  ) async throws -> FetchSubscription
  where
    Value == V.QueryOutput
  {
    try await withSubscription {
      try await sharedReader.load(
        .fetch(
          FetchOneStatementValueRequest(statement: statement),
          database: database,
          scheduler: scheduler
        )
      )
    }
  }

  /// Replaces the wrapped value with data from the given query.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<V: QueryRepresentable>(
    _ statement: some StructuredQueriesCore.Statement<V>,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  ) async throws -> FetchSubscription
  where
    Value == V.QueryOutput?
  {
    try await withSubscription {
      try await sharedReader.load(
        .fetch(
          FetchOneStatementOptionalValueRequest(statement: statement),
          database: database,
          scheduler: scheduler
        )
      )
    }
  }

  /// Replaces the wrapped value with data from the given query.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<S: SelectStatement>(
    _ statement: S,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  ) async throws -> FetchSubscription
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    Value == S.From.QueryOutput?,
    S.QueryValue == (),
    S.Joins == ()
  {
    let statement = statement.selectStar().asSelect().limit(1)
    return try await withSubscription {
      try await sharedReader.load(
        .fetch(
          FetchOneStatementOptionalValueRequest(statement: statement),
          database: database,
          scheduler: scheduler
        )
      )
    }
  }

  /// Replaces the wrapped value with data from the given query.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load<S: StructuredQueriesCore.Statement>(
    _ statement: S,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  ) async throws -> FetchSubscription
  where
    Value: StructuredQueriesCore._OptionalProtocol,
    S.QueryValue: QueryRepresentable,
    S.QueryValue: StructuredQueriesCore._OptionalProtocol,
    Value == S.QueryValue.QueryOutput
  {
    try await withSubscription {
      try await sharedReader.load(
        .fetch(
          FetchOneStatementOptionalProtocolRequest(statement: statement),
          database: database,
          scheduler: scheduler
        )
      )
    }
  }

  /// Replaces the wrapped value with data from the given query.
  ///
  /// - Parameters:
  ///   - statement: A query associated with the wrapped value.
  ///   - database: The database to read from. A value of `nil` will use the default database
  ///     (`@Dependency(\.defaultDatabase)`).
  ///   - scheduler: The scheduler to observe from. By default, database observation is performed
  ///     asynchronously on the main queue.
  /// - Returns: A subscription associated with the observation.
  @discardableResult
  public func load(
    _ statement: some StructuredQueriesCore.Statement<Value>,
    database: (any DatabaseReader)? = nil,
    scheduler: some ValueObservationScheduler & Hashable
  ) async throws -> FetchSubscription
  where
    Value: QueryRepresentable,
    Value: StructuredQueriesCore._OptionalProtocol,
    Value.QueryOutput == Value
  {
    try await withSubscription {
      try await sharedReader.load(
        .fetch(
          FetchOneStatementOptionalProtocolRequest(statement: statement),
          database: database,
          scheduler: scheduler
        )
      )
    }
  }
}

extension FetchOne: CustomReflectable {
  public var customMirror: Mirror {
    Mirror(reflecting: wrappedValue)
  }
}

extension FetchOne: Equatable where Value: Equatable {
  public static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.sharedReader == rhs.sharedReader
  }
}

#if canImport(SwiftUI)
  extension FetchOne: DynamicProperty {
    public func update() {
      let persisted = state.wrappedValue
      if persisted !== box {
        persisted.update(from: box)
      }
      persisted.subscribe(generation: generation)
    }

    @available(
      *,
      deprecated,
      message: """
        '@Selection' type requires a query to be fetched; provide one or remove unused parameters: 'database', 'animation'.
        """
    )
    public init(
      wrappedValue: sending Value,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Value: _Selection,
      Value.QueryOutput == Value
    {
      sharedReader = SharedReader(value: wrappedValue)
    }

    @available(
      *,
      deprecated,
      message: """
        '@Selection' type requires a query to be fetched; provide one or remove unused parameters: 'database', 'animation'.
        """
    )
    public init(
      wrappedValue: sending Value,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Value: _Selection,
      Value: PrimaryKeyedTable,
      Value.QueryOutput == Value
    {
      sharedReader = SharedReader(value: wrappedValue)
    }

    @available(*, deprecated, message: "Remove unused parameters: 'database', 'animation'.")
    public init(
      wrappedValue: sending Value = Value._none,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Value: StructuredQueriesCore._OptionalProtocol,
      Value: _Selection,
      Value.QueryOutput == Value
    {
      sharedReader = SharedReader(value: wrappedValue)
    }

    @available(*, deprecated, message: "Remove unused parameters: 'database', 'animation'.")
    public init(
      wrappedValue: sending Value = Value._none,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Value: StructuredQueriesCore._OptionalProtocol,
      Value: _Selection,
      Value: PrimaryKeyedTable,
      Value.QueryOutput == Value
    {
      sharedReader = SharedReader(value: wrappedValue)
    }

    /// Initializes this property with a query that fetches the first row from a table.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default value to associate with this property.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init(
      wrappedValue: sending Value,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Value: StructuredQueriesCore.Table & QueryRepresentable, Value.QueryOutput == Value
    {
      self.init(wrappedValue: wrappedValue, database: database, scheduler: .animation(animation))
    }

    /// Initializes this property with a query that fetches the first row from a table.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default value to associate with this property.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init(
      wrappedValue: sending Value = Value._none,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Value: StructuredQueriesCore._OptionalProtocol,
      Value: StructuredQueriesCore.Table,
      Value.QueryOutput == Value
    {
      self.init(wrappedValue: wrappedValue, database: database, scheduler: .animation(animation))
    }

    /// Initializes this property with a query that fetches the first row from a table.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default value to associate with this property.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init(
      wrappedValue: sending Value = Value._none,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Value: StructuredQueriesCore._OptionalProtocol,
      Value: PrimaryKeyedTable,
      Value.QueryOutput == Value
    {
      self.init(wrappedValue: wrappedValue, database: database, scheduler: .animation(animation))
    }

    /// Initializes this property with a query that observes the given row from a table.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default value to associate with this property.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init(
      wrappedValue: sending Value,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Value: PrimaryKeyedTable & QueryRepresentable, Value.QueryOutput == Value
    {
      self.init(wrappedValue: wrappedValue, database: database, scheduler: .animation(animation))
    }

    /// Initializes this property with a query associated with the wrapped value.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default value to associate with this property.
    ///   - statement: A query associated with the wrapped value.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init<S: SelectStatement>(
      wrappedValue: Value,
      _ statement: S,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Value == S.From.QueryOutput,
      S.QueryValue == (),
      S.Joins == ()
    {
      self.init(
        wrappedValue: wrappedValue,
        statement,
        database: database,
        scheduler: .animation(animation)
      )
    }

    /// Initializes this property with a query associated with the wrapped value.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default value to associate with this property.
    ///   - statement: A query associated with the wrapped value.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init<V: QueryRepresentable>(
      wrappedValue: Value,
      _ statement: some StructuredQueriesCore.Statement<V>,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Value == V.QueryOutput
    {
      self.init(
        wrappedValue: wrappedValue,
        statement,
        database: database,
        scheduler: .animation(animation)
      )
    }

    /// Initializes this property with a query associated with the wrapped value.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default value to associate with this property.
    ///   - statement: A query associated with the wrapped value.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init<V: QueryRepresentable>(
      wrappedValue: Value = nil,
      _ statement: some StructuredQueriesCore.Statement<V>,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Value == V.QueryOutput?
    {
      self.init(
        wrappedValue: wrappedValue,
        statement,
        database: database,
        scheduler: .animation(animation)
      )
    }

    /// Initializes this property with a query associated with the wrapped value.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default value to associate with this property.
    ///   - statement: A query associated with the wrapped value.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init<S: StructuredQueriesCore.Statement<Value>>(
      wrappedValue: Value,
      _ statement: S,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Value: QueryRepresentable,
      Value == S.QueryValue.QueryOutput
    {
      self.init(
        wrappedValue: wrappedValue,
        statement,
        database: database,
        scheduler: .animation(animation)
      )
    }

    /// Initializes this property with a query associated with an optional value.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default value to associate with this property.
    ///   - statement: A query associated with the wrapped value.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init<S: SelectStatement>(
      wrappedValue: Value = ._none,
      _ statement: S,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Value: StructuredQueriesCore._OptionalProtocol,
      Value == S.From.QueryOutput?,
      S.QueryValue == (),
      S.Joins == ()
    {
      self.init(
        wrappedValue: wrappedValue,
        statement,
        database: database,
        scheduler: .animation(animation)
      )
    }

    /// Initializes this property with a query associated with an optional value.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default value to associate with this property.
    ///   - statement: A query associated with the wrapped value.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init<S: StructuredQueriesCore.Statement>(
      wrappedValue: Value = ._none,
      _ statement: S,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Value: StructuredQueriesCore._OptionalProtocol,
      S.QueryValue: QueryRepresentable,
      S.QueryValue: StructuredQueriesCore._OptionalProtocol,
      Value == S.QueryValue.QueryOutput
    {
      self.init(
        wrappedValue: wrappedValue,
        statement,
        database: database,
        scheduler: .animation(animation)
      )
    }

    /// Initializes this property with a query associated with an optional value.
    ///
    /// - Parameters:
    ///   - wrappedValue: A default value to associate with this property.
    ///   - statement: A query associated with the wrapped value.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    public init(
      wrappedValue: Value = ._none,
      _ statement: some StructuredQueriesCore.Statement<Value>,
      database: (any DatabaseReader)? = nil,
      animation: Animation
    )
    where
      Value: QueryRepresentable,
      Value: StructuredQueriesCore._OptionalProtocol,
      Value.QueryOutput == Value
    {
      self.init(
        wrappedValue: wrappedValue,
        statement,
        database: database,
        scheduler: .animation(animation)
      )
    }

    /// Replaces the wrapped value with data from the given query.
    ///
    /// - Parameters:
    ///   - statement: A query associated with the wrapped value.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    /// - Returns: A subscription associated with the observation.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    @discardableResult
    public func load<S: SelectStatement>(
      _ statement: S,
      database: (any DatabaseReader)? = nil,
      animation: Animation?
    ) async throws -> FetchSubscription
    where
      Value == S.From.QueryOutput,
      S.QueryValue == (),
      S.Joins == ()
    {
      try await load(statement, database: database, scheduler: .animation(animation))
    }

    /// Replaces the wrapped value with data from the given query.
    ///
    /// - Parameters:
    ///   - statement: A query associated with the wrapped value.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    /// - Returns: A subscription associated with the observation.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    @discardableResult
    public func load<V: QueryRepresentable>(
      _ statement: some StructuredQueriesCore.Statement<V>,
      database: (any DatabaseReader)? = nil,
      animation: Animation?
    ) async throws -> FetchSubscription
    where
      Value == V.QueryOutput
    {
      try await load(statement, database: database, scheduler: .animation(animation))
    }

    /// Replaces the wrapped value with data from the given query.
    ///
    /// - Parameters:
    ///   - statement: A query associated with the wrapped value.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    /// - Returns: A subscription associated with the observation.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    @discardableResult
    public func load<V: QueryRepresentable>(
      _ statement: some StructuredQueriesCore.Statement<V>,
      database: (any DatabaseReader)? = nil,
      animation: Animation?
    ) async throws -> FetchSubscription
    where
      Value == V.QueryOutput?
    {
      try await load(statement, database: database, scheduler: .animation(animation))
    }

    /// Replaces the wrapped value with data from the given query.
    ///
    /// - Parameters:
    ///   - statement: A query associated with the wrapped value.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    /// - Returns: A subscription associated with the observation.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    @discardableResult
    public func load<S: SelectStatement>(
      _ statement: S,
      database: (any DatabaseReader)? = nil,
      animation: Animation?
    ) async throws -> FetchSubscription
    where
      Value: StructuredQueriesCore._OptionalProtocol,
      Value == S.From.QueryOutput?,
      S.QueryValue == (),
      S.Joins == ()
    {
      try await load(statement, database: database, scheduler: .animation(animation))
    }

    /// Replaces the wrapped value with data from the given query.
    ///
    /// - Parameters:
    ///   - statement: A query associated with the wrapped value.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    /// - Returns: A subscription associated with the observation.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    @discardableResult
    public func load<S: StructuredQueriesCore.Statement>(
      _ statement: S,
      database: (any DatabaseReader)? = nil,
      animation: Animation?
    ) async throws -> FetchSubscription
    where
      Value: StructuredQueriesCore._OptionalProtocol,
      S.QueryValue: QueryRepresentable,
      S.QueryValue: StructuredQueriesCore._OptionalProtocol,
      Value == S.QueryValue.QueryOutput
    {
      try await load(statement, database: database, scheduler: .animation(animation))
    }

    /// Replaces the wrapped value with data from the given query.
    ///
    /// - Parameters:
    ///   - statement: A query associated with the wrapped value.
    ///   - database: The database to read from. A value of `nil` will use the default database
    ///     (`@Dependency(\.defaultDatabase)`).
    ///   - animation: The animation to use for user interface changes that result from changes to
    ///     the fetched results.
    /// - Returns: A subscription associated with the observation.
    @available(iOS 17, macOS 14, tvOS 17, watchOS 10, *)
    @discardableResult
    public func load(
      _ statement: some StructuredQueriesCore.Statement<Value>,
      database: (any DatabaseReader)? = nil,
      animation: Animation?
    ) async throws -> FetchSubscription
    where
      Value: QueryRepresentable,
      Value: StructuredQueriesCore._OptionalProtocol,
      Value.QueryOutput == Value
    {
      try await load(statement, database: database, scheduler: .animation(animation))
    }
  }
#endif

private struct FetchOneStatementValueRequest<QueryValue: QueryRepresentable>: StatementKeyRequest {
  let prepared: PreparedQuery
  init(statement: some StructuredQueriesCore.Statement<QueryValue>) {
    self.prepared = PreparedQuery(statement.query)
  }
  func fetch(_ db: Database) throws -> QueryValue.QueryOutput {
    guard
      let result = try QueryValueCursor<QueryValue>(db: db, prepared: prepared, cached: true).next()
    else { throw NotFound() }
    return result
  }
}

private struct FetchOneStatementOptionalValueRequest<QueryValue: QueryRepresentable>:
  StatementKeyRequest
{
  let prepared: PreparedQuery
  init(statement: some StructuredQueriesCore.Statement<QueryValue>) {
    self.prepared = PreparedQuery(statement.query)
  }
  func fetch(_ db: Database) throws -> QueryValue.QueryOutput? {
    try QueryValueCursor<QueryValue>(db: db, prepared: prepared, cached: true).next()
  }
}

private struct FetchOneStatementOptionalProtocolRequest<
  QueryValue: QueryRepresentable & StructuredQueriesCore._OptionalProtocol
>: StatementKeyRequest where QueryValue.QueryOutput: StructuredQueriesCore._OptionalProtocol {
  let prepared: PreparedQuery
  init(statement: some StructuredQueriesCore.Statement<QueryValue>) {
    self.prepared = PreparedQuery(statement.query)
  }
  func fetch(_ db: Database) throws -> QueryValue.QueryOutput {
    try QueryValueCursor<QueryValue>(db: db, prepared: prepared, cached: true).next() ?? ._none
  }
}
