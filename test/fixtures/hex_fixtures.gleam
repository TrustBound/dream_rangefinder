//// Fixtures and helpers for integration testing with HTTP recording/playback.
////
//// This module provides utilities for integration tests that need real HTTP
//// responses from Hex.pm. Tests run in three modes:
////
//// - **Playback**: Default when recordings exist. Replays responses for fast tests.
//// - **Passthrough**: Default when no recordings. Hits real Hex.pm API.
//// - **Record**: Makes real calls and saves responses. Use to update fixtures.
////
//// ## Recording New Fixtures
////
//// Set `RECORD_MODE=true` and `HEX_API_KEY=your_key` to record:
////
//// ```bash
//// RECORD_MODE=true HEX_API_KEY=your_key gleam test
//// ```
////
//// API keys are automatically scrubbed from recordings.

import dream_http_client/client
import dream_http_client/matching
import dream_http_client/recorder
import dream_rangefinder/types.{
  type Console, type FileSystem, type ShellRunner, Console, FileSystem,
  ShellRunner,
}
import envoy
import gleam/dict
import gleam/http
import gleam/result as gleam_result
import gleam/string
import simplifile

/// Placeholder used in recordings instead of real API keys.
pub const api_key_placeholder = "SCRUBBED_API_KEY"

/// Path to the recorded HTTP responses.
pub const recordings_path = "test/fixtures/hex_recordings"

/// Path to the recordings JSON file.
pub const recordings_file = "test/fixtures/hex_recordings/recordings.json"

/// Check if we're in record mode (RECORD_MODE=true environment variable).
pub fn is_record_mode() -> Bool {
  case envoy.get("RECORD_MODE") {
    Ok("true") -> True
    Ok("1") -> True
    _ -> False
  }
}

/// Check if recordings file exists.
pub fn has_recordings() -> Bool {
  case simplifile.is_file(recordings_file) {
    Ok(True) -> True
    _ -> False
  }
}

/// Context for integration tests with HTTP client and cleanup function.
pub type IntegrationContext {
  IntegrationContext(
    http_client: client.ClientRequest,
    recorder: recorder.Recorder,
    api_key: String,
  )
}

/// Creates an HTTP client configured for either recording or playback.
///
/// In playback mode: Replays from `test/fixtures/hex_recordings/recordings.json`
/// In record mode: Makes real calls to Hex.pm and records responses
///
/// Returns error if:
/// - In record mode but HEX_API_KEY not set
/// - Recorder fails to start
pub fn create_integration_context() -> Result(IntegrationContext, String) {
  case is_record_mode() {
    True -> create_recording_context()
    False -> create_playback_context()
  }
}

/// Stops the recorder and scrubs API keys from recordings if in record mode.
pub fn cleanup_context(context: IntegrationContext) -> Nil {
  case recorder.stop(context.recorder) {
    Ok(_) -> {
      // Only scrub if we were recording (api_key is real, not placeholder)
      case context.api_key != api_key_placeholder {
        True -> {
          let recordings_file = recordings_path <> "/recordings.json"
          let _ =
            scrub_api_keys(
              recordings_file,
              context.api_key,
              api_key_placeholder,
            )
          Nil
        }
        False -> Nil
      }
    }
    Error(_) -> Nil
  }
}

fn create_recording_context() -> Result(IntegrationContext, String) {
  use api_key <- gleam_result.try(
    envoy.get("HEX_API_KEY")
    |> gleam_result.map_error(fn(_) {
      "HEX_API_KEY environment variable required for record mode"
    }),
  )

  use hex_recorder <- gleam_result.try(
    recorder.start(recorder.Record(recordings_path), matching.match_url_only())
    |> gleam_result.map_error(fn(error) {
      "Failed to start recorder: " <> error
    }),
  )

  let http_client =
    client.new
    |> client.scheme(http.Https)
    |> client.host("hex.pm")
    |> client.add_header("authorization", api_key)
    |> client.recorder(hex_recorder)

  Ok(IntegrationContext(
    http_client: http_client,
    recorder: hex_recorder,
    api_key: api_key,
  ))
}

fn create_playback_context() -> Result(IntegrationContext, String) {
  case has_recordings() {
    True -> create_playback_from_recordings()
    False -> create_passthrough_context()
  }
}

fn create_playback_from_recordings() -> Result(IntegrationContext, String) {
  use hex_recorder <- gleam_result.try(
    recorder.start(
      recorder.Playback(recordings_path),
      matching.match_url_only(),
    )
    |> gleam_result.map_error(fn(error) {
      "Failed to start playback: " <> error
    }),
  )

  let http_client =
    client.new
    |> client.scheme(http.Https)
    |> client.host("hex.pm")
    |> client.add_header("authorization", api_key_placeholder)
    |> client.recorder(hex_recorder)

  Ok(IntegrationContext(
    http_client: http_client,
    recorder: hex_recorder,
    api_key: api_key_placeholder,
  ))
}

fn create_passthrough_context() -> Result(IntegrationContext, String) {
  // No recordings - need real API key to hit Hex.pm
  use api_key <- gleam_result.try(
    envoy.get("HEX_API_KEY")
    |> gleam_result.map_error(fn(_) {
      "No recordings found and HEX_API_KEY not set. Either:\n"
      <> "  1. Run with RECORD_MODE=true HEX_API_KEY=your_key to create recordings\n"
      <> "  2. Set HEX_API_KEY to run tests against real Hex.pm"
    }),
  )

  use hex_recorder <- gleam_result.try(
    recorder.start(recorder.Passthrough, matching.match_url_only())
    |> gleam_result.map_error(fn(error) {
      "Failed to start passthrough: " <> error
    }),
  )

  let http_client =
    client.new
    |> client.scheme(http.Https)
    |> client.host("hex.pm")
    |> client.add_header("authorization", api_key)
    |> client.recorder(hex_recorder)

  Ok(IntegrationContext(
    http_client: http_client,
    recorder: hex_recorder,
    api_key: api_key,
  ))
}

fn scrub_api_keys(
  file_path: String,
  real_api_key: String,
  placeholder: String,
) -> Result(Nil, String) {
  use content <- gleam_result.try(
    simplifile.read(file_path)
    |> gleam_result.map_error(fn(_) { "Could not read recordings file" }),
  )

  let scrubbed_content = string.replace(content, real_api_key, placeholder)

  simplifile.write(file_path, scrubbed_content)
  |> gleam_result.map_error(fn(_) { "Could not write scrubbed recordings" })
}

// =============================================================================
// Test Environment Fixtures
// =============================================================================

/// Complete test environment with HTTP client, filesystem, and shell.
pub type TestEnvironment {
  TestEnvironment(
    context: IntegrationContext,
    filesystem: FileSystem,
    shell: ShellRunner,
  )
}

/// Creates a complete test environment with all mocked dependencies.
///
/// Use this in integration tests instead of creating individual mocks.
pub fn create_test_environment() -> Result(TestEnvironment, String) {
  use context <- gleam_result.try(create_integration_context())

  Ok(TestEnvironment(
    context: context,
    filesystem: mock_project_filesystem(),
    shell: mock_passing_shell(),
  ))
}

/// Cleans up the test environment.
pub fn cleanup_test_environment(environment: TestEnvironment) -> Nil {
  cleanup_context(environment.context)
}

// =============================================================================
// Mock Filesystem Fixtures
// =============================================================================

/// Creates a mock filesystem with a valid test project.
///
/// The project has:
/// - `./test-project/gleam.toml` with gleam_stdlib dependency
/// - `./test-project/manifest.toml` with resolved versions
pub fn mock_project_filesystem() -> FileSystem {
  let gleam_toml =
    "
name = \"test_project\"
version = \"1.0.0\"

[dependencies]
gleam_stdlib = \">= 0.30.0\"
"

  let manifest_toml =
    "
[packages]
gleam_stdlib = { version = \"0.34.0\", source = \"hex\" }
"

  let files =
    dict.new()
    |> dict.insert("./test-project/gleam.toml", gleam_toml)
    |> dict.insert("./test-project/manifest.toml", manifest_toml)
    |> dict.insert("./test-project/gleam.toml.backup", "")
    |> dict.insert("./test-project/manifest.toml.backup", "")

  FileSystem(
    read: fn(path) {
      case dict.get(files, path) {
        Ok(content) -> Ok(content)
        Error(_) -> Error("File not found: " <> path)
      }
    },
    write: fn(_path, _content) { Ok(Nil) },
    delete: fn(_path) { Ok(Nil) },
    is_file: fn(path) { Ok(dict.has_key(files, path)) },
  )
}

// =============================================================================
// Mock Shell Fixtures
// =============================================================================

/// Creates a mock shell that always passes tests.
pub fn mock_passing_shell() -> ShellRunner {
  ShellRunner(run: fn(_command) { 0 }, run_with_output: fn(_command) {
    #(0, "Tests passed")
  })
}

/// Creates a mock shell that always fails tests.
pub fn mock_failing_shell() -> ShellRunner {
  ShellRunner(run: fn(_command) { 1 }, run_with_output: fn(_command) {
    #(1, "Tests failed")
  })
}

/// Creates a mock shell that panics if called.
///
/// Use this to verify that shell is NOT called (e.g., resolve_only mode).
pub fn mock_panic_shell() -> ShellRunner {
  ShellRunner(
    run: fn(_command) { panic as "Shell should not be called" },
    run_with_output: fn(_command) { panic as "Shell should not be called" },
  )
}

// =============================================================================
// Mock Console Fixtures
// =============================================================================

/// Creates a silent console that discards all output.
pub fn silent_console() -> Console {
  Console(println: fn(_message) { Nil })
}
