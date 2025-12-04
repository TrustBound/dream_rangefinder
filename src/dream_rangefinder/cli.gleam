//// Command-line interface for Dream Rangefinder.
////
//// This module provides the CLI entry point for running Dream Rangefinder
//// as a command-line tool. It handles argument parsing, progress display,
//// and file output, acting as a thin wrapper around the core library API.
////
//// ## Installation
////
//// Add Dream Rangefinder as a dev dependency:
////
//// ```bash
//// gleam add --dev dream_rangefinder
//// ```
////
//// ## Usage
////
//// Run analysis with default settings:
////
//// ```bash
//// gleam run -m dream_rangefinder
//// ```
////
//// Generate a configuration template:
////
//// ```bash
//// gleam run -m dream_rangefinder init
//// ```
////
//// ## Command-Line Options
////
//// ```
//// OPTIONS:
////     -h, --help                  Show help message
////     -v, --version               Show version
////
////     --project <path>            Path to project directory (default: .)
////     --config <path>             Path to compatibility.toml config file
////
//// OUTPUT OPTIONS:
////     --compatibility-file <path> Output path for COMPATIBILITY.md
////     --report-file <path>        Output path for COMPATIBILITY_REPORT.md
////     --matrix-file <path>        Output path for CONSTRAINT_ANALYSIS.md
////
//// TESTING OPTIONS:
////     --include-dev-deps          Include dev dependencies in analysis
////     --exclude <package>         Exclude package from analysis (repeatable)
////     --test-command <cmd>        Test command to run (repeatable)
////     --resolve-only              Only verify resolution, skip tests
////
//// API OPTIONS:
////     --rate-limit-delay <ms>     Delay between API calls (default: 650)
////     --retry-delay <ms>          Delay before retry on rate limit (default: 61000)
////     --max-retries <n>           Max retries on rate limit (default: 3)
////
//// CI OPTIONS:
////     --strict                    Exit with code 2 if issues found
//// ```
////
//// ## Exit Codes
////
//// - `0`: Success, no issues found
//// - `1`: Error (invalid arguments, file errors, etc.)
//// - `2`: Issues found in strict mode (missing ranges, combination test failure)
////
//// ## Configuration File
////
//// The CLI can read settings from a `compatibility.toml` file. Use `init` to
//// generate a template. CLI flags override config file values.
////
//// ## Examples
////
//// Include dev dependencies:
////
//// ```bash
//// gleam run -m dream_rangefinder --include-dev-deps
//// ```
////
//// Exclude specific packages:
////
//// ```bash
//// gleam run -m dream_rangefinder --exclude gleeunit --exclude some_other_pkg
//// ```
////
//// Use custom test command:
////
//// ```bash
//// gleam run -m dream_rangefinder --test-command "gleam test -- --only unit"
//// ```
////
//// Run in strict mode for CI:
////
//// ```bash
//// gleam run -m dream_rangefinder --strict
//// ```

import argv
import dream_http_client/client
import dream_rangefinder/analyze.{type ProgressEvent}
import dream_rangefinder/config.{type Config}
import dream_rangefinder/format
import dream_rangefinder/result
import dream_rangefinder/types
import envoy
import gleam/http
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set as gleam_set
import gleam/string
import simplifile

/// Exit code indicating successful execution with no issues.
///
/// This code is returned when the analysis completes successfully and
/// (in strict mode) no compatibility issues were found.
pub const exit_success = 0

/// Exit code indicating an error occurred.
///
/// This code is returned for errors such as:
/// - Invalid command-line arguments
/// - Configuration file parse errors
/// - Project not found
/// - File I/O errors
/// - API authentication failures
pub const exit_error = 1

/// Exit code indicating issues were found in strict mode.
///
/// This code is returned only when `--strict` is enabled and the analysis
/// found compatibility issues such as:
/// - A package with no compatible range found
/// - A package with only partial range found
/// - The combination test of all minimums failed
///
/// This exit code allows CI pipelines to detect and fail on compatibility
/// regressions.
pub const exit_strict_failure = 2

/// Main entry point for the CLI.
///
/// This function is called when running `gleam run -m dream_rangefinder`.
/// It loads command-line arguments from the system and delegates to `run`.
///
/// ## Behavior
///
/// 1. Loads arguments from `argv`
/// 2. Parses arguments to determine the command
/// 3. Executes the appropriate action (help, version, init, or analysis)
/// 4. Exits with an appropriate exit code
///
/// ## Side Effects
///
/// - Prints progress and results to stdout
/// - Writes report files to disk
/// - May exit the process with a non-zero code on errors
pub fn main() -> Nil {
  let args = argv.load().arguments
  run(args)
}

/// Runs the CLI with explicit arguments.
///
/// This function is useful for testing the CLI without actually invoking it
/// from the command line. It accepts the same arguments that would be passed
/// on the command line.
///
/// ## Parameters
///
/// - `args`: List of command-line arguments (excluding the program name)
///
/// ## Example
///
/// ```gleam
/// // Equivalent to: gleam run -m dream_rangefinder --strict
/// cli.run(["--strict"])
///
/// // Equivalent to: gleam run -m dream_rangefinder init
/// cli.run(["init"])
///
/// // Equivalent to: gleam run -m dream_rangefinder --help
/// cli.run(["--help"])
/// ```
///
/// ## Behavior
///
/// The function parses the arguments and executes one of:
/// - `ShowHelp`: Prints help text and returns
/// - `ShowVersion`: Prints version and returns
/// - `Init`: Creates a `compatibility.toml` template
/// - `RunAnalysis`: Runs the full compatibility analysis
/// - `ParseError`: Prints error message and exits with code 1
pub fn run(args: List(String)) -> Nil {
  case parse_args(args) {
    ShowHelp -> print_help()
    ShowVersion -> print_version()
    Init(project_path) -> run_init(project_path)
    RunAnalysis(options) -> run_analysis(options)
    ParseError(message) -> handle_parse_error(message)
  }
}

fn handle_parse_error(message: String) -> Nil {
  io.println("Error: " <> message)
  io.println("Use --help for usage information.")
  exit(exit_error)
}

/// Parsed CLI command.
type Command {
  ShowHelp
  ShowVersion
  Init(project_path: String)
  RunAnalysis(options: CliOptions)
  ParseError(message: String)
}

/// CLI options for running analysis.
type CliOptions {
  CliOptions(
    project_path: String,
    config_path: Option(String),
    compatibility_file: Option(String),
    report_file: Option(String),
    matrix_file: Option(String),
    include_dev_dependencies: Bool,
    exclude: List(String),
    test_commands: List(String),
    resolve_only: Bool,
    rate_limit_delay_ms: Option(Int),
    retry_delay_ms: Option(Int),
    max_retries: Option(Int),
    strict: Bool,
  )
}

fn default_options() -> CliOptions {
  CliOptions(
    project_path: ".",
    config_path: None,
    compatibility_file: None,
    report_file: None,
    matrix_file: None,
    include_dev_dependencies: False,
    exclude: [],
    test_commands: [],
    resolve_only: False,
    rate_limit_delay_ms: None,
    retry_delay_ms: None,
    max_retries: None,
    strict: False,
  )
}

/// Parse command-line arguments.
fn parse_args(args: List(String)) -> Command {
  parse_args_helper(args, default_options(), False)
}

fn parse_args_helper(
  args: List(String),
  options: CliOptions,
  is_init: Bool,
) -> Command {
  case args {
    [] -> finalize_command(options, is_init)
    ["--help", ..] -> ShowHelp
    ["-h", ..] -> ShowHelp
    ["--version", ..] -> ShowVersion
    ["-v", ..] -> ShowVersion
    ["init", ..rest] -> parse_args_helper(rest, options, True)
    ["--config", path, ..rest] ->
      parse_args_helper(
        rest,
        CliOptions(..options, config_path: Some(path)),
        is_init,
      )
    ["--project", path, ..rest] ->
      parse_args_helper(
        rest,
        CliOptions(..options, project_path: path),
        is_init,
      )
    ["--compatibility-file", path, ..rest] ->
      parse_args_helper(
        rest,
        CliOptions(..options, compatibility_file: Some(path)),
        is_init,
      )
    ["--report-file", path, ..rest] ->
      parse_args_helper(
        rest,
        CliOptions(..options, report_file: Some(path)),
        is_init,
      )
    ["--matrix-file", path, ..rest] ->
      parse_args_helper(
        rest,
        CliOptions(..options, matrix_file: Some(path)),
        is_init,
      )
    ["--include-dev-deps", ..rest] ->
      parse_args_helper(
        rest,
        CliOptions(..options, include_dev_dependencies: True),
        is_init,
      )
    ["--exclude", package_name, ..rest] ->
      parse_args_helper(
        rest,
        CliOptions(..options, exclude: [package_name, ..options.exclude]),
        is_init,
      )
    ["--test-command", command, ..rest] ->
      parse_args_helper(
        rest,
        CliOptions(..options, test_commands: [command, ..options.test_commands]),
        is_init,
      )
    ["--resolve-only", ..rest] ->
      parse_args_helper(
        rest,
        CliOptions(..options, resolve_only: True),
        is_init,
      )
    ["--rate-limit-delay", milliseconds_string, ..rest] ->
      parse_rate_limit_delay(milliseconds_string, rest, options, is_init)
    ["--retry-delay", milliseconds_string, ..rest] ->
      parse_retry_delay(milliseconds_string, rest, options, is_init)
    ["--max-retries", count_string, ..rest] ->
      parse_max_retries(count_string, rest, options, is_init)
    ["--strict", ..rest] ->
      parse_args_helper(rest, CliOptions(..options, strict: True), is_init)
    [unknown, ..] -> ParseError("Unknown option: " <> unknown)
  }
}

fn finalize_command(options: CliOptions, is_init: Bool) -> Command {
  case is_init {
    True -> Init(options.project_path)
    False -> RunAnalysis(options)
  }
}

fn parse_rate_limit_delay(
  milliseconds_string: String,
  rest: List(String),
  options: CliOptions,
  is_init: Bool,
) -> Command {
  case int.parse(milliseconds_string) {
    Ok(milliseconds) ->
      parse_args_helper(
        rest,
        CliOptions(..options, rate_limit_delay_ms: Some(milliseconds)),
        is_init,
      )
    Error(_) ->
      ParseError("Invalid --rate-limit-delay value: " <> milliseconds_string)
  }
}

fn parse_retry_delay(
  milliseconds_string: String,
  rest: List(String),
  options: CliOptions,
  is_init: Bool,
) -> Command {
  case int.parse(milliseconds_string) {
    Ok(milliseconds) ->
      parse_args_helper(
        rest,
        CliOptions(..options, retry_delay_ms: Some(milliseconds)),
        is_init,
      )
    Error(_) ->
      ParseError("Invalid --retry-delay value: " <> milliseconds_string)
  }
}

fn parse_max_retries(
  count_string: String,
  rest: List(String),
  options: CliOptions,
  is_init: Bool,
) -> Command {
  case int.parse(count_string) {
    Ok(count) ->
      parse_args_helper(
        rest,
        CliOptions(..options, max_retries: Some(count)),
        is_init,
      )
    Error(_) -> ParseError("Invalid --max-retries value: " <> count_string)
  }
}

fn print_help() -> Nil {
  io.println(
    "dream_rangefinder - Analyze dependency version compatibility

USAGE:
    gleam run -m dream_rangefinder [OPTIONS]
    gleam run -m dream_rangefinder init [OPTIONS]

COMMANDS:
    (default)   Run compatibility analysis
    init        Create compatibility.toml template

OPTIONS:
    -h, --help                  Show this help message
    -v, --version               Show version

    --project <path>            Path to project directory (default: .)
    --config <path>             Path to compatibility.toml config file

OUTPUT OPTIONS:
    --compatibility-file <path> Output path for COMPATIBILITY.md
    --report-file <path>        Output path for COMPATIBILITY_REPORT.md
    --matrix-file <path>        Output path for CONSTRAINT_ANALYSIS.md

TESTING OPTIONS:
    --include-dev-deps          Include dev dependencies in analysis
    --exclude <package>         Exclude package from analysis (repeatable)
    --test-command <cmd>        Test command to run (repeatable, default: gleam test)
    --resolve-only              Only verify resolution, skip running tests

API OPTIONS:
    --rate-limit-delay <ms>     Delay between API calls (default: 650)
    --retry-delay <ms>          Delay before retry on rate limit (default: 61000)
    --max-retries <n>           Max retries on rate limit (default: 3)

CI OPTIONS:
    --strict                    Exit with code 2 if issues found

EXAMPLES:
    # Run analysis with defaults
    gleam run -m dream_rangefinder

    # Include dev deps and use custom test command
    gleam run -m dream_rangefinder --include-dev-deps --test-command \"gleam test\"

    # Use config file
    gleam run -m dream_rangefinder --config compatibility.toml

    # Create config template
    gleam run -m dream_rangefinder init
",
  )
}

fn print_version() -> Nil {
  io.println("dream_rangefinder 0.1.0")
}

fn run_init(project_path: String) -> Nil {
  let config_path = project_path <> "/compatibility.toml"

  case simplifile.is_file(config_path) {
    Ok(True) -> handle_config_exists(config_path)
    _ -> create_config_file(config_path)
  }
}

fn handle_config_exists(config_path: String) -> Nil {
  io.println("Error: compatibility.toml already exists at " <> config_path)
  exit(exit_error)
}

fn create_config_file(config_path: String) -> Nil {
  let content = config.generate_default_toml()
  case simplifile.write(config_path, content) {
    Ok(_) -> {
      io.println("Created compatibility.toml at " <> config_path)
      io.println("Edit this file to customize your configuration.")
    }
    Error(error) -> {
      io.println("Error creating compatibility.toml: " <> string.inspect(error))
      exit(exit_error)
    }
  }
}

fn run_analysis(options: CliOptions) -> Nil {
  io.println("dream_rangefinder - Dependency Compatibility Analyzer")
  io.println("=====================================================")
  io.println("")

  let app_config = build_config(options)

  io.println("Project: " <> options.project_path)
  io.println("Test commands: " <> string.join(app_config.test_commands, ", "))
  io.println("")

  // Create dependencies for the analysis
  case create_http_client() {
    Error(message) -> {
      io.println("Error: " <> message)
      exit(exit_error)
    }
    Ok(http_client) -> {
      let filesystem = types.production_filesystem()
      let shell = types.production_shell()
      let console = types.production_console()
      let progress_callback = Some(print_progress)

      case
        analyze.analyze(
          options.project_path,
          app_config,
          progress_callback,
          http_client,
          filesystem,
          shell,
          console,
        )
      {
        Ok(analysis_result) ->
          handle_analysis_success(analysis_result, app_config)
        Error(error) -> handle_analysis_error(error)
      }
    }
  }
}

fn create_http_client() -> Result(client.ClientRequest, String) {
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
      Error(
        "HEX_API_KEY environment variable not set. "
        <> "Get an API key from https://hex.pm/settings",
      )
  }
}

fn handle_analysis_success(
  analysis_result: result.AnalysisResult,
  app_config: Config,
) -> Nil {
  io.println("")
  io.println("Writing reports...")

  write_report(
    app_config.compatibility_file,
    format.compatibility_markdown(analysis_result),
    "COMPATIBILITY.md",
  )

  write_report(
    app_config.report_file,
    format.report_markdown(analysis_result, app_config),
    "COMPATIBILITY_REPORT.md",
  )

  let dev_dependencies = get_dev_dependencies_set(analysis_result)
  write_report(
    app_config.matrix_file,
    format.matrix_markdown(analysis_result.constraint_matrix, dev_dependencies),
    "CONSTRAINT_ANALYSIS.md",
  )

  io.println("")
  io.println("Analysis complete!")

  case app_config.strict {
    True -> check_strict_results(analysis_result)
    False -> Nil
  }
}

fn handle_analysis_error(error: result.AnalysisError) -> Nil {
  io.println("")
  io.println("Error: " <> result.error_to_string(error))
  exit(exit_error)
}

fn build_config(options: CliOptions) -> Config {
  let base_config = load_base_config(options.config_path)
  apply_cli_overrides(base_config, options)
}

fn load_base_config(config_path: Option(String)) -> Config {
  case config_path {
    Some(path) -> load_config_from_file(path)
    None -> config.default()
  }
}

fn load_config_from_file(path: String) -> Config {
  let filesystem = types.production_filesystem()
  case config.parse_file(path, filesystem) {
    Ok(loaded_config) -> loaded_config
    Error(error) -> {
      io.println(
        "Warning: Could not read config file: " <> config.error_to_string(error),
      )
      config.default()
    }
  }
}

fn apply_cli_overrides(base_config: Config, options: CliOptions) -> Config {
  base_config
  |> apply_compatibility_file_override(options.compatibility_file)
  |> apply_report_file_override(options.report_file)
  |> apply_matrix_file_override(options.matrix_file)
  |> apply_include_dev_override(options.include_dev_dependencies)
  |> apply_exclude_override(options.exclude)
  |> apply_test_commands_override(options.test_commands)
  |> apply_resolve_only_override(options.resolve_only)
  |> apply_rate_limit_override(options.rate_limit_delay_ms)
  |> apply_retry_delay_override(options.retry_delay_ms)
  |> apply_max_retries_override(options.max_retries)
  |> apply_strict_override(options.strict)
}

fn apply_compatibility_file_override(
  app_config: Config,
  override: Option(String),
) -> Config {
  case override {
    Some(path) -> config.Config(..app_config, compatibility_file: path)
    None -> app_config
  }
}

fn apply_report_file_override(
  app_config: Config,
  override: Option(String),
) -> Config {
  case override {
    Some(path) -> config.Config(..app_config, report_file: path)
    None -> app_config
  }
}

fn apply_matrix_file_override(
  app_config: Config,
  override: Option(String),
) -> Config {
  case override {
    Some(path) -> config.Config(..app_config, matrix_file: path)
    None -> app_config
  }
}

fn apply_include_dev_override(app_config: Config, include_dev: Bool) -> Config {
  case include_dev {
    True -> config.Config(..app_config, include_dev_dependencies: True)
    False -> app_config
  }
}

fn apply_exclude_override(app_config: Config, packages: List(String)) -> Config {
  case packages {
    [] -> app_config
    _ ->
      config.Config(
        ..app_config,
        exclude: list.append(app_config.exclude, packages),
      )
  }
}

fn apply_test_commands_override(
  app_config: Config,
  commands: List(String),
) -> Config {
  case commands {
    [] -> app_config
    _ -> config.Config(..app_config, test_commands: list.reverse(commands))
  }
}

fn apply_resolve_only_override(app_config: Config, resolve_only: Bool) -> Config {
  case resolve_only {
    True -> config.Config(..app_config, resolve_only: True)
    False -> app_config
  }
}

fn apply_rate_limit_override(app_config: Config, delay: Option(Int)) -> Config {
  case delay {
    Some(milliseconds) ->
      config.Config(..app_config, rate_limit_delay_ms: milliseconds)
    None -> app_config
  }
}

fn apply_retry_delay_override(app_config: Config, delay: Option(Int)) -> Config {
  case delay {
    Some(milliseconds) ->
      config.Config(..app_config, retry_delay_ms: milliseconds)
    None -> app_config
  }
}

fn apply_max_retries_override(app_config: Config, count: Option(Int)) -> Config {
  case count {
    Some(retries) -> config.Config(..app_config, max_retries: retries)
    None -> app_config
  }
}

fn apply_strict_override(app_config: Config, strict: Bool) -> Config {
  case strict {
    True -> config.Config(..app_config, strict: True)
    False -> app_config
  }
}

fn print_progress(event: ProgressEvent) -> Nil {
  case event {
    analyze.FetchingVersions(name, index, total) ->
      print_fetching_versions(name, index, total)
    analyze.FetchedVersions(_name, count) -> print_fetched_versions(count)
    analyze.BuildingMatrix(count) -> print_building_matrix(count)
    analyze.TestingPackage(name, count) -> print_testing_package(name, count)
    analyze.TestingCombination(count) -> print_testing_combination(count)
    analyze.AnalysisComplete(duration_ms) ->
      print_analysis_complete(duration_ms)
  }
}

fn print_fetching_versions(name: String, index: Int, total: Int) -> Nil {
  io.println(
    "Fetching versions: "
    <> name
    <> " ("
    <> int.to_string(index)
    <> "/"
    <> int.to_string(total)
    <> ")",
  )
}

fn print_fetched_versions(count: Int) -> Nil {
  io.println("  Found " <> int.to_string(count) <> " versions")
}

fn print_building_matrix(count: Int) -> Nil {
  io.println(
    "\nBuilding constraint matrix for "
    <> int.to_string(count)
    <> " packages...",
  )
}

fn print_testing_package(name: String, count: Int) -> Nil {
  io.println(
    "\n=== Testing " <> name <> " (" <> int.to_string(count) <> " versions) ===",
  )
}

fn print_testing_combination(count: Int) -> Nil {
  io.println(
    "\n=== Testing combination of " <> int.to_string(count) <> " minimums ===",
  )
}

fn print_analysis_complete(duration_ms: Int) -> Nil {
  let duration_text = format_duration(duration_ms)
  io.println("\nCompleted in " <> duration_text)
}

fn format_duration(milliseconds: Int) -> String {
  case milliseconds >= 60_000 {
    True -> format_minutes_and_seconds(milliseconds)
    False -> format_seconds_only(milliseconds)
  }
}

fn format_minutes_and_seconds(milliseconds: Int) -> String {
  let minutes = milliseconds / 60_000
  let seconds = { milliseconds % 60_000 } / 1000
  int.to_string(minutes) <> "m " <> int.to_string(seconds) <> "s"
}

fn format_seconds_only(milliseconds: Int) -> String {
  let seconds = milliseconds / 1000
  int.to_string(seconds) <> "s"
}

fn write_report(path: String, content: String, description: String) -> Nil {
  case simplifile.write(path, content) {
    Ok(_) -> io.println("  Wrote " <> description <> " to " <> path)
    Error(error) ->
      io.println(
        "  Warning: Could not write "
        <> description
        <> ": "
        <> string.inspect(error),
      )
  }
}

fn get_dev_dependencies_set(
  analysis_result: result.AnalysisResult,
) -> gleam_set.Set(String) {
  analysis_result.packages
  |> list.filter(is_dev_dependency)
  |> list.map(get_package_name)
  |> gleam_set.from_list
}

fn is_dev_dependency(package: result.PackageResult) -> Bool {
  package.is_dev_dependency
}

fn get_package_name(package: result.PackageResult) -> String {
  package.name
}

fn check_strict_results(analysis_result: result.AnalysisResult) -> Nil {
  let has_issues = list.any(analysis_result.packages, has_compatibility_issues)

  let combination_failed = case analysis_result.combination_test {
    result.CombinationFailed(_) -> True
    _ -> False
  }

  case has_issues || combination_failed {
    True -> {
      io.println("")
      io.println("Strict mode: Issues detected, exiting with code 2")
      exit(exit_strict_failure)
    }
    False -> Nil
  }
}

fn has_compatibility_issues(package: result.PackageResult) -> Bool {
  package.status == result.NoRangeFound
  || package.status == result.PartialRangeFound
}

@external(erlang, "erlang", "halt")
fn exit(code: Int) -> Nil
