//// Binary search tester for finding compatible version ranges.
////
//// This module provides the core testing functionality for Dream Rangefinder.
//// It uses binary search algorithms to efficiently find the lowest and highest
//// compatible versions of each dependency, minimizing the number of tests needed.
////
//// ## How It Works
////
//// The tester modifies the project's `gleam.toml` to pin a specific version of
//// a dependency, then runs `gleam deps download` to verify resolution and
//// `gleam test` to verify compatibility. After each test, the original files
//// are restored.
////
//// ## Rate Limiting
////
//// The tester automatically handles Hex.pm rate limiting by detecting rate limit
//// errors and waiting for the rate limit window to reset before retrying.
////
//// ## Caching
////
//// Test results are cached to avoid redundant tests when both the lowest and
//// highest compatible version searches test the same version.
////
//// ## Dependencies
////
//// All external I/O is injected via individual dependency parameters (`FileSystem`,
//// `ShellRunner`, `Console`), enabling comprehensive testing of this module.

import dream_rangefinder/types.{type Console, type FileSystem, type ShellRunner}
import dream_rangefinder/version.{type Version}
import gleam/dict.{type Dict}
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/set.{type Set}
import gleam/string
import tom

/// Maximum retries when hitting rate limit
const max_rate_limit_retries = 3

/// Wait time when rate limited (61 seconds to reset the minute window)
const rate_limit_wait_ms = 61_000

/// The result of testing a dependency's complete version range.
///
/// After testing a dependency, this type captures the discovered compatible
/// range including both the lowest and highest versions that passed all tests.
///
/// ## Fields
///
/// - `package_name`: The name of the package that was tested (e.g., "gleam_json")
/// - `current_constraint`: The original version constraint from `gleam.toml`
///   (e.g., ">= 1.0.0 and < 2.0.0")
/// - `lowest_compatible`: The lowest version that passed tests, if found.
///   Includes the resolved dependency versions at that point.
/// - `highest_compatible`: The highest version that passed tests, if found.
///   Includes the resolved dependency versions at that point.
///
/// ## Example
///
/// A successful test might produce:
///
/// ```gleam
/// TestResult(
///   package_name: "gleam_json",
///   current_constraint: ">= 1.0.0",
///   lowest_compatible: Some(VersionTestResult(
///     version: Version(1, 0, 0),
///     resolved_deps: dict.from_list([#("gleam_stdlib", "0.34.0")]),
///   )),
///   highest_compatible: Some(VersionTestResult(
///     version: Version(2, 3, 0),
///     resolved_deps: dict.from_list([#("gleam_stdlib", "0.44.0")]),
///   )),
/// )
/// ```
pub type TestResult {
  TestResult(
    package_name: String,
    current_constraint: String,
    lowest_compatible: Option(VersionTestResult),
    highest_compatible: Option(VersionTestResult),
  )
}

/// The result of testing a specific version, including all resolved dependencies.
///
/// When a version passes both dependency resolution and tests, this type captures
/// not just which version was tested, but also what versions of all other
/// dependencies were resolved to make it work.
///
/// ## Fields
///
/// - `version`: The exact version that was tested and passed
/// - `resolved_deps`: A dictionary mapping package names to the versions that
///   were resolved when testing this version. This is useful for understanding
///   what dependency combination was actually tested.
///
/// ## Why Include Resolved Dependencies?
///
/// When you pin one dependency to a specific version, the resolver may choose
/// different versions of other dependencies to satisfy all constraints. Recording
/// these resolved versions helps maintainers understand:
///
/// - What actual combination was tested
/// - How pinning one dependency affects others
/// - Whether the lowest compatible combination uses much older transitive deps
pub type VersionTestResult {
  VersionTestResult(version: Version, resolved_deps: Dict(String, String))
}

/// Information about a failed resolution attempt.
///
/// When dependency resolution fails (the versions cannot be satisfied together),
/// this type captures which version was attempted and what error message was
/// returned by the resolver.
///
/// ## Fields
///
/// - `version`: The version that was attempted but failed to resolve
/// - `error_message`: The error message from `gleam deps download`, which
///   typically explains which constraints could not be satisfied
///
/// ## Note
///
/// This type is primarily used internally for diagnostics. Most callers will
/// only see `Error(Nil)` when a version fails, with detailed error messages
/// printed to the console during testing.
pub type ResolutionFailure {
  ResolutionFailure(version: Version, error_message: String)
}

/// Tests a single version of a dependency by modifying `gleam.toml` and running tests.
///
/// This is the core testing function that verifies whether a specific version of a
/// dependency is compatible with the project. It performs the following steps:
///
/// 1. **Modify gleam.toml**: Pins the target package to the exact version being tested,
///    while opening all other dependencies to `>= 0.0.0` to give the resolver maximum
///    flexibility.
///
/// 2. **Delete manifest.toml**: Forces a fresh dependency resolution.
///
/// 3. **Run gleam deps download**: Attempts to resolve all dependencies with the
///    pinned version. If resolution fails, the version is considered incompatible.
///
/// 4. **Run gleam test**: If resolution succeeds, runs the project's test suite.
///    The version is only considered compatible if tests pass.
///
/// 5. **Restore original files**: Always restores `gleam.toml` to its original state,
///    regardless of whether the test passed or failed.
///
/// ## Rate Limiting
///
/// If Hex.pm returns a rate limit error, this function will automatically wait
/// for the rate limit window to reset (61 seconds) and retry up to 3 times.
///
/// ## Parameters
///
/// - `project_path`: Path to the project directory containing `gleam.toml`
/// - `package_name`: Name of the package to test (e.g., "gleam_json")
/// - `version_to_test`: The specific version to pin and test
/// - `original_toml`: The original content of `gleam.toml` to restore after testing
/// - `our_packages`: Set of all package names that are direct dependencies
/// - `filesystem`: Injectable file system operations
/// - `shell`: Injectable shell command runner
/// - `console`: Injectable console output
///
/// ## Returns
///
/// - `Ok(VersionTestResult)`: If the version resolves and tests pass, returns
///   the version along with all resolved dependency versions
/// - `Error(Nil)`: If resolution fails, tests fail, or an error occurs
///
/// ## Side Effects
///
/// - Modifies `gleam.toml` temporarily (always restored)
/// - Deletes `manifest.toml` (forces fresh resolution)
/// - Prints progress messages to stdout
/// - May sleep for 61+ seconds if rate limited
pub fn test_version(
  project_path: String,
  package_name: String,
  version_to_test: Version,
  original_toml: String,
  our_packages: Set(String),
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> Result(VersionTestResult, Nil) {
  test_version_with_retry(
    project_path,
    package_name,
    version_to_test,
    original_toml,
    our_packages,
    0,
    filesystem,
    shell,
    console,
  )
}

/// Context for testing a version, passed between helper functions
type TestContext {
  TestContext(
    project_path: String,
    package_name: String,
    version_to_test: Version,
    original_toml: String,
    our_packages: Set(String),
    attempt: Int,
    toml_path: String,
    manifest_path: String,
    filesystem: FileSystem,
    shell: ShellRunner,
    console: Console,
  )
}

/// Internal: test with retry logic for rate limiting
fn test_version_with_retry(
  project_path: String,
  package_name: String,
  version_to_test: Version,
  original_toml: String,
  our_packages: Set(String),
  attempt: Int,
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> Result(VersionTestResult, Nil) {
  let version_string = version.to_string(version_to_test)
  console.println(
    "  Testing " <> package_name <> " @ " <> version_string <> "...",
  )

  let context =
    TestContext(
      project_path: project_path,
      package_name: package_name,
      version_to_test: version_to_test,
      original_toml: original_toml,
      our_packages: our_packages,
      attempt: attempt,
      toml_path: project_path <> "/gleam.toml",
      manifest_path: project_path <> "/manifest.toml",
      filesystem: filesystem,
      shell: shell,
      console: console,
    )

  let modified_toml =
    modify_toml_open_ranges(
      original_toml,
      package_name,
      version_string,
      our_packages,
    )

  write_and_test_version(context, modified_toml)
}

/// Write modified TOML and proceed with testing
fn write_and_test_version(
  context: TestContext,
  modified_toml: String,
) -> Result(VersionTestResult, Nil) {
  case context.filesystem.write(context.toml_path, modified_toml) {
    Ok(_) -> run_resolution_and_tests(context)
    Error(write_error) -> handle_write_error(write_error, context.console)
  }
}

/// Handle failed TOML write
fn handle_write_error(
  write_error: String,
  console: Console,
) -> Result(VersionTestResult, Nil) {
  console.println("  Failed to write modified gleam.toml: " <> write_error)
  Error(Nil)
}

/// Delete manifest and run dependency resolution
fn run_resolution_and_tests(
  context: TestContext,
) -> Result(VersionTestResult, Nil) {
  let _ = context.filesystem.delete(context.manifest_path)
  let #(exit_code, output) =
    run_deps_download_with_output(context.project_path, context.shell)

  case exit_code == 0 {
    True -> handle_resolution_success(context)
    False -> handle_resolution_failure(context, output)
  }
}

/// Handle successful dependency resolution - run tests
fn handle_resolution_success(
  context: TestContext,
) -> Result(VersionTestResult, Nil) {
  let resolved =
    parse_manifest(
      context.project_path,
      context.our_packages,
      context.filesystem,
    )
  let test_passed = run_gleam_test(context.project_path, context.shell)
  let _ = context.filesystem.write(context.toml_path, context.original_toml)

  case test_passed {
    True ->
      Ok(VersionTestResult(
        version: context.version_to_test,
        resolved_deps: resolved,
      ))
    False -> Error(Nil)
  }
}

/// Handle failed dependency resolution - check for rate limit
fn handle_resolution_failure(
  context: TestContext,
  output: String,
) -> Result(VersionTestResult, Nil) {
  case is_rate_limited(output) {
    True -> handle_rate_limit(context)
    False -> handle_incompatible_version(context, output)
  }
}

/// Handle rate limit error - retry or fail
fn handle_rate_limit(context: TestContext) -> Result(VersionTestResult, Nil) {
  case context.attempt < max_rate_limit_retries {
    True -> retry_after_rate_limit(context)
    False -> fail_rate_limit_exceeded(context)
  }
}

/// Wait and retry after rate limit
fn retry_after_rate_limit(
  context: TestContext,
) -> Result(VersionTestResult, Nil) {
  let wait_seconds = rate_limit_wait_ms / 1000
  context.console.println(
    "    ⏳ Rate limited by Hex! Waiting "
    <> int.to_string(wait_seconds)
    <> "s for window reset (attempt "
    <> int.to_string(context.attempt + 1)
    <> "/"
    <> int.to_string(max_rate_limit_retries)
    <> ")...",
  )
  let _ = context.filesystem.write(context.toml_path, context.original_toml)
  process.sleep(rate_limit_wait_ms)

  test_version_with_retry(
    context.project_path,
    context.package_name,
    context.version_to_test,
    context.original_toml,
    context.our_packages,
    context.attempt + 1,
    context.filesystem,
    context.shell,
    context.console,
  )
}

/// Fail after exceeding rate limit retries
fn fail_rate_limit_exceeded(
  context: TestContext,
) -> Result(VersionTestResult, Nil) {
  context.console.println(
    "    ❌ Rate limit exceeded after "
    <> int.to_string(max_rate_limit_retries)
    <> " retries",
  )
  let _ = context.filesystem.write(context.toml_path, context.original_toml)
  Error(Nil)
}

/// Handle incompatible version (resolution failed, not rate limited)
fn handle_incompatible_version(
  context: TestContext,
  output: String,
) -> Result(VersionTestResult, Nil) {
  let error_summary = extract_resolution_error(output)
  context.console.println("    Deps failed to resolve: " <> error_summary)
  let _ = context.filesystem.write(context.toml_path, context.original_toml)
  Error(Nil)
}

/// Check if the error output indicates rate limiting
fn is_rate_limited(output: String) -> Bool {
  let lower = string.lowercase(output)
  string.contains(lower, "rate limit")
  || string.contains(lower, "ratelimit")
  || string.contains(lower, "too many requests")
}

/// Modify gleam.toml to pin one package and open all others
fn modify_toml_open_ranges(
  toml_content: String,
  pin_package: String,
  pin_version: String,
  our_packages: Set(String),
) -> String {
  let lines = string.split(toml_content, "\n")
  let modified_lines =
    modify_lines_for_open_ranges(
      lines,
      pin_package,
      pin_version,
      our_packages,
      [],
    )

  string.join(modified_lines, "\n")
}

/// Process lines for open ranges modification
fn modify_lines_for_open_ranges(
  remaining_lines: List(String),
  pin_package: String,
  pin_version: String,
  our_packages: Set(String),
  accumulator: List(String),
) -> List(String) {
  case remaining_lines {
    [] -> list.reverse(accumulator)
    [line, ..rest] -> {
      let modified_line =
        modify_single_line_for_open_ranges(
          line,
          pin_package,
          pin_version,
          our_packages,
        )
      modify_lines_for_open_ranges(
        rest,
        pin_package,
        pin_version,
        our_packages,
        [modified_line, ..accumulator],
      )
    }
  }
}

/// Modify a single line for open ranges
fn modify_single_line_for_open_ranges(
  line: String,
  pin_package: String,
  pin_version: String,
  our_packages: Set(String),
) -> String {
  let trimmed = string.trim(line)
  case find_package_in_line(trimmed, our_packages) {
    Some(package_name) ->
      format_dependency_line(package_name, pin_package, pin_version)
    None -> line
  }
}

/// Format a dependency line based on whether it's the pinned package
fn format_dependency_line(
  package_name: String,
  pin_package: String,
  pin_version: String,
) -> String {
  case package_name == pin_package {
    True -> package_name <> " = \"== " <> pin_version <> "\""
    False -> package_name <> " = \">= 0.0.0\""
  }
}

/// Check if a line contains a package from our set
fn find_package_in_line(
  trimmed: String,
  packages: Set(String),
) -> Option(String) {
  find_package_in_line_loop(trimmed, set.to_list(packages))
}

/// Loop helper for finding package in line
fn find_package_in_line_loop(
  trimmed: String,
  remaining_packages: List(String),
) -> Option(String) {
  case remaining_packages {
    [] -> None
    [package_name, ..rest] -> {
      case line_starts_with_package(trimmed, package_name) {
        True -> Some(package_name)
        False -> find_package_in_line_loop(trimmed, rest)
      }
    }
  }
}

/// Check if a line starts with a package name
fn line_starts_with_package(trimmed: String, package_name: String) -> Bool {
  string.starts_with(trimmed, package_name <> " ")
  || string.starts_with(trimmed, package_name <> "=")
}

/// Run gleam deps download and return exit code + output
fn run_deps_download_with_output(
  project_path: String,
  shell: ShellRunner,
) -> #(Int, String) {
  let command = "cd " <> project_path <> " && gleam deps download 2>&1"
  shell.run_with_output(command)
}

/// Extract the key error message from gleam's output
fn extract_resolution_error(output: String) -> String {
  // Look for common error patterns in gleam output
  let lines = string.split(output, "\n")

  // Find lines containing "error" or constraint messages
  let error_lines = filter_error_lines(lines, [])

  format_error_lines(error_lines)
}

/// Filter lines that contain error indicators
fn filter_error_lines(
  remaining_lines: List(String),
  accumulator: List(String),
) -> List(String) {
  case remaining_lines {
    [] -> list.reverse(accumulator)
    [line, ..rest] -> {
      let updated_accumulator = case is_error_line(line) {
        True -> [line, ..accumulator]
        False -> accumulator
      }
      filter_error_lines(rest, updated_accumulator)
    }
  }
}

/// Check if a line indicates an error
fn is_error_line(line: String) -> Bool {
  let lower = string.lowercase(line)
  string.contains(lower, "error")
  || string.contains(lower, "no package version")
  || string.contains(lower, "incompatible")
  || string.contains(lower, "constraint")
  || string.contains(lower, "requires")
  || string.contains(lower, "dependency")
}

/// Format error lines into a summary string
fn format_error_lines(error_lines: List(String)) -> String {
  case error_lines {
    [] -> "(unknown error)"
    [first, ..rest] -> {
      // Return first few error lines, cleaned up
      let relevant = list.take([first, ..rest], 3)
      relevant
      |> trim_and_filter_empty([], _)
      |> string.join(" | ")
    }
  }
}

/// Trim lines and filter out empty ones
fn trim_and_filter_empty(
  accumulator: List(String),
  remaining: List(String),
) -> List(String) {
  case remaining {
    [] -> list.reverse(accumulator)
    [line, ..rest] -> {
      let trimmed = string.trim(line)
      let updated_accumulator = case trimmed != "" {
        True -> [trimmed, ..accumulator]
        False -> accumulator
      }
      trim_and_filter_empty(updated_accumulator, rest)
    }
  }
}

/// Run gleam test in the project directory
fn run_gleam_test(project_path: String, shell: ShellRunner) -> Bool {
  let command = "cd " <> project_path <> " && gleam test 2>&1"
  let result = shell.run(command)
  result == 0
}

/// Parse manifest.toml to get resolved versions
fn parse_manifest(
  project_path: String,
  our_packages: Set(String),
  filesystem: FileSystem,
) -> Dict(String, String) {
  let manifest_path = project_path <> "/manifest.toml"
  case filesystem.read(manifest_path) {
    Ok(content) -> {
      case tom.parse(content) {
        Ok(parsed) -> extract_versions_from_manifest(parsed, our_packages)
        Error(_) -> dict.new()
      }
    }
    Error(_) -> dict.new()
  }
}

/// Extract package versions from parsed manifest
fn extract_versions_from_manifest(
  parsed: Dict(String, tom.Toml),
  our_packages: Set(String),
) -> Dict(String, String) {
  // manifest.toml has [[packages]] array with name and version fields
  // tom.get_array converts ArrayOfTables items to Table
  case tom.get_array(parsed, ["packages"]) {
    Ok(packages_array) ->
      extract_versions_loop(packages_array, our_packages, dict.new())
    Error(_) -> dict.new()
  }
}

/// Loop helper for extracting versions from manifest
fn extract_versions_loop(
  remaining_packages: List(tom.Toml),
  our_packages: Set(String),
  accumulator: Dict(String, String),
) -> Dict(String, String) {
  case remaining_packages {
    [] -> accumulator
    [package_toml, ..rest] -> {
      let updated_accumulator =
        extract_version_from_package(package_toml, our_packages, accumulator)
      extract_versions_loop(rest, our_packages, updated_accumulator)
    }
  }
}

/// Extract version from a single package entry
fn extract_version_from_package(
  package_toml: tom.Toml,
  our_packages: Set(String),
  accumulator: Dict(String, String),
) -> Dict(String, String) {
  case package_toml {
    tom.Table(package_dict) | tom.InlineTable(package_dict) ->
      extract_version_from_dict(package_dict, our_packages, accumulator)
    _ -> accumulator
  }
}

/// Extract version from package dictionary
fn extract_version_from_dict(
  package_dict: Dict(String, tom.Toml),
  our_packages: Set(String),
  accumulator: Dict(String, String),
) -> Dict(String, String) {
  case
    tom.get_string(package_dict, ["name"]),
    tom.get_string(package_dict, ["version"])
  {
    Ok(name), Ok(package_version) ->
      add_if_our_package(name, package_version, our_packages, accumulator)
    _, _ -> accumulator
  }
}

/// Add version to accumulator if package is in our set
fn add_if_our_package(
  name: String,
  package_version: String,
  our_packages: Set(String),
  accumulator: Dict(String, String),
) -> Dict(String, String) {
  case set.contains(our_packages, name) {
    True -> dict.insert(accumulator, name, package_version)
    False -> accumulator
  }
}

/// Finds the lowest compatible version using binary search.
///
/// Uses a binary search algorithm to efficiently find the oldest version of a
/// dependency that is compatible with the project. This is much faster than
/// testing every version sequentially.
///
/// ## Algorithm
///
/// 1. Sort versions in ascending order (oldest first)
/// 2. Test the middle version
/// 3. If it passes, search the lower half (there might be an older compatible version)
/// 4. If it fails, search the upper half (older versions definitely won't work)
/// 5. Continue until the lowest compatible version is found
///
/// ## Efficiency
///
/// For a package with 100 versions, binary search typically needs only 7-8 tests
/// to find the lowest compatible version, compared to potentially 100 tests with
/// linear search.
///
/// ## Parameters
///
/// - `project_path`: Path to the project directory
/// - `package_name`: Name of the package to test
/// - `versions`: List of all available versions to search through
/// - `original_toml`: Original `gleam.toml` content to restore after each test
/// - `our_packages`: Set of direct dependency package names
/// - `filesystem`: Filesystem operations
/// - `shell`: Shell command execution
/// - `console`: Console output
///
/// ## Returns
///
/// - `Some(VersionTestResult)`: The lowest version that passed tests, with resolved deps
/// - `None`: If no compatible version was found or the version list is empty
pub fn find_lowest_compatible(
  project_path: String,
  package_name: String,
  versions: List(Version),
  original_toml: String,
  our_packages: Set(String),
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> Option(VersionTestResult) {
  let sorted = version.sort_ascending(versions)

  case sorted {
    [] -> None
    _ ->
      binary_search_lowest(
        project_path,
        package_name,
        sorted,
        original_toml,
        our_packages,
        filesystem,
        shell,
        console,
      )
  }
}

/// Finds the highest compatible version using binary search.
///
/// Uses a binary search algorithm to efficiently find the newest version of a
/// dependency that is compatible with the project. This helps identify if there
/// are newer versions available that the project could upgrade to.
///
/// ## Algorithm
///
/// 1. Sort versions in ascending order (oldest first, newest last)
/// 2. Test the middle version
/// 3. If it passes, search the upper half (there might be a newer compatible version)
/// 4. If it fails, search the lower half (newer versions definitely won't work)
/// 5. Continue until the highest compatible version is found
///
/// ## Use Cases
///
/// Finding the highest compatible version helps answer questions like:
/// - "Can I upgrade to the latest version of gleam_json?"
/// - "What's the newest version of this dependency that works with my code?"
/// - "Is my project compatible with the latest releases?"
///
/// ## Parameters
///
/// - `project_path`: Path to the project directory
/// - `package_name`: Name of the package to test
/// - `versions`: List of all available versions to search through
/// - `original_toml`: Original `gleam.toml` content to restore after each test
/// - `our_packages`: Set of direct dependency package names
/// - `filesystem`: Filesystem operations
/// - `shell`: Shell command execution
/// - `console`: Console output
///
/// ## Returns
///
/// - `Some(VersionTestResult)`: The highest version that passed tests, with resolved deps
/// - `None`: If no compatible version was found or the version list is empty
pub fn find_highest_compatible(
  project_path: String,
  package_name: String,
  versions: List(Version),
  original_toml: String,
  our_packages: Set(String),
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> Option(VersionTestResult) {
  // Use ascending order (lowest at index 0, highest at end)
  // Binary search will find rightmost (highest) working version
  let sorted = version.sort_ascending(versions)

  case sorted {
    [] -> None
    _ ->
      binary_search_highest(
        project_path,
        package_name,
        sorted,
        original_toml,
        our_packages,
        filesystem,
        shell,
        console,
      )
  }
}

/// Binary search for lowest compatible version
fn binary_search_lowest(
  project_path: String,
  package_name: String,
  versions: List(Version),
  original_toml: String,
  our_packages: Set(String),
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> Option(VersionTestResult) {
  let length = list.length(versions)

  binary_search_lowest_helper(
    project_path,
    package_name,
    versions,
    original_toml,
    our_packages,
    0,
    length - 1,
    None,
    filesystem,
    shell,
    console,
  )
}

fn binary_search_lowest_helper(
  project_path: String,
  package_name: String,
  versions: List(Version),
  original_toml: String,
  our_packages: Set(String),
  low: Int,
  high: Int,
  best: Option(VersionTestResult),
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> Option(VersionTestResult) {
  case low > high {
    True -> best
    False -> {
      let mid = { low + high } / 2
      case list_get(versions, mid) {
        Some(version_at_mid) -> {
          case
            test_version(
              project_path,
              package_name,
              version_at_mid,
              original_toml,
              our_packages,
              filesystem,
              shell,
              console,
            )
          {
            Ok(result) -> {
              // This version works, try to find a lower one
              binary_search_lowest_helper(
                project_path,
                package_name,
                versions,
                original_toml,
                our_packages,
                low,
                mid - 1,
                Some(result),
                filesystem,
                shell,
                console,
              )
            }
            Error(_) -> {
              // This version doesn't work, try higher
              binary_search_lowest_helper(
                project_path,
                package_name,
                versions,
                original_toml,
                our_packages,
                mid + 1,
                high,
                best,
                filesystem,
                shell,
                console,
              )
            }
          }
        }
        None -> best
      }
    }
  }
}

/// Binary search for highest compatible version (searching in descending order)
fn binary_search_highest(
  project_path: String,
  package_name: String,
  versions: List(Version),
  original_toml: String,
  our_packages: Set(String),
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> Option(VersionTestResult) {
  let length = list.length(versions)

  binary_search_highest_helper(
    project_path,
    package_name,
    versions,
    original_toml,
    our_packages,
    0,
    length - 1,
    None,
    filesystem,
    shell,
    console,
  )
}

fn binary_search_highest_helper(
  project_path: String,
  package_name: String,
  versions: List(Version),
  original_toml: String,
  our_packages: Set(String),
  low: Int,
  high: Int,
  best: Option(VersionTestResult),
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> Option(VersionTestResult) {
  // Versions are sorted ASCENDING (lowest at index 0, highest at end)
  // We want to find the HIGHEST (rightmost) version that works
  case low > high {
    True -> best
    False -> {
      let mid = { low + high } / 2
      case list_get(versions, mid) {
        Some(version_at_mid) -> {
          case
            test_version(
              project_path,
              package_name,
              version_at_mid,
              original_toml,
              our_packages,
              filesystem,
              shell,
              console,
            )
          {
            Ok(result) -> {
              // This version works, try higher index (even higher version might work)
              binary_search_highest_helper(
                project_path,
                package_name,
                versions,
                original_toml,
                our_packages,
                mid + 1,
                high,
                Some(result),
                filesystem,
                shell,
                console,
              )
            }
            Error(_) -> {
              // This version doesn't work, try lower index (lower version might work)
              binary_search_highest_helper(
                project_path,
                package_name,
                versions,
                original_toml,
                our_packages,
                low,
                mid - 1,
                best,
                filesystem,
                shell,
                console,
              )
            }
          }
        }
        None -> best
      }
    }
  }
}

/// Get element at index from list
fn list_get(input_list: List(a), index: Int) -> Option(a) {
  case index < 0 {
    True -> None
    False -> list_get_helper(input_list, index, 0)
  }
}

fn list_get_helper(input_list: List(a), target: Int, current: Int) -> Option(a) {
  case input_list {
    [] -> None
    [head, ..tail] ->
      case current == target {
        True -> Some(head)
        False -> list_get_helper(tail, target, current + 1)
      }
  }
}

/// A cache for memoizing version test results.
///
/// When testing a dependency, both the lowest and highest compatible version
/// searches may test some of the same versions (particularly when using the
/// optimized search algorithm that tests the current version first).
///
/// This cache maps version strings to their test results, preventing redundant
/// tests and reducing both time and API calls.
///
/// ## Structure
///
/// The cache is a dictionary where:
/// - **Key**: Version string (e.g., "1.2.3")
/// - **Value**: `Ok(VersionTestResult)` if the version passed, `Error(Nil)` if it failed
///
/// ## Usage
///
/// The cache is passed through the binary search functions and updated as tests
/// are performed. When a version is encountered that's already in the cache,
/// the cached result is returned immediately without re-testing.
pub type VersionCache =
  Dict(String, Result(VersionTestResult, Nil))

/// Test a version with caching - returns result and updated cache
fn test_version_cached(
  project_path: String,
  package_name: String,
  version_to_test: Version,
  original_toml: String,
  our_packages: Set(String),
  cache: VersionCache,
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> #(Result(VersionTestResult, Nil), VersionCache) {
  let cache_key = version.to_string(version_to_test)

  case dict.get(cache, cache_key) {
    Ok(cached_result) -> {
      console.println("    (cached)")
      #(cached_result, cache)
    }
    Error(_) -> {
      let result =
        test_version(
          project_path,
          package_name,
          version_to_test,
          original_toml,
          our_packages,
          filesystem,
          shell,
          console,
        )
      let updated_cache = dict.insert(cache, cache_key, result)
      #(result, updated_cache)
    }
  }
}

/// Find lowest compatible with caching
fn binary_search_lowest_cached(
  project_path: String,
  package_name: String,
  versions: List(Version),
  original_toml: String,
  our_packages: Set(String),
  low: Int,
  high: Int,
  best: Option(VersionTestResult),
  cache: VersionCache,
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> #(Option(VersionTestResult), VersionCache) {
  case low > high {
    True -> #(best, cache)
    False -> {
      let mid = { low + high } / 2
      case list_get(versions, mid) {
        Some(version_at_mid) -> {
          let #(result, updated_cache) =
            test_version_cached(
              project_path,
              package_name,
              version_at_mid,
              original_toml,
              our_packages,
              cache,
              filesystem,
              shell,
              console,
            )
          case result {
            Ok(test_result) ->
              // This version works, try to find a lower one
              binary_search_lowest_cached(
                project_path,
                package_name,
                versions,
                original_toml,
                our_packages,
                low,
                mid - 1,
                Some(test_result),
                updated_cache,
                filesystem,
                shell,
                console,
              )
            Error(_) ->
              // This version doesn't work, try higher
              binary_search_lowest_cached(
                project_path,
                package_name,
                versions,
                original_toml,
                our_packages,
                mid + 1,
                high,
                best,
                updated_cache,
                filesystem,
                shell,
                console,
              )
          }
        }
        None -> #(best, cache)
      }
    }
  }
}

/// Tests a dependency and finds its complete compatible version range.
///
/// This is the main entry point for testing a single dependency. It uses an
/// optimized algorithm that starts from the current version and searches outward,
/// minimizing the number of tests needed to find both the lowest and highest
/// compatible versions.
///
/// ## Algorithm
///
/// The function uses different strategies depending on available information:
///
/// ### When Current Version is Known (Optimized Path)
///
/// 1. Test the current version first to confirm it works
/// 2. **For lowest**: Test the theoretical minimum (oldest version) first.
///    If it passes, we're done. If not, binary search between it and current.
/// 3. **For highest**: Test the newest version first.
///    If it passes, we're done. If not, binary search between current and it.
///
/// This optimization often reduces the number of tests significantly because:
/// - Many projects can use the oldest available version
/// - Many projects can use the newest available version
///
/// ### When Current Version is Unknown (Standard Path)
///
/// Falls back to standard binary search for both lowest and highest.
///
/// ## Parameters
///
/// - `project_path`: Path to the project directory
/// - `package_name`: Name of the package to test (e.g., "gleam_json")
/// - `current_constraint`: The version constraint from `gleam.toml` (e.g., ">= 1.0.0")
/// - `available_versions`: All versions of this package available on Hex
/// - `current_version`: The version currently resolved in `manifest.toml`, if known
/// - `original_toml`: Original `gleam.toml` content
/// - `our_packages`: Set of all direct dependency names
/// - `filesystem`: Injectable file system operations
/// - `shell`: Injectable shell command runner
/// - `console`: Injectable console output
///
/// ## Returns
///
/// A `TestResult` containing:
/// - The package name and original constraint
/// - The lowest compatible version found (if any)
/// - The highest compatible version found (if any)
///
/// ## Example Output
///
/// For a package with versions 0.1.0 through 2.0.0 where 1.0.0+ is compatible:
///
/// ```gleam
/// TestResult(
///   package_name: "example",
///   current_constraint: ">= 1.0.0",
///   lowest_compatible: Some(VersionTestResult(version: Version(1, 0, 0), ...)),
///   highest_compatible: Some(VersionTestResult(version: Version(2, 0, 0), ...)),
/// )
/// ```
pub fn test_dependency(
  project_path: String,
  package_name: String,
  current_constraint: String,
  available_versions: List(Version),
  current_version: Option(Version),
  original_toml: String,
  our_packages: Set(String),
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> TestResult {
  console.println("\n=== Testing " <> package_name <> " ===")
  console.println(
    "Available versions: " <> int.to_string(list.length(available_versions)),
  )

  let sorted = version.sort_ascending(available_versions)
  let n = list.length(sorted)

  case n {
    0 ->
      TestResult(
        package_name: package_name,
        current_constraint: current_constraint,
        lowest_compatible: None,
        highest_compatible: None,
      )
    _ -> {
      let cache = dict.new()

      // Find current version's index (if we have it)
      let current_idx = case current_version {
        Some(known_version) -> find_version_index(sorted, known_version, 0)
        None -> None
      }

      case current_idx {
        Some(idx) -> {
          // OPTIMIZED PATH: We know where the current version is
          console.println(
            "  Current version: "
            <> version.to_string(option.unwrap(
              current_version,
              version.Version(0, 0, 0),
            ))
            <> " at index "
            <> int.to_string(idx),
          )

          // Test current version first to confirm it works
          let #(current_result, updated_cache) =
            test_version_cached(
              project_path,
              package_name,
              option.unwrap(current_version, version.Version(0, 0, 0)),
              original_toml,
              our_packages,
              cache,
              filesystem,
              shell,
              console,
            )

          case current_result {
            Ok(current_test_result) -> {
              // Current works! Use it as baseline
              // LOWEST: Test first version (theoretical min) directly
              let #(lowest, cache_after_lowest) =
                find_lowest_optimized(
                  project_path,
                  package_name,
                  sorted,
                  original_toml,
                  our_packages,
                  idx,
                  current_test_result,
                  updated_cache,
                  filesystem,
                  shell,
                  console,
                )

              // HIGHEST: Test newest version directly
              let #(highest, _final_cache) =
                find_highest_optimized(
                  project_path,
                  package_name,
                  sorted,
                  original_toml,
                  our_packages,
                  idx,
                  current_test_result,
                  cache_after_lowest,
                  filesystem,
                  shell,
                  console,
                )

              TestResult(
                package_name: package_name,
                current_constraint: current_constraint,
                lowest_compatible: lowest,
                highest_compatible: highest,
              )
            }
            Error(_) -> {
              // Current version failed - fall back to standard search
              console.println(
                "  Warning: Current version failed, using full search",
              )
              test_dependency_standard(
                project_path,
                package_name,
                current_constraint,
                sorted,
                original_toml,
                our_packages,
                updated_cache,
                filesystem,
                shell,
                console,
              )
            }
          }
        }
        None -> {
          // No current version info - use standard search
          test_dependency_standard(
            project_path,
            package_name,
            current_constraint,
            sorted,
            original_toml,
            our_packages,
            cache,
            filesystem,
            shell,
            console,
          )
        }
      }
    }
  }
}

/// Standard search when we don't have current version info
fn test_dependency_standard(
  project_path: String,
  package_name: String,
  current_constraint: String,
  sorted_versions: List(Version),
  original_toml: String,
  our_packages: Set(String),
  cache: VersionCache,
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> TestResult {
  // Binary search for lowest
  let #(lowest, updated_cache) =
    binary_search_lowest_cached(
      project_path,
      package_name,
      sorted_versions,
      original_toml,
      our_packages,
      0,
      list.length(sorted_versions) - 1,
      None,
      cache,
      filesystem,
      shell,
      console,
    )

  // Linear scan from newest for highest (simple and correct)
  let #(highest, _final_cache) =
    find_highest_linear(
      project_path,
      package_name,
      sorted_versions,
      original_toml,
      our_packages,
      list.length(sorted_versions) - 1,
      updated_cache,
      filesystem,
      shell,
      console,
    )

  TestResult(
    package_name: package_name,
    current_constraint: current_constraint,
    lowest_compatible: lowest,
    highest_compatible: highest,
  )
}

/// Find version index in sorted list
fn find_version_index(
  versions: List(Version),
  target: Version,
  index: Int,
) -> Option(Int) {
  case versions {
    [] -> None
    [current_version, ..rest] ->
      case version.compare(current_version, target) == order.Eq {
        True -> Some(index)
        False -> find_version_index(rest, target, index + 1)
      }
  }
}

/// Optimized lowest search: test theoretical min first, then binary search if needed
fn find_lowest_optimized(
  project_path: String,
  package_name: String,
  sorted_versions: List(Version),
  original_toml: String,
  our_packages: Set(String),
  current_idx: Int,
  current_result: VersionTestResult,
  cache: VersionCache,
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> #(Option(VersionTestResult), VersionCache) {
  case current_idx {
    0 -> {
      // Current is already at index 0, it's the lowest
      #(Some(current_result), cache)
    }
    _ -> {
      // Try the first version (theoretical minimum) directly
      case list_get(sorted_versions, 0) {
        Some(first_version) -> {
          console.println(
            "  Testing theoretical min: " <> version.to_string(first_version),
          )
          let #(first_result, updated_cache) =
            test_version_cached(
              project_path,
              package_name,
              first_version,
              original_toml,
              our_packages,
              cache,
              filesystem,
              shell,
              console,
            )
          case first_result {
            Ok(test_result) -> {
              // Theoretical min works! It's the lowest
              #(Some(test_result), updated_cache)
            }
            Error(_) -> {
              // Binary search between [1, current_idx-1] with current as best
              binary_search_lowest_cached(
                project_path,
                package_name,
                sorted_versions,
                original_toml,
                our_packages,
                1,
                current_idx - 1,
                Some(current_result),
                updated_cache,
                filesystem,
                shell,
                console,
              )
            }
          }
        }
        None -> #(Some(current_result), cache)
      }
    }
  }
}

/// Optimized highest search: test newest first, then binary search if needed
fn find_highest_optimized(
  project_path: String,
  package_name: String,
  sorted_versions: List(Version),
  original_toml: String,
  our_packages: Set(String),
  current_idx: Int,
  current_result: VersionTestResult,
  cache: VersionCache,
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> #(Option(VersionTestResult), VersionCache) {
  let last_idx = list.length(sorted_versions) - 1

  case current_idx >= last_idx {
    True -> {
      // Current is already the newest
      #(Some(current_result), cache)
    }
    False -> {
      // Try the newest version directly
      case list_get(sorted_versions, last_idx) {
        Some(newest_version) -> {
          console.println(
            "  Testing newest: " <> version.to_string(newest_version),
          )
          let #(newest_result, updated_cache) =
            test_version_cached(
              project_path,
              package_name,
              newest_version,
              original_toml,
              our_packages,
              cache,
              filesystem,
              shell,
              console,
            )
          case newest_result {
            Ok(test_result) -> {
              // Newest works! It's the highest
              #(Some(test_result), updated_cache)
            }
            Error(_) -> {
              // Binary search between [current_idx+1, last_idx-1]
              // We know current works, so use it as initial best
              binary_search_highest_from_known(
                project_path,
                package_name,
                sorted_versions,
                original_toml,
                our_packages,
                current_idx + 1,
                last_idx - 1,
                current_result,
                updated_cache,
                filesystem,
                shell,
                console,
              )
            }
          }
        }
        None -> #(Some(current_result), cache)
      }
    }
  }
}

/// Binary search for highest when we KNOW a lower version passes
/// When mid fails, we go LEFT (toward known-good region)
fn binary_search_highest_from_known(
  project_path: String,
  package_name: String,
  versions: List(Version),
  original_toml: String,
  our_packages: Set(String),
  low: Int,
  high: Int,
  best: VersionTestResult,
  cache: VersionCache,
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> #(Option(VersionTestResult), VersionCache) {
  case low > high {
    True -> #(Some(best), cache)
    False -> {
      let mid = { low + high } / 2
      case list_get(versions, mid) {
        Some(version_at_mid) -> {
          let #(result, updated_cache) =
            test_version_cached(
              project_path,
              package_name,
              version_at_mid,
              original_toml,
              our_packages,
              cache,
              filesystem,
              shell,
              console,
            )
          case result {
            Ok(test_result) ->
              // This version works, try higher
              binary_search_highest_from_known(
                project_path,
                package_name,
                versions,
                original_toml,
                our_packages,
                mid + 1,
                high,
                test_result,
                updated_cache,
                filesystem,
                shell,
                console,
              )
            Error(_) ->
              // This version fails, go LEFT toward known-good
              binary_search_highest_from_known(
                project_path,
                package_name,
                versions,
                original_toml,
                our_packages,
                low,
                mid - 1,
                best,
                updated_cache,
                filesystem,
                shell,
                console,
              )
          }
        }
        None -> #(Some(best), cache)
      }
    }
  }
}

/// Linear scan from newest to find highest (fallback for standard search)
fn find_highest_linear(
  project_path: String,
  package_name: String,
  versions: List(Version),
  original_toml: String,
  our_packages: Set(String),
  index: Int,
  cache: VersionCache,
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> #(Option(VersionTestResult), VersionCache) {
  case index < 0 {
    True -> #(None, cache)
    False -> {
      case list_get(versions, index) {
        Some(candidate_version) -> {
          let #(result, updated_cache) =
            test_version_cached(
              project_path,
              package_name,
              candidate_version,
              original_toml,
              our_packages,
              cache,
              filesystem,
              shell,
              console,
            )
          case result {
            Ok(test_result) -> #(Some(test_result), updated_cache)
            Error(_) ->
              find_highest_linear(
                project_path,
                package_name,
                versions,
                original_toml,
                our_packages,
                index - 1,
                updated_cache,
                filesystem,
                shell,
                console,
              )
          }
        }
        None ->
          find_highest_linear(
            project_path,
            package_name,
            versions,
            original_toml,
            our_packages,
            index - 1,
            cache,
            filesystem,
            shell,
            console,
          )
      }
    }
  }
}

/// The result of testing all discovered minimum versions together.
///
/// After finding the lowest compatible version for each dependency individually,
/// the combination test verifies that all these minimums can work together.
/// This is important because individual tests allow other dependencies to float,
/// so the discovered minimums might not actually be compatible with each other.
///
/// ## Variants
///
/// ### `CombinationTestPassed(resolved_deps)`
///
/// All minimum versions resolved and tests passed. The `resolved_deps` field
/// contains the exact versions that were resolved, which may differ from the
/// pinned minimums for transitive dependencies.
///
/// ### `CombinationTestFailed(error)`
///
/// Either dependency resolution failed or tests failed. The `error` field
/// contains a description of what went wrong, such as conflicting constraints
/// or test failures.
///
/// ### `CombinationTestSkipped(reason)`
///
/// The combination test was not performed. Common reasons include:
/// - No minimums were discovered
/// - Rate limiting prevented the test
/// - File I/O errors
///
/// ## Why This Test Matters
///
/// Consider a project with dependencies A and B, where:
/// - A@1.0.0 requires C >= 2.0.0
/// - B@1.0.0 requires C < 2.0.0
///
/// Testing A and B individually might succeed (with different versions of C),
/// but testing them together would fail because their requirements conflict.
pub type CombinationTestResult {
  CombinationTestPassed(resolved_deps: Dict(String, String))
  CombinationTestFailed(error: String)
  CombinationTestSkipped(reason: String)
}

/// Tests all discovered minimum versions together in a single test.
///
/// After testing each dependency individually and finding their lowest compatible
/// versions, this function verifies that all those minimums can actually work
/// together. This is a critical validation step because:
///
/// 1. Individual tests allow other dependencies to float to any compatible version
/// 2. The minimums might have conflicting transitive dependency requirements
/// 3. The combination might expose bugs not visible when testing individually
///
/// ## How It Works
///
/// 1. Extract the lowest compatible version from each `TestResult`
/// 2. Modify `gleam.toml` to pin ALL dependencies to their discovered minimums
/// 3. Run `gleam deps download` to attempt resolution
/// 4. If resolution succeeds, run `gleam test`
/// 5. Restore original files
///
/// ## Parameters
///
/// - `project_path`: Path to the project directory
/// - `results`: List of `TestResult`s from individual dependency testing
/// - `original_toml`: Original `gleam.toml` content to restore
/// - `our_packages`: Set of direct dependency names
/// - `filesystem`: Injectable file system operations
/// - `shell`: Injectable shell command runner
/// - `console`: Injectable console output
///
/// ## Returns
///
/// - `CombinationTestPassed(resolved_deps)`: All minimums work together
/// - `CombinationTestFailed(error)`: Resolution or tests failed
/// - `CombinationTestSkipped(reason)`: Test couldn't be performed
///
/// ## Example Scenario
///
/// If individual testing found:
/// - gleam_json: lowest = 1.0.0
/// - gleam_http: lowest = 3.0.0
/// - gleam_stdlib: lowest = 0.34.0
///
/// This function tests whether the project works when ALL THREE are pinned
/// to those specific versions simultaneously.
///
/// ## CI Implications
///
/// In strict mode, a failed combination test causes the tool to exit with
/// a non-zero status code, making it useful for CI pipelines that want to
/// ensure the declared minimums are actually tested together.
pub fn test_minimum_combination(
  project_path: String,
  results: List(TestResult),
  original_toml: String,
  our_packages: Set(String),
  filesystem: FileSystem,
  shell: ShellRunner,
  console: Console,
) -> CombinationTestResult {
  console.println("\n=== Testing Minimum Combination ===")

  // Extract minimums from results
  let minimums = extract_minimums_from_results(results, [])

  case minimums {
    [] -> {
      console.println("  No minimums found to test")
      CombinationTestSkipped("No minimums discovered")
    }
    minimum_versions -> {
      console.println(
        "  Testing "
        <> int.to_string(list.length(minimum_versions))
        <> " packages at their minimums:",
      )
      print_minimum_versions(minimum_versions, console)

      // Modify gleam.toml to pin ALL packages to their minimums
      let modified_toml =
        modify_toml_all_pins(
          original_toml,
          dict.from_list(minimum_versions),
          our_packages,
        )

      let toml_path = project_path <> "/gleam.toml"
      let manifest_path = project_path <> "/manifest.toml"

      case filesystem.write(toml_path, modified_toml) {
        Ok(_) -> {
          // Delete manifest for fresh resolution
          let _ = filesystem.delete(manifest_path)

          // Try to resolve deps
          let #(exit_code, output) =
            run_deps_download_with_output(project_path, shell)

          case exit_code == 0 {
            True -> {
              console.println("  ✅ Dependencies resolved successfully!")

              // Parse manifest to get actual resolved versions
              let resolved =
                parse_manifest(project_path, our_packages, filesystem)

              // Run tests
              let test_result = run_gleam_test(project_path, shell)

              // Restore original
              let _ = filesystem.write(toml_path, original_toml)

              case test_result {
                True -> {
                  console.println("  ✅ All tests passed with minimum versions!")
                  CombinationTestPassed(resolved_deps: resolved)
                }
                False -> {
                  console.println("  ❌ Tests failed with minimum versions")
                  CombinationTestFailed("Tests failed")
                }
              }
            }
            False -> {
              // Check for rate limiting
              case is_rate_limited(output) {
                True -> {
                  console.println(
                    "  ⏳ Rate limited - skipping combination test",
                  )
                  let _ = filesystem.write(toml_path, original_toml)
                  CombinationTestSkipped("Rate limited")
                }
                False -> {
                  console.println(
                    "  ❌ Could not resolve dependencies at minimums",
                  )
                  console.println("     " <> extract_resolution_error(output))
                  let _ = filesystem.write(toml_path, original_toml)
                  CombinationTestFailed(extract_resolution_error(output))
                }
              }
            }
          }
        }
        Error(_) -> {
          console.println("  Failed to write modified gleam.toml")
          CombinationTestSkipped("File write error")
        }
      }
    }
  }
}

/// Modify gleam.toml to pin ALL specified packages to exact versions
fn modify_toml_all_pins(
  toml_content: String,
  pins: Dict(String, String),
  our_packages: Set(String),
) -> String {
  let lines = string.split(toml_content, "\n")
  let modified_lines = modify_lines_for_all_pins(lines, pins, our_packages, [])
  string.join(modified_lines, "\n")
}

/// Process lines for all pins modification
fn modify_lines_for_all_pins(
  remaining_lines: List(String),
  pins: Dict(String, String),
  our_packages: Set(String),
  accumulator: List(String),
) -> List(String) {
  case remaining_lines {
    [] -> list.reverse(accumulator)
    [line, ..rest] -> {
      let modified_line = modify_single_line_for_pins(line, pins, our_packages)
      modify_lines_for_all_pins(rest, pins, our_packages, [
        modified_line,
        ..accumulator
      ])
    }
  }
}

/// Modify a single line for pins
fn modify_single_line_for_pins(
  line: String,
  pins: Dict(String, String),
  our_packages: Set(String),
) -> String {
  let trimmed = string.trim(line)
  case find_package_in_line(trimmed, our_packages) {
    Some(package_name) -> format_pinned_dependency(package_name, pins, line)
    None -> line
  }
}

/// Format a dependency line with pinning
fn format_pinned_dependency(
  package_name: String,
  pins: Dict(String, String),
  original_line: String,
) -> String {
  case dict.get(pins, package_name) {
    Ok(pinned_version) -> package_name <> " = \"== " <> pinned_version <> "\""
    Error(_) -> original_line
    // Keep original if no pin specified
  }
}

/// Extract minimum versions from test results
fn extract_minimums_from_results(
  remaining_results: List(TestResult),
  accumulator: List(#(String, String)),
) -> List(#(String, String)) {
  case remaining_results {
    [] -> list.reverse(accumulator)
    [test_result, ..rest] -> {
      let updated_accumulator = case test_result.lowest_compatible {
        Some(version_result) -> {
          let pair = #(
            test_result.package_name,
            version.to_string(version_result.version),
          )
          [pair, ..accumulator]
        }
        None -> accumulator
      }
      extract_minimums_from_results(rest, updated_accumulator)
    }
  }
}

/// Print minimum versions to stdout
fn print_minimum_versions(
  versions: List(#(String, String)),
  console: Console,
) -> Nil {
  case versions {
    [] -> Nil
    [#(name, package_version), ..rest] -> {
      console.println("    " <> name <> " @ " <> package_version)
      print_minimum_versions(rest, console)
    }
  }
}
