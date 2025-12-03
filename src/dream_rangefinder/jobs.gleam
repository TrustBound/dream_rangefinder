//// Test job creation and filtering for dependency analysis.
////
//// This module provides the `DependencyTestJob` type and functions to create
//// and filter test jobs. Jobs represent units of work for testing whether
//// specific dependency versions are compatible.
////
//// All functions are pure and return structured data without I/O.

import dream_rangefinder/config.{type Config}
import dream_rangefinder/hex_client.{type HexError, type HexResult}
import dream_rangefinder/toml_parser.{type Dependency, HexDependency}
import dream_rangefinder/version.{type Version}
import gleam/dict
import gleam/erlang/process
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// Information needed to test a single dependency.
pub type DependencyTestJob {
  DependencyTestJob(
    /// Package name.
    package_name: String,
    /// Current constraint from gleam.toml.
    constraint: String,
    /// Available versions to test.
    versions: List(Version),
    /// Currently resolved version (if known).
    current_version: Option(Version),
  )
}

/// Result of fetching versions for multiple packages.
pub type FetchResult {
  FetchResult(
    /// Package name.
    package_name: String,
    /// Result of the fetch.
    result: Result(HexResult, HexError),
  )
}

/// Fetch versions for packages sequentially with delays to avoid rate limiting.
///
/// Returns a list of results for each package. Does not print progress;
/// the CLI handles that.
///
/// ## Example
///
/// ```gleam
/// let config = config.default()
/// let results = jobs.fetch_versions(["gleam_stdlib", "gleam_json"], config)
/// ```
pub fn fetch_versions(
  package_names: List(String),
  app_config: Config,
) -> List(FetchResult) {
  fetch_versions_loop(package_names, app_config.rate_limit_delay_ms, 0, [])
}

fn fetch_versions_loop(
  remaining: List(String),
  rate_limit_delay_ms: Int,
  index: Int,
  accumulator: List(FetchResult),
) -> List(FetchResult) {
  case remaining {
    [] -> list.reverse(accumulator)
    [name, ..rest] -> {
      case index > 0 {
        True -> process.sleep(rate_limit_delay_ms)
        False -> Nil
      }
      let fetch_result = hex_client.fetch_versions(name)
      let result = FetchResult(package_name: name, result: fetch_result)
      fetch_versions_loop(rest, rate_limit_delay_ms, index + 1, [
        result,
        ..accumulator
      ])
    }
  }
}

/// Prepare test jobs from dependencies and fetched versions.
///
/// Filters to only Hex dependencies and matches them with their fetched versions.
///
/// ## Example
///
/// ```gleam
/// let test_jobs = jobs.prepare_test_jobs(dependencies, fetch_results, current_versions)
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
pub fn count_total_versions(jobs: List(DependencyTestJob)) -> Int {
  list.fold(jobs, 0, add_job_version_count)
}

fn add_job_version_count(accumulator: Int, job: DependencyTestJob) -> Int {
  accumulator + list.length(job.versions)
}

