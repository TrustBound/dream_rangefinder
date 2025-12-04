//// Script to record Hex.pm API responses for test fixtures.
////
//// This script makes real HTTP requests to Hex.pm and records the responses
//// as JSON files in `test/fixtures/hex_recordings/`. These recordings can
//// then be played back in tests without network access.
////
//// ## Usage
////
//// Run this script when you need to update test fixtures:
////
//// ```bash
//// gleam run -m test/record_hex_fixtures
//// ```
////
//// **Requires**: HEX_API_KEY environment variable to be set.

import dream_rangefinder/deps
import dream_rangefinder/hex_client
import gleam/io

/// Packages to record responses for.
/// These are common packages used in Gleam projects that make good test fixtures.
const packages_to_record = [
  "gleam_stdlib", "gleam_json", "gleam_http", "gleam_otp", "gleam_erlang",
]

/// Entry point for recording script.
pub fn main() {
  io.println("Recording Hex.pm API responses for test fixtures...")
  io.println("======================================")
  io.println("")

  let recordings_dir = "test/fixtures/hex_recordings"

  case deps.with_http_recording(recordings_dir) {
    Ok(dependencies) -> {
      record_packages(packages_to_record, dependencies)
      io.println("")
      io.println("Recording complete!")
      io.println("Recordings saved to: " <> recordings_dir)
    }
    Error(error) -> {
      io.println("Failed to start recorder: " <> error)
    }
  }
}

fn record_packages(
  packages: List(String),
  dependencies: deps.Dependencies,
) -> Nil {
  case packages {
    [] -> Nil
    [package, ..rest] -> {
      io.println("Recording: " <> package)
      let _ = hex_client.fetch_versions(package, dependencies)
      record_packages(rest, dependencies)
    }
  }
}

