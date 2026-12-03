#if canImport(CompilationTesting)
  import CompilationTesting
  import Testing

  @Suite(
    .compilation(
      imports: ["SQLiteData"],
      record: .failed
    )
  )
  struct BaseCompilationTests {}
#endif
