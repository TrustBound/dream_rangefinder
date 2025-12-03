//// Binary search tester for finding compatible version ranges

import dream_rangefinder/version.{type Version}
import gleam/dict.{type Dict}
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/set.{type Set}
import gleam/string
import simplifile
import tom

/// Maximum retries when hitting rate limit
const max_rate_limit_retries = 3

/// Wait time when rate limited (61 seconds to reset the minute window)
const rate_limit_wait_ms = 61_000

/// Result of testing a dependency's version range
pub type TestResult {
  TestResult(
    package_name: String,
    current_constraint: String,
    lowest_compatible: Option(VersionTestResult),
    highest_compatible: Option(VersionTestResult),
  )
}

/// Result of testing a specific version, including resolved deps
pub type VersionTestResult {
  VersionTestResult(version: Version, resolved_deps: Dict(String, String))
}

/// Result of a failed resolution attempt
pub type ResolutionFailure {
  ResolutionFailure(version: Version, error_message: String)
}

/// Test a single version by modifying gleam.toml and running gleam test
/// Pins only the package under test, opens all other deps
pub fn test_version(
  project_path: String,
  package_name: String,
  version_to_test: Version,
  original_toml: String,
  our_packages: Set(String),
) -> Result(VersionTestResult, Nil) {
  test_version_with_retry(
    project_path,
    package_name,
    version_to_test,
    original_toml,
    our_packages,
    0,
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
) -> Result(VersionTestResult, Nil) {
  let version_str = version.to_string(version_to_test)
  io.println("  Testing " <> package_name <> " @ " <> version_str <> "...")

  // Create modified gleam.toml:
  // - Pin the package under test to exact version
  // - Open all other deps to >= 0.0.0
  let modified_toml =
    modify_toml_open_ranges(
      original_toml,
      package_name,
      version_str,
      our_packages,
    )

  // Write modified toml
  let toml_path = project_path <> "/gleam.toml"
  let manifest_path = project_path <> "/manifest.toml"

  case simplifile.write(toml_path, modified_toml) {
    Ok(_) -> {
      // Delete manifest.toml to force fresh resolution
      let _ = simplifile.delete(manifest_path)

      // Run gleam deps download first to resolve deps (with output capture)
      let #(exit_code, output) = run_deps_download_with_output(project_path)

      case exit_code == 0 {
        True -> {
          // Parse manifest to get resolved versions
          let resolved = parse_manifest(project_path, our_packages)

          // Run gleam test
          let test_result = run_gleam_test(project_path)

          // Restore original toml
          let _ = simplifile.write(toml_path, original_toml)

          case test_result {
            True ->
              Ok(VersionTestResult(
                version: version_to_test,
                resolved_deps: resolved,
              ))
            False -> Error(Nil)
          }
        }
        False -> {
          // Check if this is a rate limit error
          case is_rate_limited(output) {
            True -> {
              // Rate limited - retry if we haven't exceeded max retries
              case attempt < max_rate_limit_retries {
                True -> {
                  let wait_seconds = rate_limit_wait_ms / 1000
                  io.println(
                    "    ⏳ Rate limited by Hex! Waiting "
                    <> int.to_string(wait_seconds)
                    <> "s for window reset (attempt "
                    <> int.to_string(attempt + 1)
                    <> "/"
                    <> int.to_string(max_rate_limit_retries)
                    <> ")...",
                  )
                  // Restore original toml before sleeping
                  let _ = simplifile.write(toml_path, original_toml)
                  process.sleep(rate_limit_wait_ms)
                  // Retry
                  test_version_with_retry(
                    project_path,
                    package_name,
                    version_to_test,
                    original_toml,
                    our_packages,
                    attempt + 1,
                  )
                }
                False -> {
                  io.println(
                    "    ❌ Rate limit exceeded after "
                    <> int.to_string(max_rate_limit_retries)
                    <> " retries",
                  )
                  let _ = simplifile.write(toml_path, original_toml)
                  Error(Nil)
                }
              }
            }
            False -> {
              // Deps couldn't resolve - extract and show the error
              let error_summary = extract_resolution_error(output)
              io.println("    Deps failed to resolve: " <> error_summary)
              // Restore original toml
              let _ = simplifile.write(toml_path, original_toml)
              Error(Nil)
            }
          }
        }
      }
    }
    Error(write_error) -> {
      io.println(
        "  Failed to write modified gleam.toml: " <> string.inspect(write_error),
      )
      Error(Nil)
    }
  }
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
    modify_lines_for_open_ranges(lines, pin_package, pin_version, our_packages, [])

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
        modify_single_line_for_open_ranges(line, pin_package, pin_version, our_packages)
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
fn run_deps_download_with_output(project_path: String) -> #(Int, String) {
  let command = "cd " <> project_path <> " && gleam deps download 2>&1"
  run_shell_command_with_output(command)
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
      let updated_accumulator =
        case is_error_line(line) {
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
      let updated_accumulator =
        case trimmed != "" {
          True -> [trimmed, ..accumulator]
          False -> accumulator
        }
      trim_and_filter_empty(updated_accumulator, rest)
    }
  }
}

/// Run gleam test in the project directory
fn run_gleam_test(project_path: String) -> Bool {
  let command = "cd " <> project_path <> " && gleam test 2>&1"
  let result = run_shell_command(command)
  result == 0
}

/// Parse manifest.toml to get resolved versions
fn parse_manifest(
  project_path: String,
  our_packages: Set(String),
) -> Dict(String, String) {
  let manifest_path = project_path <> "/manifest.toml"
  case simplifile.read(manifest_path) {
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

/// Run a shell command and return exit code
@external(erlang, "dream_rangefinder_ffi", "run_command")
fn run_shell_command(command: String) -> Int

/// Run a shell command and return exit code + output
@external(erlang, "dream_rangefinder_ffi", "run_command_with_output")
fn run_shell_command_with_output(command: String) -> #(Int, String)

/// Find the lowest compatible version using binary search
pub fn find_lowest_compatible(
  project_path: String,
  package_name: String,
  versions: List(Version),
  original_toml: String,
  our_packages: Set(String),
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
      )
  }
}

/// Find the highest compatible version using binary search
pub fn find_highest_compatible(
  project_path: String,
  package_name: String,
  versions: List(Version),
  original_toml: String,
  our_packages: Set(String),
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
fn list_get(list: List(a), index: Int) -> Option(a) {
  case index < 0 {
    True -> None
    False -> list_get_helper(list, index, 0)
  }
}

fn list_get_helper(list: List(a), target: Int, current: Int) -> Option(a) {
  case list {
    [] -> None
    [head, ..tail] ->
      case current == target {
        True -> Some(head)
        False -> list_get_helper(tail, target, current + 1)
      }
  }
}

/// Cache type for memoizing test results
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
) -> #(Result(VersionTestResult, Nil), VersionCache) {
  let cache_key = version.to_string(version_to_test)

  case dict.get(cache, cache_key) {
    Ok(cached_result) -> {
      io.println("    (cached)")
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
) -> #(Option(VersionTestResult), VersionCache) {
  case low > high {
    True -> #(best, cache)
    False -> {
      let mid = { low + high } / 2
      case list_get(versions, mid) {
        Some(version_at_mid) -> {
          let #(result, cache) =
            test_version_cached(
              project_path,
              package_name,
              version_at_mid,
              original_toml,
              our_packages,
              cache,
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
                cache,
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
                cache,
              )
          }
        }
        None -> #(best, cache)
      }
    }
  }
}

/// Test a dependency and find its version range
/// Uses optimized algorithm: test current version first, then search outward
pub fn test_dependency(
  project_path: String,
  package_name: String,
  current_constraint: String,
  available_versions: List(Version),
  current_version: Option(Version),
  original_toml: String,
  our_packages: Set(String),
) -> TestResult {
  io.println("\n=== Testing " <> package_name <> " ===")
  io.println(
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
          io.println(
            "  Current version: "
            <> version.to_string(option.unwrap(
              current_version,
              version.Version(0, 0, 0),
            ))
            <> " at index "
            <> int.to_string(idx),
          )

          // Test current version first to confirm it works
          let #(current_result, cache) =
            test_version_cached(
              project_path,
              package_name,
              option.unwrap(current_version, version.Version(0, 0, 0)),
              original_toml,
              our_packages,
              cache,
            )

          case current_result {
            Ok(current_test_result) -> {
              // Current works! Use it as baseline
              // LOWEST: Test first version (theoretical min) directly
              let #(lowest, cache) =
                find_lowest_optimized(
                  project_path,
                  package_name,
                  sorted,
                  original_toml,
                  our_packages,
                  idx,
                  current_test_result,
                  cache,
                )

              // HIGHEST: Test newest version directly
              let #(highest, _cache) =
                find_highest_optimized(
                  project_path,
                  package_name,
                  sorted,
                  original_toml,
                  our_packages,
                  idx,
                  current_test_result,
                  cache,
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
              io.println("  Warning: Current version failed, using full search")
              test_dependency_standard(
                project_path,
                package_name,
                current_constraint,
                sorted,
                original_toml,
                our_packages,
                cache,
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
) -> TestResult {
  // Binary search for lowest
  let #(lowest, cache) =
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
    )

  // Linear scan from newest for highest (simple and correct)
  let #(highest, _cache) =
    find_highest_linear(
      project_path,
      package_name,
      sorted_versions,
      original_toml,
      our_packages,
      list.length(sorted_versions) - 1,
      cache,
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
          io.println(
            "  Testing theoretical min: " <> version.to_string(first_version),
          )
          let #(first_result, cache) =
            test_version_cached(
              project_path,
              package_name,
              first_version,
              original_toml,
              our_packages,
              cache,
            )
          case first_result {
            Ok(test_result) -> {
              // Theoretical min works! It's the lowest
              #(Some(test_result), cache)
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
                cache,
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
          io.println("  Testing newest: " <> version.to_string(newest_version))
          let #(newest_result, cache) =
            test_version_cached(
              project_path,
              package_name,
              newest_version,
              original_toml,
              our_packages,
              cache,
            )
          case newest_result {
            Ok(test_result) -> {
              // Newest works! It's the highest
              #(Some(test_result), cache)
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
                cache,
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
) -> #(Option(VersionTestResult), VersionCache) {
  case low > high {
    True -> #(Some(best), cache)
    False -> {
      let mid = { low + high } / 2
      case list_get(versions, mid) {
        Some(version_at_mid) -> {
          let #(result, cache) =
            test_version_cached(
              project_path,
              package_name,
              version_at_mid,
              original_toml,
              our_packages,
              cache,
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
                cache,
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
                cache,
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
) -> #(Option(VersionTestResult), VersionCache) {
  case index < 0 {
    True -> #(None, cache)
    False -> {
      case list_get(versions, index) {
        Some(candidate_version) -> {
          let #(result, cache) =
            test_version_cached(
              project_path,
              package_name,
              candidate_version,
              original_toml,
              our_packages,
              cache,
            )
          case result {
            Ok(test_result) -> #(Some(test_result), cache)
            Error(_) ->
              find_highest_linear(
                project_path,
                package_name,
                versions,
                original_toml,
                our_packages,
                index - 1,
                cache,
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
          )
      }
    }
  }
}

/// Result of combination test
pub type CombinationTestResult {
  CombinationTestPassed(resolved_deps: Dict(String, String))
  CombinationTestFailed(error: String)
  CombinationTestSkipped(reason: String)
}

/// Test all discovered minimums together in a single test
/// This verifies that the discovered minimums actually work together
pub fn test_minimum_combination(
  project_path: String,
  results: List(TestResult),
  original_toml: String,
  our_packages: Set(String),
) -> CombinationTestResult {
  io.println("\n=== Testing Minimum Combination ===")

  // Extract minimums from results
  let minimums = extract_minimums_from_results(results, [])

  case minimums {
    [] -> {
      io.println("  No minimums found to test")
      CombinationTestSkipped("No minimums discovered")
    }
    minimum_versions -> {
      io.println(
        "  Testing "
        <> int.to_string(list.length(minimum_versions))
        <> " packages at their minimums:",
      )
      print_minimum_versions(minimum_versions)

      // Modify gleam.toml to pin ALL packages to their minimums
      let modified_toml =
        modify_toml_all_pins(
          original_toml,
          dict.from_list(minimum_versions),
          our_packages,
        )

      let toml_path = project_path <> "/gleam.toml"
      let manifest_path = project_path <> "/manifest.toml"

      case simplifile.write(toml_path, modified_toml) {
        Ok(_) -> {
          // Delete manifest for fresh resolution
          let _ = simplifile.delete(manifest_path)

          // Try to resolve deps
          let #(exit_code, output) = run_deps_download_with_output(project_path)

          case exit_code == 0 {
            True -> {
              io.println("  ✅ Dependencies resolved successfully!")

              // Parse manifest to get actual resolved versions
              let resolved = parse_manifest(project_path, our_packages)

              // Run tests
              let test_result = run_gleam_test(project_path)

              // Restore original
              let _ = simplifile.write(toml_path, original_toml)

              case test_result {
                True -> {
                  io.println("  ✅ All tests passed with minimum versions!")
                  CombinationTestPassed(resolved_deps: resolved)
                }
                False -> {
                  io.println("  ❌ Tests failed with minimum versions")
                  CombinationTestFailed("Tests failed")
                }
              }
            }
            False -> {
              // Check for rate limiting
              case is_rate_limited(output) {
                True -> {
                  io.println("  ⏳ Rate limited - skipping combination test")
                  let _ = simplifile.write(toml_path, original_toml)
                  CombinationTestSkipped("Rate limited")
                }
                False -> {
                  io.println("  ❌ Could not resolve dependencies at minimums")
                  io.println("     " <> extract_resolution_error(output))
                  let _ = simplifile.write(toml_path, original_toml)
                  CombinationTestFailed(extract_resolution_error(output))
                }
              }
            }
          }
        }
        Error(_) -> {
          io.println("  Failed to write modified gleam.toml")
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
      modify_lines_for_all_pins(rest, pins, our_packages, [modified_line, ..accumulator])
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
      let updated_accumulator =
        case test_result.lowest_compatible {
          Some(version_result) -> {
            let pair =
              #(test_result.package_name, version.to_string(version_result.version))
            [pair, ..accumulator]
          }
          None -> accumulator
        }
      extract_minimums_from_results(rest, updated_accumulator)
    }
  }
}

/// Print minimum versions to stdout
fn print_minimum_versions(versions: List(#(String, String))) -> Nil {
  case versions {
    [] -> Nil
    [#(name, package_version), ..rest] -> {
      io.println("    " <> name <> " @ " <> package_version)
      print_minimum_versions(rest)
    }
  }
}

