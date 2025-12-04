//// Test job creation and filtering for dependency analysis.
////
//// This module provides types and functions to create and filter test jobs.
//// A test job represents a unit of work: testing whether specific versions
//// of a dependency are compatible with the project.
////
//// ## Pipeline
////
//// The typical workflow is:
////
//// 1. Fetch versions from Hex using `fetch_versions`
//// 2. Prepare jobs using `prepare_test_jobs`
//// 3. Filter jobs based on configuration using `filter_excluded`, etc.
//// 4. Execute jobs via the tester module
////
//// ## Example
////
//// ```gleam
//// import dream_http_client/client
//// import dream_rangefinder/jobs
//// import dream_rangefinder/toml_parser
//// import dream_rangefinder/types
//// import gleam/http
////
//// // Set up HTTP client and console
//// let http_client = client.new
////   |> client.scheme(http.Https)
////   |> client.host("hex.pm")
////   |> client.add_header("authorization", api_key)
////
//// let console = types.production_console()
////
//// // Parse gleam.toml
//// let assert Ok(parsed) = toml_parser.parse_file("./gleam.toml", filesystem)
//// let dependencies = toml_parser.filter_hex_dependencies(parsed.dependencies)
//// let package_names = list.map(dependencies, toml_parser.get_name)
////
//// // Fetch versions with rate limiting
//// let app_config = config.default()
//// let fetch_results = jobs.fetch_versions(package_names, app_config, http_client, console)
////
//// // Create test jobs
//// let test_jobs = jobs.prepare_test_jobs(dependencies, fetch_results, current_versions)
////
//// // Filter out excluded packages
//// let filtered = jobs.filter_excluded(test_jobs, ["some_package"])
//// ```
////
//// All functions in this module are pure and return structured data without I/O.

import dream_http_client/client.{type ClientRequest}
import dream_rangefinder/config.{type Config}
import dream_rangefinder/hex_client.{type HexError, type HexResult}
import dream_rangefinder/toml_parser.{type Dependency, HexDependency}
import dream_rangefinder/types.{type Console}
import dream_rangefinder/version.{type Version}
import gleam/dict
import gleam/erlang/process
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// Information needed to test a single dependency.
///
/// Represents a unit of work for testing whether specific versions
/// of a dependency are compatible with the project.
///
/// ## Fields
///
/// - `package_name`: The name of the package to test
/// - `constraint`: Current version constraint from gleam.toml
/// - `versions`: List of available versions to test
/// - `current_version`: The version currently resolved (for optimization)
///
/// ## Example
///
/// ```gleam
/// DependencyTestJob(
///   package_name: "gleam_stdlib",
///   constraint: ">= 0.34.0",
///   versions: [Version(0, 34, 0), Version(0, 35, 0), Version(0, 36, 0)],
///   current_version: Some(Version(0, 36, 0)),
/// )
/// ```
pub type DependencyTestJob {
  DependencyTestJob(
    /// Package name on hex.pm.
    package_name: String,
    /// Current version constraint from gleam.toml.
    constraint: String,
    /// Available versions to test (from Hex).
    versions: List(Version),
    /// Currently resolved version (used to optimize binary search).
    current_version: Option(Version),
  )
}

/// Result of fetching versions for a single package.
///
/// Wraps the Hex client result with the package name for tracking.
///
/// ## Fields
///
/// - `package_name`: The package that was fetched
/// - `result`: The fetch result (success or error)
pub type FetchResult {
  FetchResult(
    /// The name of the package.
    package_name: String,
    /// The result of fetching versions.
    result: Result(HexResult, HexError),
  )
}

/// Fetch versions for packages sequentially with delays to avoid rate limiting.
///
/// Fetches versions for each package in the list, with a configurable delay
/// between requests to avoid hitting Hex.pm rate limits.
///
/// ## Arguments
///
/// - `package_names`: List of package names to fetch versions for
/// - `app_config`: Configuration containing rate limit settings
/// - `http_client`: Pre-configured HTTP client with auth headers
/// - `console`: Console for progress output
///
/// ## Returns
///
/// A list of `FetchResult` for each package, in the same order as the input.
///
/// ## Example
///
/// ```gleam
/// import dream_http_client/client
/// import gleam/http
///
/// let http_client = client.new
///   |> client.scheme(http.Https)
///   |> client.host("hex.pm")
///   |> client.add_header("authorization", api_key)
///
/// let console = types.production_console()
/// let app_config = config.default()
///
/// let results = jobs.fetch_versions(
///   ["gleam_stdlib", "gleam_json"],
///   app_config,
///   http_client,
///   console,
/// )
///
/// list.each(results, fn(fetch_result) {
///   case fetch_result.result {
///     Ok(hex_result) -> {
///       console.println(fetch_result.package_name <> ": ok")
///     }
///     Error(_) -> console.println(fetch_result.package_name <> ": failed")
///   }
/// })
/// ```
pub fn fetch_versions(
  package_names: List(String),
  app_config: Config,
  http_client: ClientRequest,
  console: Console,
) -> List(FetchResult) {
  fetch_versions_loop(
    package_names,
    app_config.rate_limit_delay_ms,
    0,
    [],
    http_client,
    console,
  )
}

fn fetch_versions_loop(
  remaining: List(String),
  rate_limit_delay_ms: Int,
  index: Int,
  accumulator: List(FetchResult),
  http_client: ClientRequest,
  console: Console,
) -> List(FetchResult) {
  case remaining {
    [] -> list.reverse(accumulator)
    [name, ..rest] -> {
      apply_rate_limit_delay(index, rate_limit_delay_ms)
      let fetch_result = hex_client.fetch_versions(name, http_client, console)
      let result = FetchResult(package_name: name, result: fetch_result)
      fetch_versions_loop(rest, rate_limit_delay_ms, index + 1, [
        result,
        ..accumulator
      ], http_client, console)
    }
  }
}

fn apply_rate_limit_delay(index: Int, delay_ms: Int) -> Nil {
  case index > 0 {
    True -> process.sleep(delay_ms)
    False -> Nil
  }
}

/// Prepare test jobs from dependencies and fetched versions.
///
/// Matches dependencies from gleam.toml with their fetched version lists
/// and creates test jobs. Only Hex dependencies are included; Git and
/// path dependencies are filtered out.
///
/// ## Arguments
///
/// - `dependencies`: List of dependencies from gleam.toml
/// - `fetch_results`: Results from `fetch_versions`
/// - `current_versions`: Map of package names to their currently resolved versions
///
/// ## Returns
///
/// A list of `DependencyTestJob` ready for testing.
///
/// ## Example
///
/// ```gleam
/// let test_jobs = jobs.prepare_test_jobs(
///   dependencies,
///   fetch_results,
///   current_versions,
/// )
/// // test_jobs now contains jobs for each Hex dependency
/// ```
pub fn prepare_test_jobs(
  dependencies: List(Dependency),
  fetch_results: List(FetchResult),
  current_versions: dict.Dict(String, Version),
) -> List(DependencyTestJob) {
  list.filter_map(dependencies, prepare_single_job(
    fetch_results,
    current_versions,
    _,
  ))
}

fn prepare_single_job(
  fetch_results: List(FetchResult),
  current_versions: dict.Dict(String, Version),
  dependency: Dependency,
) -> Result(DependencyTestJob, Nil) {
  case dependency {
    HexDependency(name, constraint) ->
      build_job_for_hex_dependency(
        name,
        constraint,
        fetch_results,
        current_versions,
      )
    _ -> Error(Nil)
  }
}

fn build_job_for_hex_dependency(
  name: String,
  constraint: String,
  fetch_results: List(FetchResult),
  current_versions: dict.Dict(String, Version),
) -> Result(DependencyTestJob, Nil) {
  case find_versions_for_package(name, fetch_results) {
    Some(versions) ->
      Ok(DependencyTestJob(
        package_name: name,
        constraint: constraint,
        versions: versions,
        current_version: dict.get(current_versions, name) |> result_to_option,
      ))
    None -> Error(Nil)
  }
}

/// Find versions for a specific package from the fetch results.
fn find_versions_for_package(
  name: String,
  results: List(FetchResult),
) -> Option(List(Version)) {
  results
  |> list.find(has_package_name(name, _))
  |> result.map(extract_versions_from_result)
  |> result.flatten
  |> result_to_option
}

fn has_package_name(name: String, fetch_result: FetchResult) -> Bool {
  fetch_result.package_name == name
}

fn extract_versions_from_result(
  fetch_result: FetchResult,
) -> Result(List(Version), Nil) {
  case fetch_result.result {
    Ok(hex_result) -> Ok(hex_result.versions)
    Error(_) -> Error(Nil)
  }
}

/// Convert Result to Option.
fn result_to_option(r: Result(a, b)) -> Option(a) {
  case r {
    Ok(value) -> Some(value)
    Error(_) -> None
  }
}

/// Filter jobs to exclude specific packages.
///
/// Removes test jobs for packages that should be excluded from analysis.
///
/// ## Arguments
///
/// - `jobs`: List of test jobs to filter
/// - `excluded`: List of package names to exclude
///
/// ## Returns
///
/// A new list with the excluded packages removed.
///
/// ## Example
///
/// ```gleam
/// let filtered = jobs.filter_excluded(all_jobs, ["gleeunit", "birdie"])
/// // filtered now excludes test framework packages
/// ```
pub fn filter_excluded(
  jobs: List(DependencyTestJob),
  excluded: List(String),
) -> List(DependencyTestJob) {
  let excluded_set = set.from_list(excluded)
  list.filter(jobs, is_not_excluded(excluded_set, _))
}

fn is_not_excluded(excluded_set: Set(String), job: DependencyTestJob) -> Bool {
  !set.contains(excluded_set, job.package_name)
}

/// Filter jobs to only include dev dependencies.
///
/// Keeps only packages that are in the dev-dependencies set.
///
/// ## Arguments
///
/// - `jobs`: List of test jobs to filter
/// - `dev_dependencies`: Set of dev dependency package names
///
/// ## Returns
///
/// A new list containing only dev dependency jobs.
///
/// ## Example
///
/// ```gleam
/// let dev_only = jobs.filter_dev_only(all_jobs, dev_dependency_names)
/// // dev_only now contains only jobs for dev dependencies
/// ```
pub fn filter_dev_only(
  jobs: List(DependencyTestJob),
  dev_dependencies: Set(String),
) -> List(DependencyTestJob) {
  list.filter(jobs, is_dev_dependency(dev_dependencies, _))
}

fn is_dev_dependency(
  dev_dependencies: Set(String),
  job: DependencyTestJob,
) -> Bool {
  set.contains(dev_dependencies, job.package_name)
}

/// Filter jobs to exclude dev dependencies.
///
/// Removes dev dependencies, keeping only production dependencies.
///
/// ## Arguments
///
/// - `jobs`: List of test jobs to filter
/// - `dev_dependencies`: Set of dev dependency package names
///
/// ## Returns
///
/// A new list containing only production dependency jobs.
///
/// ## Example
///
/// ```gleam
/// let prod_only = jobs.filter_exclude_dev(all_jobs, dev_dependency_names)
/// // prod_only now contains only production dependencies
/// ```
pub fn filter_exclude_dev(
  jobs: List(DependencyTestJob),
  dev_dependencies: Set(String),
) -> List(DependencyTestJob) {
  list.filter(jobs, is_not_dev_dependency(dev_dependencies, _))
}

fn is_not_dev_dependency(
  dev_dependencies: Set(String),
  job: DependencyTestJob,
) -> Bool {
  !set.contains(dev_dependencies, job.package_name)
}

/// Count total versions across all jobs.
///
/// Useful for progress reporting and estimating test duration.
///
/// ## Arguments
///
/// - `jobs`: List of test jobs
///
/// ## Returns
///
/// The total number of versions across all jobs.
///
/// ## Example
///
/// ```gleam
/// let total = jobs.count_total_versions(test_jobs)
/// io.println("Testing " <> int.to_string(total) <> " total versions")
/// ```
pub fn count_total_versions(jobs: List(DependencyTestJob)) -> Int {
  list.fold(jobs, 0, add_job_version_count)
}

fn add_job_version_count(accumulator: Int, job: DependencyTestJob) -> Int {
  accumulator + list.length(job.versions)
}
