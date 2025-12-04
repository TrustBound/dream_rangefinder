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
//// ## Programmatic Usage (Builder API)
////
//// The recommended way to use Dream Rangefinder programmatically:
////
//// ```gleam
//// import dream_rangefinder
////
//// // Simple usage with defaults
//// case dream_rangefinder.new("./my-project") |> dream_rangefinder.run() {
////   Ok(result) -> {
////     let report = dream_rangefinder.format_report(result, config.default())
////     // use report
////   }
////   Error(error) -> {
////     let message = dream_rangefinder.error_to_string(error)
////     // handle error
////   }
//// }
//// ```
////
//// ## Advanced Usage (Custom Dependencies)
////
//// For testing or custom HTTP clients:
////
//// ```gleam
//// import dream_http_client/client
//// import dream_rangefinder
//// import dream_rangefinder/types
////
//// // Use a custom HTTP client (e.g., with recorder for tests)
//// let custom_client = client.new
////   |> client.scheme(http.Https)
////   |> client.host("hex.pm")
////   |> client.add_header("authorization", api_key)
////
//// case dream_rangefinder.new("./my-project")
////   |> dream_rangefinder.with_http_client(custom_client)
////   |> dream_rangefinder.with_console(types.silent_console())
////   |> dream_rangefinder.run()
//// {
////   Ok(result) -> // ...
////   Error(error) -> // ...
//// }
//// ```

import dream_http_client/client.{type ClientRequest}
import dream_rangefinder/analyze.{type ProgressCallback}
import dream_rangefinder/cli
import dream_rangefinder/config.{type Config, type ConfigError}
import dream_rangefinder/format
import dream_rangefinder/result.{type AnalysisError, type AnalysisResult}
import dream_rangefinder/types.{
  type Console, type FileSystem, type ShellRunner, production_console,
  production_filesystem, production_shell,
}
import envoy
import gleam/http
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result as gleam_result
import gleam/set

// Re-export types for public API
pub type ProgressEvent =
  analyze.ProgressEvent

// ============================================================================
// Builder API
// ============================================================================

/// Configuration builder for running analysis.
///
/// Create with `new(project_path)`, configure with `with_*` functions,
/// then execute with `run()`.
///
/// ## Example
///
/// ```gleam
/// dream_rangefinder.new("./my-project")
///   |> dream_rangefinder.with_config(my_config)
///   |> dream_rangefinder.run()
/// ```
pub opaque type Rangefinder {
  Rangefinder(
    project_path: String,
    config: Option(Config),
    http_client: Option(ClientRequest),
    filesystem: Option(FileSystem),
    shell: Option(ShellRunner),
    console: Option(Console),
    progress: Option(ProgressCallback),
  )
}

/// Create a new analysis builder for the given project path.
///
/// The project path should be a directory containing a `gleam.toml` file.
///
/// ## Example
///
/// ```gleam
/// let builder = dream_rangefinder.new("./my-project")
/// ```
pub fn new(project_path: String) -> Rangefinder {
  Rangefinder(
    project_path: project_path,
    config: None,
    http_client: None,
    filesystem: None,
    shell: None,
    console: None,
    progress: None,
  )
}

/// Set the configuration for analysis.
///
/// If not called, uses `config.default()`.
///
/// ## Example
///
/// ```gleam
/// dream_rangefinder.new(".")
///   |> dream_rangefinder.with_config(config.default())
/// ```
pub fn with_config(builder: Rangefinder, app_config: Config) -> Rangefinder {
  Rangefinder(..builder, config: Some(app_config))
}

/// Set a custom HTTP client for Hex API calls.
///
/// If not called, creates a default client with the HEX_API_KEY from environment.
///
/// This is useful for:
/// - Testing with recorded HTTP responses
/// - Custom authentication
/// - Rate limiting configurations
///
/// ## Example
///
/// ```gleam
/// let custom_client = client.new
///   |> client.scheme(http.Https)
///   |> client.host("hex.pm")
///   |> client.add_header("authorization", my_api_key)
///
/// dream_rangefinder.new(".")
///   |> dream_rangefinder.with_http_client(custom_client)
/// ```
pub fn with_http_client(
  builder: Rangefinder,
  http_client: ClientRequest,
) -> Rangefinder {
  Rangefinder(..builder, http_client: Some(http_client))
}

/// Set a custom filesystem implementation.
///
/// If not called, uses real filesystem operations via simplifile.
///
/// This is useful for testing without touching the actual filesystem.
///
/// ## Example
///
/// ```gleam
/// let mock_fs = types.FileSystem(
///   read: fn(_) { Ok("mock content") },
///   write: fn(_, _) { Ok(Nil) },
///   delete: fn(_) { Ok(Nil) },
///   is_file: fn(_) { Ok(True) },
/// )
///
/// dream_rangefinder.new(".")
///   |> dream_rangefinder.with_filesystem(mock_fs)
/// ```
pub fn with_filesystem(
  builder: Rangefinder,
  filesystem: FileSystem,
) -> Rangefinder {
  Rangefinder(..builder, filesystem: Some(filesystem))
}

/// Set a custom shell runner.
///
/// If not called, uses real shell command execution.
///
/// This is useful for testing without running actual shell commands.
///
/// ## Example
///
/// ```gleam
/// let mock_shell = types.ShellRunner(
///   run: fn(_) { 0 },
///   run_with_output: fn(_) { #(0, "ok") },
/// )
///
/// dream_rangefinder.new(".")
///   |> dream_rangefinder.with_shell(mock_shell)
/// ```
pub fn with_shell(builder: Rangefinder, shell: ShellRunner) -> Rangefinder {
  Rangefinder(..builder, shell: Some(shell))
}

/// Set a custom console for output.
///
/// If not called, uses standard output via `io.println`.
///
/// Use `types.silent_console()` for quiet operation in tests.
///
/// ## Example
///
/// ```gleam
/// // Silent for tests
/// dream_rangefinder.new(".")
///   |> dream_rangefinder.with_console(types.silent_console())
///
/// // Or capture output
/// let captured = []
/// let capturing_console = types.Console(
///   println: fn(msg) { captured = [msg, ..captured] },
/// )
/// ```
pub fn with_console(builder: Rangefinder, console: Console) -> Rangefinder {
  Rangefinder(..builder, console: Some(console))
}

/// Set a progress callback for real-time progress updates.
///
/// The callback receives `ProgressEvent` values as analysis proceeds.
///
/// ## Example
///
/// ```gleam
/// let progress = fn(event) {
///   case event {
///     dream_rangefinder.FetchingVersions(name, i, total) ->
///       io.println("Fetching " <> name <> " (" <> int.to_string(i) <> "/" <> int.to_string(total) <> ")")
///     _ -> Nil
///   }
/// }
///
/// dream_rangefinder.new(".")
///   |> dream_rangefinder.with_progress(progress)
/// ```
pub fn with_progress(
  builder: Rangefinder,
  progress: ProgressCallback,
) -> Rangefinder {
  Rangefinder(..builder, progress: Some(progress))
}

/// Execute the analysis with the configured options.
///
/// This creates default implementations for any dependencies not explicitly set,
/// then runs the full compatibility analysis.
///
/// ## Returns
///
/// - `Ok(AnalysisResult)`: Complete analysis results
/// - `Error(AnalysisError)`: Fatal error that prevented analysis
///
/// ## Example
///
/// ```gleam
/// case dream_rangefinder.new(".") |> dream_rangefinder.run() {
///   Ok(result) -> {
///     io.println("Analysis complete!")
///     let markdown = dream_rangefinder.format_compatibility(result)
///     // write to file
///   }
///   Error(error) -> {
///     io.println("Error: " <> dream_rangefinder.error_to_string(error))
///   }
/// }
/// ```
pub fn run(builder: Rangefinder) -> Result(AnalysisResult, AnalysisError) {
  // Use provided or default config
  let app_config = option.unwrap(builder.config, config.default())

  // Use provided or default filesystem
  let filesystem = option.unwrap(builder.filesystem, production_filesystem())

  // Use provided or default shell
  let shell = option.unwrap(builder.shell, production_shell())

  // Use provided or default console
  let console = option.unwrap(builder.console, production_console())

  // Use provided or create default HTTP client
  use http_client <- gleam_result.try(resolve_http_client(builder.http_client))

  // Run the analysis
  analyze.analyze(
    builder.project_path,
    app_config,
    builder.progress,
    http_client,
    filesystem,
    shell,
    console,
  )
}

fn resolve_http_client(
  provided: Option(ClientRequest),
) -> Result(ClientRequest, AnalysisError) {
  case provided {
    Some(client_request) -> Ok(client_request)
    None -> create_default_http_client()
  }
}

fn create_default_http_client() -> Result(ClientRequest, AnalysisError) {
  case envoy.get("HEX_API_KEY") {
    Ok(api_key) -> {
      let http_client =
        client.new
        |> client.scheme(http.Https)
        |> client.host("hex.pm")
        |> client.add_header("authorization", api_key)
      Ok(http_client)
    }
    Error(_) ->
      Error(result.AuthenticationError(
        "HEX_API_KEY environment variable not set. "
        <> "Get an API key from https://hex.pm/settings",
      ))
  }
}

// ============================================================================
// Legacy API (for backward compatibility)
// ============================================================================

/// Analyze a Gleam project for dependency compatibility.
///
/// This is a convenience wrapper around the builder API with production defaults.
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
  let builder =
    new(project_path)
    |> with_config(app_config)

  let builder_with_progress = case progress {
    Some(callback) -> with_progress(builder, callback)
    None -> builder
  }

  run(builder_with_progress)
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
/// import dream_rangefinder/types
///
/// let filesystem = types.production_filesystem()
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
