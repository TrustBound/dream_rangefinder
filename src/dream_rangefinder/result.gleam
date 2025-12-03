//// Result types for dream_rangefinder analysis.
////
//// This module contains all the structured data types returned by the analysis.
//// These types are designed to contain all information needed to generate
//// the COMPATIBILITY.md, COMPATIBILITY_REPORT.md, and CONSTRAINT_ANALYSIS.md files.
////
//// ## Example
////
//// ```gleam
//// import dream_rangefinder/result.{type AnalysisResult, type PackageStatus}
////
//// fn count_successful(analysis: AnalysisResult) -> Int {
////   list.count(analysis.packages, fn(package) {
////     package.status == FullRangeFound
////   })
//// }
//// ```

import dream_rangefinder/constraint_matrix
import dream_rangefinder/version.{type Version}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option}
import gleam/string

/// Top-level result from analyze().
///
/// Contains all data needed for COMPATIBILITY.md, COMPATIBILITY_REPORT.md,
/// and CONSTRAINT_ANALYSIS.md reports.
pub type AnalysisResult {
  AnalysisResult(
    /// Path to the analyzed project.
    project_path: String,
    /// ISO timestamp when analysis started.
    started_at: String,
    /// Total duration of analysis in milliseconds.
    duration_ms: Int,
    /// Test commands that were used (from config).
    test_commands: List(String),
    /// Whether dev dependencies were included (from config).
    include_dev_dependencies: Bool,
    /// Packages that were excluded (from config).
    excluded_packages: List(String),
    /// Results for each analyzed package.
    packages: List(PackageResult),
    /// Result of testing all minimums together.
    combination_test: CombinationResult,
    /// Constraint matrix analysis.
    constraint_matrix: constraint_matrix.ConstraintMatrix,
    /// Errors encountered during testing (non-fatal).
    errors: List(TestError),
  )
}

/// Result for a single package's compatibility analysis.
pub type PackageResult {
  PackageResult(
    /// Package name.
    name: String,
    /// Whether this is a dev-dependency.
    is_dev_dependency: Bool,
    /// Current constraint from gleam.toml.
    current_constraint: String,
    /// All versions available on Hex.
    available_versions: List(Version),
    /// Number of versions actually tested.
    versions_tested: Int,
    /// Number of versions skipped (below theoretical minimum).
    versions_skipped: Int,
    /// Lowest version that passed all tests.
    lowest_compatible: Option(CompatibleVersion),
    /// Highest version that passed all tests.
    highest_compatible: Option(CompatibleVersion),
    /// Status of the analysis.
    status: PackageStatus,
  )
}

/// Status of a package's compatibility analysis.
pub type PackageStatus {
  /// Both lowest and highest compatible versions were found.
  FullRangeFound
  /// Only one of lowest or highest was found.
  PartialRangeFound
  /// No compatible version was found.
  NoRangeFound
  /// Package was excluded by configuration.
  Skipped
}

/// A version that passed testing, with resolved dependency information.
pub type CompatibleVersion {
  CompatibleVersion(
    /// The version that passed.
    version: Version,
    /// What versions other dependencies resolved to when this version was pinned.
    resolved_dependencies: Dict(String, String),
  )
}

/// Result of testing all discovered minimum versions together.
pub type CombinationResult {
  /// All minimums work together. Contains resolved versions.
  CombinationPassed(resolved_dependencies: Dict(String, String))
  /// Minimums failed to work together.
  CombinationFailed(error: String)
  /// Combination test was skipped.
  CombinationSkipped(reason: String)
}

/// An error encountered during testing (non-fatal).
pub type TestError {
  TestError(
    /// Package that encountered the error.
    package_name: String,
    /// Version being tested when error occurred.
    version: Version,
    /// Type of error.
    error_type: TestErrorType,
    /// Human-readable error message.
    message: String,
  )
}

/// Types of errors that can occur during testing.
pub type TestErrorType {
  /// Dependencies could not be resolved.
  ResolutionFailed
  /// A test command failed.
  TestCommandFailed(command: String, exit_code: Int)
  /// Hit Hex API rate limit.
  RateLimited
  /// Error communicating with Hex API.
  HexApiFailed
}

/// Derived data for the "quick wins" section of reports.
///
/// A quick win is when the discovered minimum version is lower than
/// the currently declared minimum in gleam.toml.
pub type QuickWin {
  QuickWin(
    /// Package name.
    package_name: String,
    /// Current minimum from gleam.toml.
    current_minimum: Version,
    /// Discovered minimum that actually works.
    discovered_minimum: Version,
    /// Approximate number of additional versions gained.
    versions_gained: Int,
  )
}

/// Fatal errors that stop analysis.
pub type AnalysisError {
  /// Configuration error.
  ConfigError(message: String)
  /// Hex API authentication error.
  AuthenticationError(message: String)
  /// Project directory not found.
  ProjectNotFound(path: String)
  /// Failed to parse TOML file.
  TomlParseError(path: String, message: String)
  /// Hex API error.
  HexApiError(package: String, message: String)
  /// Rate limit exceeded after all retries.
  RateLimitExceeded(package: String)
  /// Failed to backup project files.
  BackupError(message: String)
  /// Failed to restore project files.
  RestoreError(message: String)
}

/// Convert an AnalysisError to a human-readable string.
///
/// ## Example
///
/// ```gleam
/// case dream_rangefinder.analyze(".", config) {
///   Ok(result) -> // use result
///   Error(error) -> io.println(result.error_to_string(error))
/// }
/// ```
pub fn error_to_string(error: AnalysisError) -> String {
  case error {
    ConfigError(message) -> "Configuration error: " <> message
    AuthenticationError(message) -> "Authentication error: " <> message
    ProjectNotFound(path) -> "Project not found: " <> path
    TomlParseError(path, message) ->
      "Failed to parse " <> path <> ": " <> message
    HexApiError(package, message) ->
      "Hex API error for " <> package <> ": " <> message
    RateLimitExceeded(package) ->
      "Rate limit exceeded while fetching " <> package
    BackupError(message) -> "Backup error: " <> message
    RestoreError(message) -> "Restore error: " <> message
  }
}

/// Convert a PackageStatus to a human-readable string.
pub fn status_to_string(status: PackageStatus) -> String {
  case status {
    FullRangeFound -> "Tested"
    PartialRangeFound -> "Partial"
    NoRangeFound -> "Failed"
    Skipped -> "Skipped"
  }
}

/// Convert a TestErrorType to a human-readable string.
pub fn test_error_type_to_string(error_type: TestErrorType) -> String {
  case error_type {
    ResolutionFailed -> "Resolution failed"
    TestCommandFailed(command, exit_code) ->
      "Command '" <> command <> "' failed with exit code " <> int.to_string(
        exit_code,
      )
    RateLimited -> "Rate limited"
    HexApiFailed -> "Hex API error"
  }
}

/// Compute summary statistics from analysis results.
pub type AnalysisSummary {
  AnalysisSummary(
    total_packages: Int,
    full_range_found: Int,
    partial_range_found: Int,
    no_range_found: Int,
    skipped: Int,
    total_versions_tested: Int,
    total_versions_skipped: Int,
  )
}

/// Calculate summary statistics from an AnalysisResult.
///
/// ## Example
///
/// ```gleam
/// let summary = result.summarize(analysis)
/// io.println("Tested " <> int.to_string(summary.total_packages) <> " packages")
/// ```
pub fn summarize(analysis: AnalysisResult) -> AnalysisSummary {
  let full_range_found = count_by_status(analysis.packages, FullRangeFound)
  let partial_range_found =
    count_by_status(analysis.packages, PartialRangeFound)
  let no_range_found = count_by_status(analysis.packages, NoRangeFound)
  let skipped = count_by_status(analysis.packages, Skipped)

  let total_versions_tested = sum_versions_tested(analysis.packages)
  let total_versions_skipped = sum_versions_skipped(analysis.packages)

  AnalysisSummary(
    total_packages: list.length(analysis.packages),
    full_range_found: full_range_found,
    partial_range_found: partial_range_found,
    no_range_found: no_range_found,
    skipped: skipped,
    total_versions_tested: total_versions_tested,
    total_versions_skipped: total_versions_skipped,
  )
}

fn count_by_status(packages: List(PackageResult), target: PackageStatus) -> Int {
  list.count(packages, package_has_status(target, _))
}

fn package_has_status(target: PackageStatus, package: PackageResult) -> Bool {
  package.status == target
}

fn sum_versions_tested(packages: List(PackageResult)) -> Int {
  list.fold(packages, 0, add_versions_tested)
}

fn add_versions_tested(accumulator: Int, package: PackageResult) -> Int {
  accumulator + package.versions_tested
}

fn sum_versions_skipped(packages: List(PackageResult)) -> Int {
  list.fold(packages, 0, add_versions_skipped)
}

fn add_versions_skipped(accumulator: Int, package: PackageResult) -> Int {
  accumulator + package.versions_skipped
}

/// Extract quick wins from analysis results.
///
/// A quick win is a package where the discovered minimum version is lower
/// than the currently declared minimum in gleam.toml.
///
/// ## Example
///
/// ```gleam
/// let wins = result.find_quick_wins(analysis)
/// list.each(wins, fn(win) {
///   io.println(win.package_name <> " can be lowered to " <> version.to_string(win.discovered_minimum))
/// })
/// ```
pub fn find_quick_wins(analysis: AnalysisResult) -> List(QuickWin) {
  list.filter_map(analysis.packages, extract_quick_win)
  |> list.sort(compare_quick_wins_by_versions_gained)
}

fn extract_quick_win(package: PackageResult) -> Result(QuickWin, Nil) {
  case package.lowest_compatible {
    option.Some(compatible) ->
      try_build_quick_win(package.name, package.current_constraint, compatible)
    option.None -> Error(Nil)
  }
}

fn try_build_quick_win(
  package_name: String,
  current_constraint: String,
  compatible: CompatibleVersion,
) -> Result(QuickWin, Nil) {
  case parse_minimum_from_constraint(current_constraint) {
    Ok(current_minimum) ->
      check_version_improvement(package_name, current_minimum, compatible)
    Error(_) -> Error(Nil)
  }
}

fn check_version_improvement(
  package_name: String,
  current_minimum: Version,
  compatible: CompatibleVersion,
) -> Result(QuickWin, Nil) {
  case version.compare(compatible.version, current_minimum) {
    order.Lt -> Ok(build_quick_win(package_name, current_minimum, compatible))
    _ -> Error(Nil)
  }
}

fn build_quick_win(
  package_name: String,
  current_minimum: Version,
  compatible: CompatibleVersion,
) -> QuickWin {
  let versions_gained =
    estimate_versions_gained(current_minimum, compatible.version)
  QuickWin(
    package_name: package_name,
    current_minimum: current_minimum,
    discovered_minimum: compatible.version,
    versions_gained: versions_gained,
  )
}

fn compare_quick_wins_by_versions_gained(
  win_a: QuickWin,
  win_b: QuickWin,
) -> order.Order {
  // Sort descending by versions_gained
  int.compare(win_b.versions_gained, win_a.versions_gained)
}

fn estimate_versions_gained(
  current_minimum: Version,
  discovered_minimum: Version,
) -> Int {
  let major_diff = current_minimum.major - discovered_minimum.major
  let minor_diff = current_minimum.minor - discovered_minimum.minor
  // Rough estimate: 10 versions per major, 1 per minor
  let gained = { major_diff * 10 } + minor_diff
  case gained > 0 {
    True -> gained
    False -> 1
  }
}

fn parse_minimum_from_constraint(
  constraint: String,
) -> Result(Version, String) {
  let trimmed = string.trim(constraint)

  case try_parse_gte_constraint(trimmed) {
    Ok(parsed_version) -> Ok(parsed_version)
    Error(_) -> try_other_constraint_formats(trimmed, constraint)
  }
}

fn try_parse_gte_constraint(trimmed: String) -> Result(Version, Nil) {
  case string.split(trimmed, ">=") {
    [_, rest] -> {
      let version_part =
        rest
        |> string.trim
        |> string.split(" ")
        |> list.first
        |> result_unwrap_or("")
        |> string.trim

      version.parse(version_part)
      |> result_map_error_to_nil
    }
    _ -> Error(Nil)
  }
}

fn try_other_constraint_formats(
  trimmed: String,
  original_constraint: String,
) -> Result(Version, String) {
  case try_parse_tilde_constraint(trimmed) {
    Ok(parsed_version) -> Ok(parsed_version)
    Error(_) -> try_parse_exact_constraint(trimmed, original_constraint)
  }
}

fn try_parse_tilde_constraint(trimmed: String) -> Result(Version, Nil) {
  case string.split(trimmed, "~>") {
    [_, rest] -> {
      let version_part = string.trim(rest)
      version.parse(version_part)
      |> result_map_error_to_nil
    }
    _ -> Error(Nil)
  }
}

fn try_parse_exact_constraint(
  trimmed: String,
  original_constraint: String,
) -> Result(Version, String) {
  case string.split(trimmed, "==") {
    [_, rest] -> {
      let version_part = string.trim(rest)
      version.parse(version_part)
    }
    _ -> Error("Could not extract minimum from: " <> original_constraint)
  }
}

fn result_map_error_to_nil(result: Result(a, b)) -> Result(a, Nil) {
  case result {
    Ok(value) -> Ok(value)
    Error(_) -> Error(Nil)
  }
}

fn result_unwrap_or(result: Result(a, b), default: a) -> a {
  case result {
    Ok(value) -> value
    Error(_) -> default
  }
}

// Import order for comparison
import gleam/order

