//// Core analysis logic for dream_rangefinder.
////
//// This module contains the main `analyze` function that orchestrates the full
//// compatibility analysis. It coordinates:
////
//// 1. Parsing the project's gleam.toml
//// 2. Fetching available versions from Hex.pm
//// 3. Building the constraint matrix
//// 4. Testing version compatibility
//// 5. Running the combination test
////
//// ## Safety Features
////
//// The analyzer automatically backs up and restores project files:
////
//// - `gleam.toml` is backed up before modification
//// - `manifest.toml` is deleted during testing and restored after
//// - Files are always restored, even on errors or interrupts
////
//// ## Example
////
//// ```gleam
//// import dream_rangefinder/analyze
//// import dream_rangefinder/config
////
//// let app_config = config.default()
////
//// // With progress callback
//// let progress_callback = fn(event) {
////   case event {
////     analyze.FetchingVersions(name, _, _) -> io.println("Fetching: " <> name)
////     _ -> Nil
////   }
//// }
////
//// case analyze.analyze(".", app_config, Some(progress_callback)) {
////   Ok(analysis_result) -> {
////     // Use result to generate reports
////   }
////   Error(error) -> {
////     io.println("Analysis failed: " <> result.error_to_string(error))
////   }
//// }
//// ```
////
//// let app_config = config.default()
//// case analyze.analyze(".", app_config, None) {
////   Ok(analysis_result) -> {
////     // analysis_result contains all compatibility data
////     io.println("Analyzed " <> int.to_string(list.length(analysis_result.packages)) <> " packages")
////   }
////   Error(error) -> {
////     io.println("Analysis failed: " <> result.error_to_string(error))
////   }
//// }

import dream_rangefinder/config.{type Config}
import dream_rangefinder/constraint_matrix
import dream_rangefinder/deps
import dream_rangefinder/hex_client
import dream_rangefinder/jobs.{type FetchResult}
import dream_rangefinder/project
import dream_rangefinder/result.{
  type AnalysisError, type AnalysisResult, type CombinationResult,
  type CompatibleVersion, type PackageResult, type PackageStatus,
  CombinationFailed, CombinationPassed, CombinationSkipped, FullRangeFound,
  NoRangeFound, PartialRangeFound, Skipped,
}
import dream_rangefinder/tester
import dream_rangefinder/toml_parser
import dream_rangefinder/version.{type Version}
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result as gleam_result
import gleam/set.{type Set}

/// Type alias for progress callback functions.
///
/// Progress callbacks receive `ProgressEvent` values and can use them
/// to display progress to the user.
///
/// ## Example
///
/// ```gleam
/// let callback: ProgressCallback = fn(event) {
///   case event {
///     FetchingVersions(name, index, total) ->
///       io.println("Fetching " <> name <> " (" <> int.to_string(index) <> "/" <> int.to_string(total) <> ")")
///     _ -> Nil
///   }
/// }
/// ```
pub type ProgressCallback =
  fn(ProgressEvent) -> Nil

/// Events reported during analysis for progress display.
///
/// These events allow callers to provide real-time feedback to users
/// about what the analyzer is doing.
///
/// ## Variants
///
/// - `FetchingVersions`: Starting to fetch versions for a package
/// - `FetchedVersions`: Finished fetching versions for a package
/// - `BuildingMatrix`: Starting to build the constraint matrix
/// - `TestingPackage`: Starting to test versions for a package
/// - `TestingCombination`: Starting the combination test
/// - `AnalysisComplete`: Analysis finished
pub type ProgressEvent {
  /// Starting to fetch versions for a package.
  /// Contains: package name, current index (1-based), total count.
  FetchingVersions(package_name: String, index: Int, total: Int)

  /// Finished fetching versions for a package.
  /// Contains: package name, number of versions found.
  FetchedVersions(package_name: String, count: Int)

  /// Starting to build the constraint matrix.
  /// Contains: number of packages being analyzed.
  BuildingMatrix(package_count: Int)

  /// Starting to test versions for a package.
  /// Contains: package name, number of versions to test.
  TestingPackage(package_name: String, version_count: Int)

  /// Starting the combination test (all minimums together).
  /// Contains: number of packages in the combination.
  TestingCombination(package_count: Int)

  /// Analysis complete.
  /// Contains: total duration in milliseconds.
  AnalysisComplete(duration_ms: Int)
}

/// Run the full compatibility analysis.
///
/// This is the main entry point for running analysis. It:
///
/// 1. Checks Hex API authentication
/// 2. Backs up project files (gleam.toml, manifest.toml)
/// 3. Parses dependencies from gleam.toml
/// 4. Fetches available versions from Hex.pm
/// 5. Builds the constraint matrix
/// 6. Finds lowest and highest compatible versions for each package
/// 7. Tests all minimums together (combination test)
/// 8. Restores project files
///
/// ## Arguments
///
/// - `project_path`: Path to the Gleam project directory (containing gleam.toml)
/// - `app_config`: Configuration options for the analysis
/// - `progress`: Optional callback for progress reporting
///
/// ## Returns
///
/// - `Ok(AnalysisResult)`: Complete analysis results
/// - `Error(AnalysisError)`: Fatal error that prevented analysis
///
/// ## Example
///
/// ```gleam
/// import dream_rangefinder/analyze
/// import dream_rangefinder/config
/// ```
pub fn analyze(
  project_path: String,
  app_config: Config,
  progress: Option(ProgressCallback),
) -> Result(AnalysisResult, AnalysisError) {
  // Get dependencies for this run
  let dependencies = deps.production()

  let start_time = dependencies.clock.now_ms()
  let started_at = dependencies.clock.now_iso()

  // Check authentication first
  use _api_key <- gleam_result.try(check_hex_authentication(dependencies))

  // Create backup
  use backup <- gleam_result.try(create_project_backup(
    project_path,
    dependencies.filesystem,
  ))

  // Run analysis with backup restoration on error
  let analysis_result =
    run_analysis_with_backup(
      project_path,
      app_config,
      progress,
      start_time,
      started_at,
      dependencies,
    )

  // Always restore backup
  let restore_result =
    project.restore_backup(project_path, backup, dependencies.filesystem)
  project.cleanup_backup(project_path, dependencies.filesystem)

  // Check restore result
  use _ <- gleam_result.try(map_restore_error(restore_result))

  analysis_result
}

fn check_hex_authentication(
  dependencies: deps.Dependencies,
) -> Result(String, AnalysisError) {
  hex_client.check_authentication(dependencies)
  |> gleam_result.map_error(result.AuthenticationError)
}

fn create_project_backup(
  project_path: String,
  filesystem: deps.FileSystem,
) -> Result(project.ProjectBackup, AnalysisError) {
  project.create_backup(project_path, filesystem)
  |> gleam_result.map_error(result.BackupError)
}

fn map_restore_error(
  restore_result: Result(Nil, String),
) -> Result(Nil, AnalysisError) {
  restore_result
  |> gleam_result.map_error(result.RestoreError)
}

fn run_analysis_with_backup(
  project_path: String,
  app_config: Config,
  progress: Option(ProgressCallback),
  start_time: Int,
  started_at: String,
  dependencies: deps.Dependencies,
) -> Result(AnalysisResult, AnalysisError) {
  // Parse gleam.toml
  use parsed_toml <- gleam_result.try(parse_project_toml(
    project_path,
    dependencies.filesystem,
  ))

  let all_dependencies = get_dependencies_to_analyze(parsed_toml, app_config)
  let package_names = list.map(all_dependencies, toml_parser.get_name)
  let dev_dependency_names = get_dev_dependency_names(parsed_toml)

  // Fetch versions from Hex
  let fetch_results =
    fetch_all_versions(package_names, app_config, progress, dependencies)

  // Get current versions from manifest
  let current_versions =
    get_current_versions(project_path, package_names, dependencies.filesystem)

  // Build constraint matrix
  report_progress(progress, BuildingMatrix(list.length(package_names)))
  let matrix =
    constraint_matrix.build_matrix(
      package_names,
      current_versions,
      dependencies,
    )

  let theoretical_minimums = constraint_matrix.get_theoretical_minimums(matrix)

  // Prepare and run tests
  let test_jobs =
    jobs.prepare_test_jobs(all_dependencies, fetch_results, current_versions)
  let filtered_jobs = jobs.filter_excluded(test_jobs, app_config.exclude)

  let test_results =
    run_all_tests(
      project_path,
      filtered_jobs,
      parsed_toml.raw_content,
      set.from_list(package_names),
      theoretical_minimums,
      progress,
      dependencies,
    )

  // Test combination
  let combination_result =
    run_combination_test(
      project_path,
      test_results,
      parsed_toml.raw_content,
      set.from_list(package_names),
      progress,
      dependencies,
    )

  // Build package results
  let package_results =
    build_package_results(
      filtered_jobs,
      test_results,
      dev_dependency_names,
      app_config.exclude,
    )

  let end_time = dependencies.clock.now_ms()
  let duration = end_time - start_time

  report_progress(progress, AnalysisComplete(duration))

  Ok(
    result.AnalysisResult(
      project_path: project_path,
      started_at: started_at,
      duration_ms: duration,
      test_commands: app_config.test_commands,
      include_dev_dependencies: app_config.include_dev_dependencies,
      excluded_packages: app_config.exclude,
      packages: package_results,
      combination_test: combination_result,
      constraint_matrix: matrix,
      errors: [],
    ),
  )
}

fn parse_project_toml(
  project_path: String,
  filesystem: deps.FileSystem,
) -> Result(toml_parser.ParsedToml, AnalysisError) {
  let toml_path = project_path <> "/gleam.toml"
  toml_parser.parse_file(toml_path, filesystem)
  |> gleam_result.map_error(wrap_toml_parse_error(toml_path, _))
}

fn wrap_toml_parse_error(path: String, message: String) -> AnalysisError {
  result.TomlParseError(path: path, message: message)
}

fn get_dependencies_to_analyze(
  parsed_toml: toml_parser.ParsedToml,
  app_config: Config,
) -> List(toml_parser.Dependency) {
  let hex_dependencies =
    toml_parser.filter_hex_dependencies(parsed_toml.dependencies)
  let hex_dev_dependencies =
    toml_parser.filter_hex_dependencies(parsed_toml.dev_dependencies)

  let all_dependencies = case app_config.include_dev_dependencies {
    True -> list.append(hex_dependencies, hex_dev_dependencies)
    False -> hex_dependencies
  }

  let excluded_set = set.from_list(app_config.exclude)
  list.filter(all_dependencies, is_not_excluded(excluded_set, _))
}

fn is_not_excluded(
  excluded_set: Set(String),
  dependency: toml_parser.Dependency,
) -> Bool {
  !set.contains(excluded_set, toml_parser.get_name(dependency))
}

fn get_dev_dependency_names(parsed_toml: toml_parser.ParsedToml) -> Set(String) {
  parsed_toml.dev_dependencies
  |> list.map(toml_parser.get_name)
  |> set.from_list
}

fn fetch_all_versions(
  package_names: List(String),
  app_config: Config,
  progress: Option(ProgressCallback),
  dependencies: deps.Dependencies,
) -> List(FetchResult) {
  let total = list.length(package_names)
  fetch_all_versions_loop(
    package_names,
    app_config,
    progress,
    total,
    0,
    [],
    dependencies,
  )
}

fn fetch_all_versions_loop(
  remaining: List(String),
  app_config: Config,
  progress: Option(ProgressCallback),
  total: Int,
  index: Int,
  accumulator: List(FetchResult),
  dependencies: deps.Dependencies,
) -> List(FetchResult) {
  case remaining {
    [] -> list.reverse(accumulator)
    [name, ..rest] -> {
      report_progress(progress, FetchingVersions(name, index + 1, total))
      let fetch_results = jobs.fetch_versions([name], app_config, dependencies)
      let single_result = case fetch_results {
        [result] -> {
          report_fetch_result(result, progress)
          result
        }
        _ ->
          jobs.FetchResult(
            package_name: name,
            result: Error(hex_client.RequestError("Unexpected result")),
          )
      }
      fetch_all_versions_loop(
        rest,
        app_config,
        progress,
        total,
        index + 1,
        [single_result, ..accumulator],
        dependencies,
      )
    }
  }
}

fn report_fetch_result(
  fetch_result: FetchResult,
  progress: Option(ProgressCallback),
) -> Nil {
  case fetch_result.result {
    Ok(hex_result) ->
      report_progress(
        progress,
        FetchedVersions(
          fetch_result.package_name,
          list.length(hex_result.versions),
        ),
      )
    Error(_) -> Nil
  }
}

fn get_current_versions(
  project_path: String,
  package_names: List(String),
  filesystem: deps.FileSystem,
) -> Dict(String, Version) {
  case project.read_manifest(project_path, filesystem) {
    Ok(content) -> parse_manifest_versions(content, package_names)
    Error(_) -> dict.new()
  }
}

fn parse_manifest_versions(
  content: String,
  package_names: List(String),
) -> Dict(String, Version) {
  let package_set = set.from_list(package_names)
  case tom.parse(content) {
    Ok(parsed) -> extract_manifest_versions(parsed, package_set)
    Error(_) -> dict.new()
  }
}

import tom

fn extract_manifest_versions(
  parsed: Dict(String, tom.Toml),
  package_set: Set(String),
) -> Dict(String, Version) {
  case tom.get_array(parsed, ["packages"]) {
    Ok(packages_array) ->
      extract_versions_loop(packages_array, package_set, dict.new())
    Error(_) -> dict.new()
  }
}

fn extract_versions_loop(
  remaining: List(tom.Toml),
  package_set: Set(String),
  accumulator: Dict(String, Version),
) -> Dict(String, Version) {
  case remaining {
    [] -> accumulator
    [package_toml, ..rest] -> {
      let new_accumulator =
        extract_single_version(package_toml, package_set, accumulator)
      extract_versions_loop(rest, package_set, new_accumulator)
    }
  }
}

fn extract_single_version(
  package_toml: tom.Toml,
  package_set: Set(String),
  accumulator: Dict(String, Version),
) -> Dict(String, Version) {
  case package_toml {
    tom.Table(package_dict) ->
      try_extract_version(package_dict, package_set, accumulator)
    tom.InlineTable(package_dict) ->
      try_extract_version(package_dict, package_set, accumulator)
    _ -> accumulator
  }
}

fn try_extract_version(
  package_dict: Dict(String, tom.Toml),
  package_set: Set(String),
  accumulator: Dict(String, Version),
) -> Dict(String, Version) {
  case
    tom.get_string(package_dict, ["name"]),
    tom.get_string(package_dict, ["version"])
  {
    Ok(name), Ok(version_string) ->
      try_insert_version(name, version_string, package_set, accumulator)
    _, _ -> accumulator
  }
}

fn try_insert_version(
  name: String,
  version_string: String,
  package_set: Set(String),
  accumulator: Dict(String, Version),
) -> Dict(String, Version) {
  case set.contains(package_set, name) {
    True -> parse_and_insert_version(name, version_string, accumulator)
    False -> accumulator
  }
}

fn parse_and_insert_version(
  name: String,
  version_string: String,
  accumulator: Dict(String, Version),
) -> Dict(String, Version) {
  case version.parse(version_string) {
    Ok(parsed_version) -> dict.insert(accumulator, name, parsed_version)
    Error(_) -> accumulator
  }
}

fn run_all_tests(
  project_path: String,
  test_jobs: List(jobs.DependencyTestJob),
  original_toml: String,
  our_packages: Set(String),
  theoretical_minimums: Dict(String, Version),
  progress: Option(ProgressCallback),
  dependencies: deps.Dependencies,
) -> List(tester.TestResult) {
  list.map(test_jobs, run_single_test(
    project_path,
    original_toml,
    our_packages,
    theoretical_minimums,
    progress,
    dependencies,
    _,
  ))
}

fn run_single_test(
  project_path: String,
  original_toml: String,
  our_packages: Set(String),
  theoretical_minimums: Dict(String, Version),
  progress: Option(ProgressCallback),
  dependencies: deps.Dependencies,
  job: jobs.DependencyTestJob,
) -> tester.TestResult {
  let viable_versions =
    constraint_matrix.filter_viable_versions(
      job.package_name,
      job.versions,
      theoretical_minimums,
    )

  report_progress(
    progress,
    TestingPackage(job.package_name, list.length(viable_versions)),
  )

  tester.test_dependency(
    project_path,
    job.package_name,
    job.constraint,
    viable_versions,
    job.current_version,
    original_toml,
    our_packages,
    dependencies,
  )
}

fn run_combination_test(
  project_path: String,
  test_results: List(tester.TestResult),
  original_toml: String,
  our_packages: Set(String),
  progress: Option(ProgressCallback),
  dependencies: deps.Dependencies,
) -> CombinationResult {
  let minimums = list.filter_map(test_results, extract_package_with_minimum)

  report_progress(progress, TestingCombination(list.length(minimums)))

  let tester_result =
    tester.test_minimum_combination(
      project_path,
      test_results,
      original_toml,
      our_packages,
      dependencies,
    )

  convert_combination_result(tester_result)
}

fn extract_package_with_minimum(
  test_result: tester.TestResult,
) -> Result(String, Nil) {
  case test_result.lowest_compatible {
    Some(_) -> Ok(test_result.package_name)
    None -> Error(Nil)
  }
}

fn convert_combination_result(
  tester_result: tester.CombinationTestResult,
) -> CombinationResult {
  case tester_result {
    tester.CombinationTestPassed(resolved) -> CombinationPassed(resolved)
    tester.CombinationTestFailed(error) -> CombinationFailed(error)
    tester.CombinationTestSkipped(reason) -> CombinationSkipped(reason)
  }
}

fn build_package_results(
  test_jobs: List(jobs.DependencyTestJob),
  test_results: List(tester.TestResult),
  dev_dependency_names: Set(String),
  excluded: List(String),
) -> List(PackageResult) {
  let excluded_set = set.from_list(excluded)
  let result_dict = build_result_dict(test_results)
  list.map(test_jobs, build_single_package_result(
    result_dict,
    dev_dependency_names,
    excluded_set,
    _,
  ))
}

fn build_result_dict(
  test_results: List(tester.TestResult),
) -> Dict(String, tester.TestResult) {
  list.fold(test_results, dict.new(), insert_test_result)
}

fn insert_test_result(
  accumulator: Dict(String, tester.TestResult),
  test_result: tester.TestResult,
) -> Dict(String, tester.TestResult) {
  dict.insert(accumulator, test_result.package_name, test_result)
}

fn build_single_package_result(
  result_dict: Dict(String, tester.TestResult),
  dev_dependency_names: Set(String),
  excluded_set: Set(String),
  job: jobs.DependencyTestJob,
) -> PackageResult {
  case set.contains(excluded_set, job.package_name) {
    True -> build_skipped_result(job, dev_dependency_names)
    False -> build_tested_result(job, result_dict, dev_dependency_names)
  }
}

fn build_skipped_result(
  job: jobs.DependencyTestJob,
  dev_dependency_names: Set(String),
) -> PackageResult {
  let is_dev = set.contains(dev_dependency_names, job.package_name)
  result.PackageResult(
    name: job.package_name,
    is_dev_dependency: is_dev,
    current_constraint: job.constraint,
    available_versions: job.versions,
    versions_tested: 0,
    versions_skipped: 0,
    lowest_compatible: None,
    highest_compatible: None,
    status: Skipped,
  )
}

fn build_tested_result(
  job: jobs.DependencyTestJob,
  result_dict: Dict(String, tester.TestResult),
  dev_dependency_names: Set(String),
) -> PackageResult {
  case dict.get(result_dict, job.package_name) {
    Ok(test_result) ->
      build_tested_result_from_test(job, test_result, dev_dependency_names)
    Error(_) -> build_skipped_result(job, dev_dependency_names)
  }
}

fn build_tested_result_from_test(
  job: jobs.DependencyTestJob,
  test_result: tester.TestResult,
  dev_dependency_names: Set(String),
) -> PackageResult {
  let lowest = convert_version_result(test_result.lowest_compatible)
  let highest = convert_version_result(test_result.highest_compatible)
  let status = determine_status(lowest, highest)
  let is_dev = set.contains(dev_dependency_names, job.package_name)

  result.PackageResult(
    name: job.package_name,
    is_dev_dependency: is_dev,
    current_constraint: job.constraint,
    available_versions: job.versions,
    versions_tested: list.length(job.versions),
    versions_skipped: 0,
    lowest_compatible: lowest,
    highest_compatible: highest,
    status: status,
  )
}

fn convert_version_result(
  tester_result: Option(tester.VersionTestResult),
) -> Option(CompatibleVersion) {
  case tester_result {
    Some(version_result) ->
      Some(result.CompatibleVersion(
        version: version_result.version,
        resolved_dependencies: version_result.resolved_deps,
      ))
    None -> None
  }
}

fn determine_status(
  lowest: Option(CompatibleVersion),
  highest: Option(CompatibleVersion),
) -> PackageStatus {
  case lowest, highest {
    Some(_), Some(_) -> FullRangeFound
    Some(_), None -> PartialRangeFound
    None, Some(_) -> PartialRangeFound
    None, None -> NoRangeFound
  }
}

fn report_progress(
  progress: Option(ProgressCallback),
  event: ProgressEvent,
) -> Nil {
  case progress {
    Some(callback) -> callback(event)
    None -> Nil
  }
}
