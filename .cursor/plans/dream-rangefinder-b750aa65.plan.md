<!-- b750aa65-239a-488c-92c6-9df1c3d6f52f 64fd8946-fd61-4624-ba1e-c81fdae1256c -->
# Simple HTTP Client Injection via Builder

## Approach

Module-by-module refactor with tests passing at each step. Strict adherence to STANDARDS.md. World-class hexdocs.

## Execution Order

### Phase 1: Strip deps.gleam

Remove all HTTP/auth abstractions from [src/dream_rangefinder/deps.gleam](src/dream_rangefinder/deps.gleam):

- Delete `HttpClient`, `HttpRequest`, `Authenticator` types
- Delete `http`, `auth`, `http_recorder` fields from `Dependencies`
- Delete all HTTP helper functions (~250 lines)
- Delete `with_http_playback`, `with_http_recording`, `stop_http_recording`
- Keep: `FileSystem`, `ShellRunner`, `Console`, `Clock`, `production()`, `silent()`
- Update hexdocs
- Run `gleam build` to identify all broken call sites

### Phase 2: Update hex_client.gleam

Refactor [src/dream_rangefinder/hex_client.gleam](src/dream_rangefinder/hex_client.gleam):

- Change signature to accept `http_client: client.ClientRequest` directly
- Remove `check_authentication` (auth header is on the client)
- Use `http_client |> client.path(...) |> client.send()` pattern
- Keep `Console` parameter for progress output
- World-class hexdocs with examples
- Update [test/dream_rangefinder/hex_client_test.gleam](test/dream_rangefinder/hex_client_test.gleam)
- Run `gleam test`

### Phase 3: Update jobs.gleam

Update [src/dream_rangefinder/jobs.gleam](src/dream_rangefinder/jobs.gleam):

- Add `http_client: client.ClientRequest` parameter
- Thread to `hex_client.fetch_versions`
- Update hexdocs
- Run `gleam test`

### Phase 4: Update constraint_matrix.gleam

Update [src/dream_rangefinder/constraint_matrix.gleam](src/dream_rangefinder/constraint_matrix.gleam):

- Add `http_client: client.ClientRequest` parameter
- Thread to `hex_client.fetch_requirements`
- Update hexdocs
- Run `gleam test`

### Phase 5: Update analyze.gleam

Update [src/dream_rangefinder/analyze.gleam](src/dream_rangefinder/analyze.gleam):

- Add `http_client: client.ClientRequest` parameter to `analyze()`
- Thread to `jobs` and `constraint_matrix`
- Update hexdocs
- Run `gleam test`

### Phase 6: Add Builder API

Create builder pattern in [src/dream_rangefinder.gleam](src/dream_rangefinder.gleam):

```gleam
pub type AnalyzeOptions {
  AnalyzeOptions(
    project_path: String,
    config: Config,
    http_client: Option(client.ClientRequest),
    progress: Option(ProgressCallback),
  )
}

pub fn analyze(project_path: String) -> AnalyzeOptions
pub fn with_config(options: AnalyzeOptions, config: Config) -> AnalyzeOptions
pub fn with_http_client(options: AnalyzeOptions, http_client: client.ClientRequest) -> AnalyzeOptions
pub fn with_progress(options: AnalyzeOptions, callback: ProgressCallback) -> AnalyzeOptions
pub fn run(options: AnalyzeOptions) -> Result(AnalysisResult, AnalysisError)
```

- `run()` creates default client if none provided (reads `HEX_API_KEY`)
- World-class hexdocs with usage examples
- Run `gleam test`

### Phase 7: Update cli.gleam

Update [src/dream_rangefinder/cli.gleam](src/dream_rangefinder/cli.gleam):

- Use new builder API
- Run `gleam test`

### Phase 8: Fix Recording and Tests

Rewrite [test/record_hex_fixtures.gleam](test/record_hex_fixtures.gleam):

```gleam
pub fn main() {
  let assert Ok(api_key) = envoy.get("HEX_API_KEY")
  let assert Ok(rec) = recorder.start(...)
  
  let test_client = client.new
    |> client.scheme(http.Https)
    |> client.host("hex.pm")
    |> client.add_header("authorization", api_key)
    |> client.recorder(rec)

  dream_rangefinder.analyze(".")
  |> dream_rangefinder.with_http_client(test_client)
  |> dream_rangefinder.run()

  recorder.stop(rec)
}
```

Update [test/fixtures/deps_fixtures.gleam](test/fixtures/deps_fixtures.gleam):

- Remove HTTP-related fixtures
- Keep filesystem/console/shell/clock fixtures

Final test run: `gleam test`

## STANDARDS.md Compliance Checklist

- [ ] No nested `case` expressions - extract helpers
- [ ] No closures - all functions at module level
- [ ] No anonymous functions - every function named
- [ ] No abbreviations - `http_client` not `client`, `dependencies` not `deps`
- [ ] Pipes over builders in internal code (builder API is external interface)
- [ ] Unqualified imports for common helpers
- [ ] Config records where appropriate

### To-dos

- [ ] Add hexdocs to version.gleam
- [ ] Add hexdocs to toml_parser.gleam
- [ ] Add hexdocs to hex_client.gleam
- [ ] Add hexdocs to constraint_matrix.gleam
- [ ] Add hexdocs to jobs.gleam
- [ ] Add hexdocs to tester.gleam
- [ ] Add hexdocs to analyze.gleam
- [ ] Add hexdocs to cli.gleam
- [ ] Add hexdocs to format.gleam, result.gleam, project.gleam, config.gleam
- [ ] Add hexdocs to dream_rangefinder.gleam (main entry)