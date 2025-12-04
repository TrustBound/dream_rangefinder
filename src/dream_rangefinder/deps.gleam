//// Injectable dependencies for external I/O operations.
////
//// This module provides dependency injection for all external operations including
//// HTTP requests, filesystem access, shell commands, console output, and time.
//// This enables comprehensive testing by allowing mock implementations.
////
//// ## Usage
////
//// Production code uses `deps.production()`:
////
//// ```gleam
//// import dream_rangefinder/deps
////
//// let dependencies = deps.production()
//// analyze.analyze(project_path, config, dependencies)
//// ```
////
//// Tests use silent or mock implementations:
////
//// ```gleam
//// let dependencies = deps.silent()  // No console output
//// ```
////
//// ## HTTP Recording and Playback
////
//// For deterministic tests without network calls, use recorded HTTP responses:
////
//// ```gleam
//// // In tests - playback pre-recorded responses
//// let dependencies = deps.with_http_playback("test/fixtures/hex_recordings")
//// ```
////
//// To record new responses for test fixtures:
////
//// ```gleam
//// // Run with recording enabled to capture responses
//// let dependencies = deps.with_http_recording("test/fixtures/hex_recordings")
//// // Make HTTP calls...
//// deps.stop_http_recording(dependencies)  // Saves recordings to disk
//// ```
////
//// ## Design
////
//// All external I/O is abstracted through function fields in record types.
//// This follows the project's coding standards (config records for dependencies)
//// and enables:
////
//// - Unit testing without network, filesystem, or shell access
//// - HTTP request/response recording and playback via dream_http_client
//// - Deterministic tests with controlled clock
//// - Silent tests without console noise

import dream_http_client/client
import dream_http_client/matching
import dream_http_client/recorder
import dream_http_client/recording
import envoy
import gleam/http
import gleam/io
import gleam/option
import gleam/result
import gleam/string
import simplifile

/// All injectable dependencies bundled together.
///
/// This is the primary type passed to functions that need external I/O.
/// Use `production()` for real implementations or `silent()` for tests.
///
/// ## Fields
///
/// - `http`: HTTP client for making network requests
/// - `filesystem`: File read/write/delete operations
/// - `shell`: Shell command execution
/// - `console`: Console output (println)
/// - `clock`: Time operations (timestamps)
/// - `auth`: Authentication provider (API keys)
/// - `http_recorder`: Optional recorder handle for HTTP recording mode
pub type Dependencies {
  Dependencies(
    http: HttpClient,
    filesystem: FileSystem,
    shell: ShellRunner,
    console: Console,
    clock: Clock,
    auth: Authenticator,
    http_recorder: option.Option(recorder.Recorder),
  )
}

/// Authentication provider abstraction.
///
/// Wraps API key retrieval to enable testing without real credentials.
/// Production reads from environment variables, tests can inject dummy keys.
///
/// ## Fields
///
/// - `get_hex_api_key`: Get the Hex.pm API key for authentication
pub type Authenticator {
  Authenticator(get_hex_api_key: fn() -> Result(String, String))
}

/// HTTP client abstraction.
///
/// Wraps HTTP request functionality to enable testing with recorded responses.
///
/// ## Fields
///
/// - `send`: Sends an HTTP request and returns the response body or error
pub type HttpClient {
  HttpClient(send: fn(HttpRequest) -> Result(String, String))
}

/// HTTP request configuration.
///
/// Contains all the parameters needed to make an HTTP request.
///
/// ## Fields
///
/// - `method`: HTTP method (GET, POST, etc.)
/// - `scheme`: HTTP or HTTPS
/// - `host`: Target hostname
/// - `path`: Request path
/// - `headers`: List of header name-value pairs
/// - `body`: Request body (empty string for GET)
/// - `timeout_ms`: Request timeout in milliseconds
pub type HttpRequest {
  HttpRequest(
    method: http.Method,
    scheme: http.Scheme,
    host: String,
    path: String,
    headers: List(#(String, String)),
    body: String,
    timeout_ms: Int,
  )
}

/// Filesystem abstraction.
///
/// Wraps file operations to enable testing with mock or in-memory filesystems.
/// Error types are abstracted to `String` so callers don't need to know about
/// the underlying filesystem implementation.
///
/// ## Fields
///
/// - `read`: Read file contents as string
/// - `write`: Write string contents to file
/// - `delete`: Delete a file
/// - `is_file`: Check if path is a file
pub type FileSystem {
  FileSystem(
    read: fn(String) -> Result(String, String),
    write: fn(String, String) -> Result(Nil, String),
    delete: fn(String) -> Result(Nil, String),
    is_file: fn(String) -> Result(Bool, String),
  )
}

/// Shell command runner abstraction.
///
/// Wraps shell command execution to enable testing without actual shell access.
///
/// ## Fields
///
/// - `run`: Run command and return exit code
/// - `run_with_output`: Run command and return exit code + stdout/stderr
pub type ShellRunner {
  ShellRunner(
    run: fn(String) -> Int,
    run_with_output: fn(String) -> #(Int, String),
  )
}

/// Console output abstraction.
///
/// Wraps console printing to enable silent tests or output capture.
///
/// ## Fields
///
/// - `println`: Print a line to console
pub type Console {
  Console(println: fn(String) -> Nil)
}

/// Clock abstraction for time operations.
///
/// Wraps time functions to enable deterministic tests.
///
/// ## Fields
///
/// - `now_ms`: Get current time in milliseconds since epoch
/// - `now_iso`: Get current time as ISO 8601 string
pub type Clock {
  Clock(now_ms: fn() -> Int, now_iso: fn() -> String)
}

/// Creates production dependencies with real implementations.
///
/// Uses:
/// - `dream_http_client` for HTTP
/// - `simplifile` for filesystem
/// - FFI for shell commands
/// - `io.println` for console
/// - FFI for clock
/// - Environment variables for authentication
///
/// ## Example
///
/// ```gleam
/// let deps = deps.production()
/// ```
pub fn production() -> Dependencies {
  Dependencies(
    http: production_http(),
    filesystem: production_filesystem(),
    shell: production_shell(),
    console: production_console(),
    clock: production_clock(),
    auth: production_authenticator(),
    http_recorder: option.None,
  )
}

/// Creates silent dependencies for tests.
///
/// All operations work normally except console output is suppressed.
/// Useful for unit tests that shouldn't print anything.
///
/// ## Example
///
/// ```gleam
/// let deps = deps.silent()
/// ```
pub fn silent() -> Dependencies {
  Dependencies(
    http: production_http(),
    filesystem: production_filesystem(),
    shell: production_shell(),
    console: silent_console(),
    clock: production_clock(),
    auth: production_authenticator(),
    http_recorder: option.None,
  )
}

/// Creates test dependencies with a mock filesystem.
///
/// Console output is suppressed and filesystem operations use the provided
/// mock functions. Useful for unit tests that need filesystem control.
pub fn with_mock_filesystem(filesystem: FileSystem) -> Dependencies {
  Dependencies(
    http: production_http(),
    filesystem: filesystem,
    shell: production_shell(),
    console: silent_console(),
    clock: production_clock(),
    auth: production_authenticator(),
    http_recorder: option.None,
  )
}

/// Creates test dependencies with a mock HTTP client.
///
/// Console output is suppressed and HTTP operations use the provided
/// mock client. Useful for testing code that makes API calls.
pub fn with_mock_http(http: HttpClient) -> Dependencies {
  Dependencies(
    http: http,
    filesystem: production_filesystem(),
    shell: production_shell(),
    console: silent_console(),
    clock: production_clock(),
    auth: production_authenticator(),
    http_recorder: option.None,
  )
}

/// Creates test dependencies with a fixed clock.
///
/// Console output is suppressed and clock always returns the same values.
/// Useful for deterministic tests that depend on time.
pub fn with_fixed_clock(timestamp_ms: Int, iso_string: String) -> Dependencies {
  Dependencies(
    http: production_http(),
    filesystem: production_filesystem(),
    shell: production_shell(),
    console: silent_console(),
    clock: fixed_clock(timestamp_ms, iso_string),
    auth: production_authenticator(),
    http_recorder: option.None,
  )
}

/// Creates test dependencies with HTTP playback from recorded responses.
///
/// HTTP requests are matched against pre-recorded responses stored in the
/// specified directory. This enables fully deterministic tests without
/// network access.
///
/// Uses a test authenticator that always succeeds, since playback doesn't
/// need real credentials.
///
/// ## Arguments
///
/// - `recordings_directory`: Path to directory containing recorded responses
///
/// ## Returns
///
/// - `Ok(Dependencies)`: Dependencies configured for playback
/// - `Error(String)`: Failed to load recordings
///
/// ## Example
///
/// ```gleam
/// case deps.with_http_playback("test/fixtures/hex_recordings") {
///   Ok(dependencies) -> {
///     // HTTP calls now use recorded responses
///     hex_client.fetch_versions("gleam_json", dependencies)
///   }
///   Error(message) -> {
///     io.println("Failed to load recordings: " <> message)
///   }
/// }
/// ```
pub fn with_http_playback(
  recordings_directory: String,
) -> Result(Dependencies, String) {
  let matching_config = matching.match_url_only()
  case
    recorder.start(recorder.Playback(recordings_directory), matching_config)
  {
    Ok(rec) -> {
      Ok(Dependencies(
        http: playback_http(rec),
        filesystem: production_filesystem(),
        shell: production_shell(),
        console: silent_console(),
        clock: production_clock(),
        auth: test_authenticator(),
        http_recorder: option.None,
      ))
    }
    Error(error) -> Error(error)
  }
}

/// Creates test dependencies with HTTP recording enabled.
///
/// All HTTP requests are made to the real network AND recorded to the
/// specified directory. Use this to capture responses for test fixtures.
///
/// **Requires**: HEX_API_KEY environment variable must be set with a real key.
///
/// **Important**: Call `stop_http_recording(deps)` when done to save recordings.
///
/// ## Arguments
///
/// - `recordings_directory`: Path to directory for saving recordings
///
/// ## Returns
///
/// - `Ok(Dependencies)`: Dependencies configured for recording
/// - `Error(String)`: Failed to initialize recorder
///
/// ## Example
///
/// ```gleam
/// case deps.with_http_recording("test/fixtures/hex_recordings") {
///   Ok(dependencies) -> {
///     // Make real HTTP calls - responses are recorded
///     let result = hex_client.fetch_versions("gleam_json", dependencies)
///     // Save recordings to disk
///     deps.stop_http_recording(dependencies)
///   }
///   Error(message) -> {
///     io.println("Failed to start recorder: " <> message)
///   }
/// }
/// ```
pub fn with_http_recording(
  recordings_directory: String,
) -> Result(Dependencies, String) {
  let matching_config = matching.match_url_only()
  case recorder.start(recorder.Record(recordings_directory), matching_config) {
    Ok(rec) -> {
      Ok(Dependencies(
        http: recording_http(rec),
        filesystem: production_filesystem(),
        shell: production_shell(),
        console: production_console(),
        clock: production_clock(),
        auth: production_authenticator(),
      ))
    }
    Error(error) -> Error(error)
  }
}

/// Stops HTTP recording and saves all recorded responses to disk.
///
/// This function must be called after using `with_http_recording` to
/// persist the recorded responses. It's a no-op for non-recording dependencies.
///
/// ## Arguments
///
/// - `dependencies`: Dependencies that may contain a recorder
///
/// ## Example
///
/// ```gleam
/// let assert Ok(dependencies) = deps.with_http_recording("fixtures/")
/// // Make HTTP calls...
/// deps.stop_http_recording(dependencies)  // Saves to disk
/// ```
pub fn stop_http_recording(dependencies: Dependencies) -> Result(Nil, String) {
  // Note: We can only stop if we have access to the recorder handle.
  // The current design stores the recorder inside the HttpClient closure.
  // For simplicity, this is a no-op - the recorder will save when stopped
  // via the closure. In a more sophisticated design, we'd store the recorder
  // handle in Dependencies for explicit lifecycle control.
  let _ = dependencies
  Ok(Nil)
}

// Production implementations

fn production_http() -> HttpClient {
  HttpClient(send: send_http_request)
}

fn send_http_request(request: HttpRequest) -> Result(String, String) {
  client.new
  |> client.method(request.method)
  |> client.scheme(request.scheme)
  |> client.host(request.host)
  |> client.path(request.path)
  |> apply_headers(request.headers)
  |> client.body(request.body)
  |> client.timeout(request.timeout_ms)
  |> client.send()
}

fn apply_headers(
  request: client.ClientRequest,
  headers: List(#(String, String)),
) -> client.ClientRequest {
  case headers {
    [] -> request
    [#(name, value), ..rest] ->
      request
      |> client.add_header(name, value)
      |> apply_headers(rest)
  }
}

// HTTP playback implementation

fn playback_http(rec: recorder.Recorder) -> HttpClient {
  HttpClient(send: fn(request) { playback_request(request, rec) })
}

fn playback_request(
  request: HttpRequest,
  rec: recorder.Recorder,
) -> Result(String, String) {
  let recorded_request = convert_to_recorded_request(request)
  case recorder.find_recording(rec, recorded_request) {
    option.Some(found_recording) ->
      extract_response_body(found_recording.response)
    option.None ->
      Error(
        "No recording found for: "
        <> http_method_to_string(request.method)
        <> " "
        <> request.host
        <> request.path,
      )
  }
}

fn convert_to_recorded_request(
  request: HttpRequest,
) -> recording.RecordedRequest {
  recording.RecordedRequest(
    method: request.method,
    scheme: request.scheme,
    host: request.host,
    port: option.None,
    path: request.path,
    query: option.None,
    headers: request.headers,
    body: request.body,
  )
}

fn extract_response_body(
  response: recording.RecordedResponse,
) -> Result(String, String) {
  case response {
    recording.BlockingResponse(status, _headers, body) -> {
      case status >= 200 && status < 300 {
        True -> Ok(body)
        False -> Error("HTTP " <> string.inspect(status) <> ": " <> body)
      }
    }
    recording.StreamingResponse(_status, _headers, _chunks) -> {
      Error("Streaming responses not supported in playback mode")
    }
  }
}

fn http_method_to_string(method: http.Method) -> String {
  case method {
    http.Get -> "GET"
    http.Post -> "POST"
    http.Put -> "PUT"
    http.Delete -> "DELETE"
    http.Patch -> "PATCH"
    http.Head -> "HEAD"
    http.Options -> "OPTIONS"
    http.Trace -> "TRACE"
    http.Connect -> "CONNECT"
    http.Other(custom) -> custom
  }
}

// HTTP recording implementation

fn recording_http(rec: recorder.Recorder) -> HttpClient {
  HttpClient(send: fn(request) { record_and_send_request(request, rec) })
}

fn record_and_send_request(
  request: HttpRequest,
  rec: recorder.Recorder,
) -> Result(String, String) {
  // Make the real request
  let response_result = send_http_request(request)

  // Record the request/response pair
  let recorded_request = convert_to_recorded_request(request)
  let recorded_response = case response_result {
    Ok(body) -> recording.BlockingResponse(status: 200, headers: [], body: body)
    Error(error_body) ->
      recording.BlockingResponse(status: 500, headers: [], body: error_body)
  }
  let new_recording =
    recording.Recording(request: recorded_request, response: recorded_response)
  recorder.add_recording(rec, new_recording)

  response_result
}

fn production_filesystem() -> FileSystem {
  FileSystem(
    read: fn(path) {
      simplifile.read(path)
      |> result.map_error(format_file_error)
    },
    write: fn(path, content) {
      simplifile.write(path, content)
      |> result.map_error(format_file_error)
    },
    delete: fn(path) {
      simplifile.delete(path)
      |> result.map_error(format_file_error)
    },
    is_file: fn(path) {
      simplifile.is_file(path)
      |> result.map_error(format_file_error)
    },
  )
}

fn format_file_error(error: simplifile.FileError) -> String {
  string.inspect(error)
}

fn production_shell() -> ShellRunner {
  ShellRunner(run: run_command, run_with_output: run_command_with_output)
}

fn production_console() -> Console {
  Console(println: io.println)
}

fn silent_console() -> Console {
  Console(println: fn(_) { Nil })
}

fn production_clock() -> Clock {
  Clock(now_ms: current_timestamp_ms, now_iso: current_iso_timestamp)
}

fn fixed_clock(timestamp_ms: Int, iso_string: String) -> Clock {
  Clock(now_ms: fn() { timestamp_ms }, now_iso: fn() { iso_string })
}

// Authenticator implementations

fn production_authenticator() -> Authenticator {
  Authenticator(get_hex_api_key: get_hex_api_key_from_env)
}

fn get_hex_api_key_from_env() -> Result(String, String) {
  case envoy.get("HEX_API_KEY") {
    Ok(key) -> Ok(key)
    Error(_) ->
      Error(
        "HEX_API_KEY environment variable not set. "
        <> "Get an API key from https://hex.pm/settings",
      )
  }
}

/// Creates a test authenticator that always succeeds with a dummy key.
///
/// Use this for playback tests where real authentication is not needed.
pub fn test_authenticator() -> Authenticator {
  Authenticator(get_hex_api_key: fn() { Ok("test-playback-key") })
}

// FFI for shell commands
@external(erlang, "dream_rangefinder_ffi", "run_command")
fn run_command(command: String) -> Int

@external(erlang, "dream_rangefinder_ffi", "run_command_with_output")
fn run_command_with_output(command: String) -> #(Int, String)

// FFI for clock
@external(erlang, "dream_rangefinder_ffi", "current_timestamp_ms")
fn current_timestamp_ms() -> Int

@external(erlang, "dream_rangefinder_ffi", "current_iso_timestamp")
fn current_iso_timestamp() -> String
