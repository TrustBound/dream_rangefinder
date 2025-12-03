//// Fixtures for project tests with isolated temporary directories.
////
//// Each test that modifies files should use its own temp directory
//// to ensure test isolation and prevent race conditions.

import gleam/int
import simplifile

const base_temp_path = "test/fixtures/project/temp"

const source_gleam_toml = "test/fixtures/project/valid_project/gleam.toml"

const source_manifest = "test/fixtures/project/valid_project/manifest.toml"

/// Create an isolated temp directory with gleam.toml and manifest.toml.
/// Returns the path to the temp directory.
/// Caller must call cleanup_temp_directory when done.
pub fn create_temp_project(test_id: String) -> String {
  let temp_path = base_temp_path <> "/" <> test_id

  // Create the directory
  let _ = simplifile.create_directory_all(temp_path)

  // Copy gleam.toml
  let assert Ok(gleam_content) = simplifile.read(source_gleam_toml)
  let _ = simplifile.write(temp_path <> "/gleam.toml", gleam_content)

  // Copy manifest.toml
  let assert Ok(manifest_content) = simplifile.read(source_manifest)
  let _ = simplifile.write(temp_path <> "/manifest.toml", manifest_content)

  temp_path
}

/// Generate a unique test ID based on a counter.
/// Call this at the start of each test to get a unique ID.
pub fn unique_id(prefix: String) -> String {
  // Use erlang:unique_integer for true uniqueness across parallel tests
  let unique = erlang_unique_integer()
  prefix <> "_" <> int.to_string(unique)
}

@external(erlang, "erlang", "unique_integer")
fn erlang_unique_integer() -> Int

/// Clean up a temp directory created by create_temp_project.
pub fn cleanup_temp_directory(temp_path: String) -> Nil {
  let _ = simplifile.delete(temp_path)
  Nil
}

/// Ensure the base temp directory exists and is clean at test suite start.
pub fn ensure_temp_base_clean() -> Nil {
  let _ = simplifile.delete(base_temp_path)
  let _ = simplifile.create_directory_all(base_temp_path)
  Nil
}
