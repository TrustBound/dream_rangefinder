//// Configuration for dream_rangefinder analysis.
////
//// This module provides configuration types and parsing for the compatibility
//// analysis tool. Configuration can be loaded from a `compatibility.toml` file
//// or constructed programmatically using the default values.
////
//// ## Example
////
//// ```gleam
//// import dream_rangefinder/config
////
//// // Use defaults (no config file needed)
//// let configuration = config.default()
////
//// // Or load from file
//// case config.parse_file("compatibility.toml") {
////   Ok(configuration) -> // use configuration
////   Error(error) -> // handle error
//// }
//// ```

import dream_rangefinder/version.{type Version}
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import simplifile
import tom

/// Configuration for dream_rangefinder analysis.
///
/// All fields have sensible defaults, so you can use `default()` without
/// needing a configuration file.
pub type Config {
  Config(
    /// Path to write user-facing compatibility documentation.
    /// Default: "COMPATIBILITY.md"
    compatibility_file: String,
    /// Path to write detailed maintainer report.
    /// Default: "COMPATIBILITY_REPORT.md"
    report_file: String,
    /// Path to write constraint matrix analysis.
    /// Default: "CONSTRAINT_ANALYSIS.md"
    matrix_file: String,
    /// Whether to include dev-dependencies in the analysis.
    /// Default: False
    include_dev_dependencies: Bool,
    /// Package names to exclude from analysis.
    /// Default: []
    exclude: List(String),
    /// Commands to run for each version test (in sequence).
    /// All must pass for a version to be considered compatible.
    /// Default: ["gleam test"]
    test_commands: List(String),
    /// Skip running tests, only verify dependency resolution.
    /// Default: False
    resolve_only: Bool,
    /// Override minimum versions to test for specific packages.
    /// Versions below these will be skipped.
    minimum_versions: Dict(String, Version),
    /// Override maximum versions to test for specific packages.
    /// Versions above these will be skipped.
    maximum_versions: Dict(String, Version),
    /// Delay between Hex API calls in milliseconds.
    /// Default: 650
    rate_limit_delay_ms: Int,
    /// Delay before retry when rate limited in milliseconds.
    /// Default: 61000 (61 seconds, to reset the minute window)
    retry_delay_ms: Int,
    /// Maximum retries when rate limited.
    /// Default: 3
    max_retries: Int,
    /// Exit with non-zero status if issues are found.
    /// Default: False
    strict: Bool,
  )
}

/// Error that can occur when parsing configuration.
pub type ConfigError {
  /// Failed to read the configuration file.
  FileReadError(path: String, message: String)
  /// Failed to parse the TOML content.
  TomlParseError(message: String)
  /// Invalid value in configuration.
  InvalidValue(field: String, message: String)
}

/// Returns the default configuration.
///
/// All options have sensible defaults, so you can use this without a config file:
/// - Output files: COMPATIBILITY.md, COMPATIBILITY_REPORT.md, CONSTRAINT_ANALYSIS.md
/// - Test command: gleam test
/// - Include dev deps: false
/// - Strict mode: false
///
/// ## Example
///
/// ```gleam
/// let config = config.default()
/// // config.compatibility_file == "COMPATIBILITY.md"
/// // config.test_commands == ["gleam test"]
/// ```
pub fn default() -> Config {
  Config(
    compatibility_file: "COMPATIBILITY.md",
    report_file: "COMPATIBILITY_REPORT.md",
    matrix_file: "CONSTRAINT_ANALYSIS.md",
    include_dev_dependencies: False,
    exclude: [],
    test_commands: ["gleam test"],
    resolve_only: False,
    minimum_versions: dict.new(),
    maximum_versions: dict.new(),
    rate_limit_delay_ms: 650,
    retry_delay_ms: 61_000,
    max_retries: 3,
    strict: False,
  )
}

/// Parse configuration from a TOML file.
///
/// Returns the parsed configuration, or an error if the file cannot be read
/// or contains invalid values. Missing fields use default values.
///
/// ## Example
///
/// ```gleam
/// case config.parse_file("compatibility.toml") {
///   Ok(configuration) -> {
///     io.println("Loaded config with test commands: ")
///     list.each(configuration.test_commands, io.println)
///   }
///   Error(FileReadError(path, message)) -> {
///     io.println("Could not read " <> path <> ": " <> message)
///   }
///   Error(TomlParseError(message)) -> {
///     io.println("Invalid TOML: " <> message)
///   }
///   Error(InvalidValue(field, message)) -> {
///     io.println("Invalid " <> field <> ": " <> message)
///   }
/// }
/// ```
pub fn parse_file(path: String) -> Result(Config, ConfigError) {
  use content <- result.try(read_file(path))
  use parsed <- result.try(parse_toml(content))
  build_config_from_toml(parsed)
}

/// Generate the default compatibility.toml content.
///
/// Used by the `init` command to create a new configuration file.
///
/// ## Example
///
/// ```gleam
/// let toml_content = config.generate_default_toml()
/// simplifile.write("compatibility.toml", toml_content)
/// ```
pub fn generate_default_toml() -> String {
  "# compatibility.toml
# Configuration for dream_rangefinder
# All options shown with their default values

[output]
# User-facing compatibility documentation
compatibility_file = \"COMPATIBILITY.md\"

# Detailed maintainer report
report_file = \"COMPATIBILITY_REPORT.md\"

# Constraint matrix analysis
matrix_file = \"CONSTRAINT_ANALYSIS.md\"

[testing]
# Include dev-dependencies in analysis
include_dev_deps = false

# Packages to exclude from analysis
exclude = []

# Commands to run for each version test (in sequence)
# All must pass for a version to be considered compatible
test_commands = [\"gleam test\"]

# Skip running tests, only verify dependency resolution
resolve_only = false

# Override minimum versions to test
# Versions below these will be skipped
[testing.minimum_versions]
# gleam_stdlib = \"0.34.0\"

# Override maximum versions to test
# Versions above these will be skipped
[testing.maximum_versions]
# gleam_json = \"2.5.0\"

[api]
# Delay between Hex API calls (milliseconds)
rate_limit_delay_ms = 650

# Delay before retry when rate limited (milliseconds)
retry_delay_ms = 61000

# Maximum retries when rate limited
max_retries = 3

[ci]
# Exit with non-zero status if issues are found
strict = false
"
}

/// Convert a ConfigError to a human-readable string.
///
/// ## Example
///
/// ```gleam
/// case config.parse_file("compatibility.toml") {
///   Ok(configuration) -> configuration
///   Error(error) -> {
///     io.println(config.error_to_string(error))
///     config.default()
///   }
/// }
/// ```
pub fn error_to_string(error: ConfigError) -> String {
  case error {
    FileReadError(path, message) ->
      "Failed to read config file '" <> path <> "': " <> message
    TomlParseError(message) -> "Failed to parse TOML: " <> message
    InvalidValue(field, message) ->
      "Invalid value for '" <> field <> "': " <> message
  }
}

// --- Internal helpers ---

fn read_file(path: String) -> Result(String, ConfigError) {
  simplifile.read(path)
  |> result.map_error(map_file_error(path, _))
}

fn map_file_error(path: String, error: simplifile.FileError) -> ConfigError {
  FileReadError(path: path, message: string.inspect(error))
}

fn parse_toml(content: String) -> Result(Dict(String, tom.Toml), ConfigError) {
  tom.parse(content)
  |> result.map_error(map_toml_error)
}

fn map_toml_error(error: tom.ParseError) -> ConfigError {
  TomlParseError(message: string.inspect(error))
}

fn build_config_from_toml(
  parsed: Dict(String, tom.Toml),
) -> Result(Config, ConfigError) {
  let defaults = default()

  let compatibility_file =
    get_string_at(parsed, ["output", "compatibility_file"])
    |> option.unwrap(defaults.compatibility_file)

  let report_file =
    get_string_at(parsed, ["output", "report_file"])
    |> option.unwrap(defaults.report_file)

  let matrix_file =
    get_string_at(parsed, ["output", "matrix_file"])
    |> option.unwrap(defaults.matrix_file)

  let include_dev_dependencies =
    get_bool_at(parsed, ["testing", "include_dev_deps"])
    |> option.unwrap(defaults.include_dev_dependencies)

  let exclude =
    get_string_list_at(parsed, ["testing", "exclude"])
    |> option.unwrap(defaults.exclude)

  let test_commands =
    get_string_list_at(parsed, ["testing", "test_commands"])
    |> option.unwrap(defaults.test_commands)

  let resolve_only =
    get_bool_at(parsed, ["testing", "resolve_only"])
    |> option.unwrap(defaults.resolve_only)

  let rate_limit_delay_ms =
    get_int_at(parsed, ["api", "rate_limit_delay_ms"])
    |> option.unwrap(defaults.rate_limit_delay_ms)

  let retry_delay_ms =
    get_int_at(parsed, ["api", "retry_delay_ms"])
    |> option.unwrap(defaults.retry_delay_ms)

  let max_retries =
    get_int_at(parsed, ["api", "max_retries"])
    |> option.unwrap(defaults.max_retries)

  let strict =
    get_bool_at(parsed, ["ci", "strict"])
    |> option.unwrap(defaults.strict)

  use minimum_versions <- result.try(
    parse_version_overrides(parsed, ["testing", "minimum_versions"]),
  )

  use maximum_versions <- result.try(
    parse_version_overrides(parsed, ["testing", "maximum_versions"]),
  )

  Ok(Config(
    compatibility_file: compatibility_file,
    report_file: report_file,
    matrix_file: matrix_file,
    include_dev_dependencies: include_dev_dependencies,
    exclude: exclude,
    test_commands: test_commands,
    resolve_only: resolve_only,
    minimum_versions: minimum_versions,
    maximum_versions: maximum_versions,
    rate_limit_delay_ms: rate_limit_delay_ms,
    retry_delay_ms: retry_delay_ms,
    max_retries: max_retries,
    strict: strict,
  ))
}

fn get_string_at(
  toml: Dict(String, tom.Toml),
  path: List(String),
) -> Option(String) {
  case tom.get_string(toml, path) {
    Ok(value) -> Some(value)
    Error(_) -> None
  }
}

fn get_bool_at(toml: Dict(String, tom.Toml), path: List(String)) -> Option(Bool) {
  case tom.get_bool(toml, path) {
    Ok(value) -> Some(value)
    Error(_) -> None
  }
}

fn get_int_at(toml: Dict(String, tom.Toml), path: List(String)) -> Option(Int) {
  case tom.get_int(toml, path) {
    Ok(value) -> Some(value)
    Error(_) -> None
  }
}

fn get_string_list_at(
  toml: Dict(String, tom.Toml),
  path: List(String),
) -> Option(List(String)) {
  case tom.get_array(toml, path) {
    Ok(array) -> {
      let strings = extract_strings_from_toml_array(array, [])
      Some(strings)
    }
    Error(_) -> None
  }
}

/// Extract strings from a TOML array
fn extract_strings_from_toml_array(
  remaining: List(tom.Toml),
  accumulator: List(String),
) -> List(String) {
  case remaining {
    [] -> list.reverse(accumulator)
    [item, ..rest] -> {
      let updated_accumulator = case item {
        tom.String(value) -> [value, ..accumulator]
        _ -> accumulator
      }
      extract_strings_from_toml_array(rest, updated_accumulator)
    }
  }
}

fn parse_version_overrides(
  toml: Dict(String, tom.Toml),
  path: List(String),
) -> Result(Dict(String, Version), ConfigError) {
  case tom.get_table(toml, path) {
    Ok(table) -> {
      let pairs =
        dict.to_list(table)
        |> list.filter_map(parse_version_override_entry)
      Ok(dict.from_list(pairs))
    }
    Error(_) -> Ok(dict.new())
  }
}

fn parse_version_override_entry(
  entry: #(String, tom.Toml),
) -> Result(#(String, Version), Nil) {
  let #(package_name, value) = entry
  case value {
    tom.String(version_string) -> {
      case version.parse(version_string) {
        Ok(parsed_version) -> Ok(#(package_name, parsed_version))
        Error(_) -> Error(Nil)
      }
    }
    _ -> Error(Nil)
  }
}
