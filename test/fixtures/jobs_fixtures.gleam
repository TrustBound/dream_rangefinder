import dream_rangefinder/hex_client.{HexResult}
import dream_rangefinder/jobs.{
  type DependencyTestJob, type FetchResult, DependencyTestJob, FetchResult,
}
import dream_rangefinder/version.{type Version}
import gleam/option.{None}

pub fn fetch_result(
  package_name: String,
  versions: List(Version),
) -> FetchResult {
  FetchResult(
    package_name: package_name,
    result: Ok(HexResult(package_name: package_name, versions: versions)),
  )
}

pub fn test_job(package_name: String, versions: List(Version)) -> DependencyTestJob {
  DependencyTestJob(
    package_name: package_name,
    constraint: ">= 1.0.0",
    versions: versions,
    current_version: None,
  )
}

