import dream_rangefinder/constraint_matrix.{ConstraintMatrix}
import dream_rangefinder/result.{
  type AnalysisResult, type CompatibleVersion, type PackageResult,
  type PackageStatus, AnalysisResult, CombinationSkipped, CompatibleVersion,
  PackageResult,
}
import dream_rangefinder/version.{type Version}
import gleam/dict
import gleam/option.{type Option, None, Some}

pub fn empty_analysis() -> AnalysisResult {
  AnalysisResult(
    project_path: "/test",
    started_at: "2025-01-01T00:00:00Z",
    duration_ms: 1000,
    test_commands: ["gleam test"],
    include_dev_dependencies: False,
    excluded_packages: [],
    packages: [],
    combination_test: CombinationSkipped("test"),
    constraint_matrix: ConstraintMatrix(
      packages: [],
      shared_dependencies: [],
      bottlenecks: [],
    ),
    errors: [],
  )
}

pub fn package_result(
  name: String,
  status: PackageStatus,
  versions_tested: Int,
  versions_skipped: Int,
) -> PackageResult {
  PackageResult(
    name: name,
    is_dev_dependency: False,
    current_constraint: ">= 1.0.0",
    available_versions: [],
    versions_tested: versions_tested,
    versions_skipped: versions_skipped,
    lowest_compatible: None,
    highest_compatible: None,
    status: status,
  )
}

pub fn package_with_lowest_compatible(
  name: String,
  status: PackageStatus,
  current_constraint: String,
  lowest_version: Version,
) -> PackageResult {
  PackageResult(
    name: name,
    is_dev_dependency: False,
    current_constraint: current_constraint,
    available_versions: [],
    versions_tested: 5,
    versions_skipped: 0,
    lowest_compatible: Some(CompatibleVersion(
      version: lowest_version,
      resolved_dependencies: dict.new(),
    )),
    highest_compatible: None,
    status: status,
  )
}

pub fn package_with_range(
  name: String,
  status: PackageStatus,
  lowest_version: Version,
  highest_version: Version,
) -> PackageResult {
  PackageResult(
    name: name,
    is_dev_dependency: False,
    current_constraint: ">= 1.0.0",
    available_versions: [],
    versions_tested: 5,
    versions_skipped: 0,
    lowest_compatible: Some(CompatibleVersion(
      version: lowest_version,
      resolved_dependencies: dict.new(),
    )),
    highest_compatible: Some(CompatibleVersion(
      version: highest_version,
      resolved_dependencies: dict.new(),
    )),
    status: status,
  )
}

pub fn compatible_version(version: Version) -> Option(CompatibleVersion) {
  Some(CompatibleVersion(version: version, resolved_dependencies: dict.new()))
}
