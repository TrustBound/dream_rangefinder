//// Dream Rangefinder
////
//// Automatically determines the lowest and highest compatible version ranges
//// for dependencies in a Gleam project by testing against Hex.pm releases.
////
//// ## CLI Usage
////
//// ```sh
//// # Run analysis and generate reports
//// gleam run -m dream_rangefinder
////
//// # Generate a config file template
//// gleam run -m dream_rangefinder init
////
//// # See all options
//// gleam run -m dream_rangefinder --help
//// ```
////
//// ## Programmatic Usage
////
//// ```gleam
//// import dream_rangefinder
//// import dream_rangefinder/config
////
//// let app_config = config.default()
//// case dream_rangefinder.analyze("./my-project", app_config, None) {
////   Ok(result) -> {
////     let report = dream_rangefinder.format_report(result, app_config)
////     // use report
////   }
////   Error(error) -> {
////     let message = dream_rangefinder.error_to_string(error)
////     // handle error
////   }
//// }
//// ```

import dream_rangefinder/analyze.{type ProgressCallback}
import dream_rangefinder/cli
import dream_rangefinder/config.{type Config, type ConfigError}
import dream_rangefinder/deps.{type FileSystem}
import dream_rangefinder/format
import dream_rangefinder/result.{type AnalysisError, type AnalysisResult}
import gleam/list
import gleam/option.{type Option}
import gleam/set

// Re-export types for public API
pub type ProgressEvent =
  analyze.ProgressEvent

// ============================================================================
// Public API
// ============================================================================

/// Analyze a Gleam project for dependency compatibility.
///
/// This is the main entry point for programmatic usage. It analyzes the
/// project at the given path and returns a structured result containing
/// all compatibility information.
///
/// ## Arguments
///
/// - `project_path`: Path to the Gleam project directory (containing gleam.toml)
/// - `app_config`: Configuration for the analysis (use `config.default()` for defaults)
/// - `progress`: Optional callback for progress reporting
///
/// ## Returns
///
/// - `Ok(AnalysisResult)`: Complete analysis results
/// - `Error(AnalysisError)`: Error that prevented analysis
///
/// ## Example
///
/// ```gleam
/// import dream_rangefinder
/// import dream_rangefinder/config
///
/// let app_config = config.default()
/// case dream_rangefinder.analyze(".", app_config, None) {
///   Ok(result) -> // use result
///   Error(error) -> // handle error
/// }
/// ```
pub fn analyze(
  project_path: String,
  app_config: Config,
  progress: Option(ProgressCallback),
) -> Result(AnalysisResult, AnalysisError) {
  analyze.analyze(project_path, app_config, progress)
}

/// Get the default configuration.
///
/// Returns a `Config` with sensible defaults:
/// - Output files: `COMPATIBILITY.md`, `COMPATIBILITY_REPORT.md`, `CONSTRAINT_ANALYSIS.md`
/// - Test command: `["gleam test"]`
/// - Rate limiting: 650ms between requests, 61s retry delay
/// - Dev deps excluded by default
///
/// ## Example
///
/// ```gleam
/// import dream_rangefinder/config
///
/// let app_config = config.default()
/// ```
pub fn default_config() -> Config {
  config.default()
}

/// Parse a configuration file.
///
/// Reads and parses a `compatibility.toml` file at the given path.
/// Returns an error if the file doesn't exist or contains invalid syntax.
///
/// ## Example
///
/// ```gleam
/// import dream_rangefinder
/// import dream_rangefinder/deps
///
/// let filesystem = deps.production().filesystem
/// case dream_rangefinder.parse_config("./compatibility.toml", filesystem) {
///   Ok(app_config) -> // use config
///   Error(error) -> // handle error
/// }
/// ```
pub fn parse_config(
  path: String,
  filesystem: FileSystem,
) -> Result(Config, ConfigError) {
  config.parse_file(path, filesystem)
}

/// Format an analysis result as the user-facing COMPATIBILITY.md content.
///
/// This generates a simple, clean table suitable for library users
/// to understand what versions are compatible.
///
/// ## Example
///
/// ```gleam
/// let markdown = dream_rangefinder.format_compatibility(result)
/// // Write to COMPATIBILITY.md
/// ```
pub fn format_compatibility(analysis: AnalysisResult) -> String {
  format.compatibility_markdown(analysis)
}

/// Format an analysis result as the detailed COMPATIBILITY_REPORT.md content.
///
/// This generates a comprehensive report for maintainers, including:
/// - Summary statistics
/// - Quick wins (packages where min can be lowered)
/// - Bottleneck analysis
/// - Resolved dependencies at boundaries
/// - Errors encountered
///
/// ## Example
///
/// ```gleam
/// let markdown = dream_rangefinder.format_report(result, app_config)
/// // Write to COMPATIBILITY_REPORT.md
/// ```
pub fn format_report(analysis: AnalysisResult, app_config: Config) -> String {
  format.report_markdown(analysis, app_config)
}

/// Format an analysis result as the CONSTRAINT_ANALYSIS.md content.
///
/// This generates a matrix showing what each package requires of shared
/// dependencies, useful for understanding constraint conflicts.
///
/// ## Example
///
/// ```gleam
/// let markdown = dream_rangefinder.format_matrix(result)
/// // Write to CONSTRAINT_ANALYSIS.md
/// ```
pub fn format_matrix(analysis: AnalysisResult) -> String {
  let dev_deps = get_dev_deps_set(analysis)
  format.matrix_markdown(analysis.constraint_matrix, dev_deps)
}

/// Convert an analysis error to a human-readable string.
///
/// ## Example
///
/// ```gleam
/// case dream_rangefinder.analyze(".", app_config, None) {
///   Error(error) -> io.println(dream_rangefinder.error_to_string(error))
///   Ok(_) -> Nil
/// }
/// ```
pub fn error_to_string(error: AnalysisError) -> String {
  result.error_to_string(error)
}

// ============================================================================
// CLI Entry Point
// ============================================================================

/// Main CLI entry point.
///
/// This function is called when running `gleam run -m dream_rangefinder`.
/// It parses command-line arguments and runs the analysis.
pub fn main() -> Nil {
  cli.main()
}

// ============================================================================
// Internal Helpers
// ============================================================================

fn get_dev_deps_set(analysis: AnalysisResult) -> set.Set(String) {
  analysis.packages
  |> filter_dev_dependency_packages
  |> extract_package_names
  |> set.from_list
}

fn filter_dev_dependency_packages(
  packages: List(result.PackageResult),
) -> List(result.PackageResult) {
  list.filter(packages, is_dev_dependency_package)
}

fn is_dev_dependency_package(package: result.PackageResult) -> Bool {
  package.is_dev_dependency
}

fn extract_package_names(packages: List(result.PackageResult)) -> List(String) {
  list.map(packages, get_package_name)
}

fn get_package_name(package: result.PackageResult) -> String {
  package.name
}
