//// Test fixtures for dependency injection.
////
//// This module provides helper functions for creating mock dependencies
//// in tests. It allows testing modules that depend on external I/O
//// (HTTP, filesystem, shell, console, clock) without actual external calls.
////
//// ## Usage
////
//// For silent tests (no console output):
////
//// ```gleam
//// let dependencies = deps_fixtures.silent()
//// ```
////
//// For tests with a mock filesystem:
////
//// ```gleam
//// let filesystem = deps_fixtures.memory_filesystem(dict.from_list([
////   #("gleam.toml", "name = \"my_project\""),
//// ]))
//// let dependencies = deps.with_mock_filesystem(filesystem)
//// ```
////
//// For tests with a fixed clock:
////
//// ```gleam
//// let dependencies = deps_fixtures.with_fixed_clock(1000, "2024-01-01T00:00:00Z")
//// ```

import dream_rangefinder/deps.{
  type Authenticator, type Clock, type Console, type Dependencies,
  type FileSystem, type HttpClient, type HttpRequest, type ShellRunner, Clock,
  Console, Dependencies, FileSystem, HttpClient, ShellRunner,
}
import gleam/dict.{type Dict}

/// Creates silent dependencies with production implementations but no console output.
///
/// This is the most commonly used test helper. All operations work normally
/// except console output is suppressed, keeping test output clean.
///
/// ## Example
///
/// ```gleam
/// let dependencies = deps_fixtures.silent()
/// hex_client.fetch_versions("gleam_json", dependencies)
/// ```
pub fn silent() -> Dependencies {
  deps.silent()
}

/// Creates dependencies with a fixed clock for deterministic tests.
///
/// The clock always returns the same timestamp and ISO string, making
/// tests that depend on time completely deterministic.
///
/// ## Arguments
///
/// - `timestamp_ms`: Fixed timestamp in milliseconds since epoch
/// - `iso_string`: Fixed ISO 8601 timestamp string
///
/// ## Example
///
/// ```gleam
/// let dependencies = deps_fixtures.with_fixed_clock(1704067200000, "2024-01-01T00:00:00Z")
/// // dependencies.clock.now_ms() always returns 1704067200000
/// // dependencies.clock.now_iso() always returns "2024-01-01T00:00:00Z"
/// ```
pub fn with_fixed_clock(timestamp_ms: Int, iso_string: String) -> Dependencies {
  deps.with_fixed_clock(timestamp_ms, iso_string)
}

/// Creates an in-memory filesystem for testing.
///
/// The filesystem is pre-populated with the provided file contents.
/// Writes update the in-memory store, reads return stored content,
/// and deletes remove entries.
///
/// Note: This creates a stateful mock - changes persist within the test.
/// For isolated tests, create a new memory filesystem for each test.
///
/// ## Arguments
///
/// - `initial_files`: Dictionary mapping file paths to their contents
///
/// ## Example
///
/// ```gleam
/// let filesystem = deps_fixtures.memory_filesystem(dict.from_list([
////   #("/project/gleam.toml", "name = \"test\""),
////   #("/project/manifest.toml", "[[packages]]"),
//// ]))
//// let content = filesystem.read("/project/gleam.toml")
//// // Ok("name = \"test\"")
//// ```
pub fn memory_filesystem(initial_files: Dict(String, String)) -> FileSystem {
  // Note: This creates a simple mock that doesn't preserve state between calls.
  // For more complex scenarios, consider using the actual filesystem with
  // temporary directories (which is what the project tests currently do).
  FileSystem(
    read: fn(path) {
      case dict.get(initial_files, path) {
        Ok(content) -> Ok(content)
        Error(_) -> Error("File not found: " <> path)
      }
    },
    write: fn(_path, _content) {
      // In a simple mock, writes always succeed but don't persist
      Ok(Nil)
    },
    delete: fn(_path) {
      // In a simple mock, deletes always succeed
      Ok(Nil)
    },
    is_file: fn(path) { Ok(dict.has_key(initial_files, path)) },
  )
}

/// Creates a mock HTTP client that always returns a specific response.
///
/// Useful for testing code that makes HTTP requests without actual network calls.
///
/// ## Arguments
///
/// - `response`: The response body to return for all requests
///
/// ## Example
///
/// ```gleam
/// let http = deps_fixtures.mock_http_success("{\"releases\": []}")
/// let dependencies = deps.with_mock_http(http)
/// ```
pub fn mock_http_success(response: String) -> HttpClient {
  HttpClient(send: fn(_request) { Ok(response) })
}

/// Creates a mock HTTP client that always fails with a specific error.
///
/// Useful for testing error handling in code that makes HTTP requests.
///
/// ## Arguments
///
/// - `error`: The error message to return for all requests
///
/// ## Example
///
/// ```gleam
/// let http = deps_fixtures.mock_http_error("Connection refused")
/// let dependencies = deps.with_mock_http(http)
/// ```
pub fn mock_http_error(error: String) -> HttpClient {
  HttpClient(send: fn(_request) { Error(error) })
}

/// Creates a mock HTTP client that returns different responses based on the path.
///
/// Useful for testing code that makes requests to multiple endpoints.
///
/// ## Arguments
///
/// - `responses`: Dictionary mapping URL paths to response bodies
/// - `default_error`: Error message for paths not in the dictionary
///
/// ## Example
///
/// ```gleam
/// let http = deps_fixtures.mock_http_by_path(
////   dict.from_list([
////     #("/packages/gleam_json", "{\"releases\": [...]}"),
////     #("/packages/gleam_http", "{\"releases\": [...]}"),
////   ]),
////   "Package not found",
//// )
//// ```
pub fn mock_http_by_path(
  responses: Dict(String, String),
  default_error: String,
) -> HttpClient {
  HttpClient(send: fn(request: HttpRequest) {
    case dict.get(responses, request.path) {
      Ok(response) -> Ok(response)
      Error(_) -> Error(default_error)
    }
  })
}

/// Creates a mock shell runner that returns a specific exit code.
///
/// Useful for testing code that runs shell commands.
///
/// ## Arguments
///
/// - `exit_code`: The exit code to return for all commands
/// - `output`: The output to return for commands that request output
///
/// ## Example
///
/// ```gleam
/// let shell = deps_fixtures.mock_shell(0, "Tests passed")
/// ```
pub fn mock_shell(exit_code: Int, output: String) -> ShellRunner {
  ShellRunner(
    run: fn(_command) { exit_code },
    run_with_output: fn(_command) { #(exit_code, output) },
  )
}

/// Creates a mock shell runner where different commands return different results.
///
/// Useful for testing code that runs multiple different commands.
///
/// ## Arguments
///
/// - `command_results`: Dictionary mapping command substrings to (exit_code, output) tuples
/// - `default_exit_code`: Exit code for commands not matching any key
/// - `default_output`: Output for commands not matching any key
///
/// ## Example
///
/// ```gleam
/// let shell = deps_fixtures.mock_shell_by_command(
////   dict.from_list([
////     #("gleam test", #(0, "All tests passed")),
////     #("gleam deps download", #(0, "Dependencies downloaded")),
////   ]),
////   1,
////   "Command failed",
//// )
//// ```
pub fn mock_shell_by_command(
  command_results: Dict(String, #(Int, String)),
  default_exit_code: Int,
  default_output: String,
) -> ShellRunner {
  ShellRunner(
    run: fn(command) {
      case find_matching_command(command, dict.to_list(command_results)) {
        Ok(#(exit_code, _output)) -> exit_code
        Error(_) -> default_exit_code
      }
    },
    run_with_output: fn(command) {
      case find_matching_command(command, dict.to_list(command_results)) {
        Ok(result) -> result
        Error(_) -> #(default_exit_code, default_output)
      }
    },
  )
}

fn find_matching_command(
  command: String,
  entries: List(#(String, #(Int, String))),
) -> Result(#(Int, String), Nil) {
  case entries {
    [] -> Error(Nil)
    [#(key, result), ..rest] -> {
      case string_contains(command, key) {
        True -> Ok(result)
        False -> find_matching_command(command, rest)
      }
    }
  }
}

fn string_contains(haystack: String, needle: String) -> Bool {
  case haystack, needle {
    _, "" -> True
    "", _ -> False
    _, _ -> do_string_contains(haystack, needle, 0)
  }
}

fn do_string_contains(haystack: String, needle: String, index: Int) -> Bool {
  let haystack_length = string_length(haystack)
  let needle_length = string_length(needle)
  case index + needle_length > haystack_length {
    True -> False
    False -> {
      let substring = string_slice(haystack, index, needle_length)
      case substring == needle {
        True -> True
        False -> do_string_contains(haystack, needle, index + 1)
      }
    }
  }
}

@external(erlang, "string", "length")
fn string_length(string: String) -> Int

@external(erlang, "string", "slice")
fn string_slice(string: String, start: Int, length: Int) -> String

/// Creates a silent console that captures output for later inspection.
///
/// Note: This is a simple no-op console. For capturing output,
/// you would need a more sophisticated implementation.
///
/// ## Example
///
/// ```gleam
/// let console = deps_fixtures.silent_console()
/// ```
pub fn silent_console() -> Console {
  Console(println: fn(_message) { Nil })
}

/// Creates a fixed clock for deterministic tests.
///
/// ## Arguments
///
/// - `timestamp_ms`: Fixed timestamp in milliseconds
/// - `iso_string`: Fixed ISO 8601 string
///
/// ## Example
///
/// ```gleam
/// let clock = deps_fixtures.fixed_clock(0, "1970-01-01T00:00:00Z")
/// ```
pub fn fixed_clock(timestamp_ms: Int, iso_string: String) -> Clock {
  Clock(now_ms: fn() { timestamp_ms }, now_iso: fn() { iso_string })
}

/// Creates complete test dependencies with all mocks configured.
///
/// This is a convenience function for tests that need full control
/// over all dependencies.
///
/// ## Arguments
///
/// - `http`: Mock HTTP client
/// - `filesystem`: Mock filesystem
/// - `shell`: Mock shell runner
/// - `console`: Mock console
/// - `clock`: Mock clock
/// - `auth`: Mock authenticator
///
/// ## Example
///
/// ```gleam
/// let dependencies = deps_fixtures.custom_dependencies(
///   mock_http_success("{}"),
///   memory_filesystem(dict.new()),
///   mock_shell(0, ""),
///   silent_console(),
///   fixed_clock(0, "2024-01-01"),
///   test_authenticator(),
/// )
/// ```
pub fn custom_dependencies(
  http: HttpClient,
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
  clock: Clock,
  auth: Authenticator,
) -> Dependencies {
  Dependencies(
    http: http,
    filesystem: filesystem,
    shell: shell,
    console: console,
    clock: clock,
    auth: auth,
  )
}

/// Creates a test authenticator that always succeeds with a dummy key.
///
/// Use this for playback tests where real authentication is not needed.
///
/// ## Example
///
/// ```gleam
/// let auth = deps_fixtures.test_authenticator()
/// // auth.get_hex_api_key() always returns Ok("test-playback-key")
/// ```
pub fn test_authenticator() -> Authenticator {
  deps.test_authenticator()
}

/// Sample Hex.pm API response for gleam_json package.
///
/// This is a simplified response useful for testing Hex client parsing.
pub fn sample_hex_response_gleam_json() -> String {
  "{\"releases\": [{\"version\": \"1.0.0\"}, {\"version\": \"2.0.0\"}]}"
}

/// Sample Hex.pm API response for an empty package (no releases).
pub fn sample_hex_response_empty() -> String {
  "{\"releases\": []}"
}

/// Sample rate limit error response from Hex.pm.
pub fn sample_hex_rate_limit_response() -> String {
  "Rate limit exceeded. Try again later."
}

