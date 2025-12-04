//// Configuration module for dream_rangefinder.
////
//// This module handles parsing and managing configuration for compatibility
//// analysis. Configuration can be loaded from a TOML file or use sensible
//// defaults.
////
//// ## Configuration File Format
////
//// The configuration file uses TOML format with the following sections:
////
//// ```toml
//// [output]
//// compatibility_file = "COMPATIBILITY.md"
//// report_file = "COMPATIBILITY_REPORT.md"
//// matrix_file = "CONSTRAINT_ANALYSIS.md"
////
//// [testing]
//// include_dev_deps = false
//// exclude = []
//// test_commands = ["gleam test"]
//// resolve_only = false
////
//// [testing.minimum_versions]
//// gleam_stdlib = "0.30.0"
////
//// [testing.maximum_versions]
//// gleam_http = "4.0.0"
////
//// [api]
//// rate_limit_delay_ms = 650
//// retry_delay_ms = 61000
//// max_retries = 3
////
//// [ci]
//// strict = false
//// ```
////
//// ## Usage
////
//// ```gleam
//// import dream_rangefinder/config
//// import dream_rangefinder/deps
////
//// // Use defaults
//// let app_config = config.default()
////
//// // Load from file
//// let filesystem = deps.production().filesystem
//// case config.parse_file("compatibility.toml", filesystem) {
////   Ok(loaded) -> // use loaded config
////   Error(error) -> io.println(config.error_to_string(error))
//// }
//// ```

import dream_rangefinder/types.{type FileSystem}
import dream_rangefinder/version.{type Version}
import gleam/dict.{type Dict}
import gleam/list
import gleam/result
import gleam/string
import tom

/// Configuration for compatibility analysis.
///
/// All fields have sensible defaults via `config.default()`.
///
/// ## Fields
///
/// - `compatibility_file`: Output path for simple compatibility matrix
/// - `report_file`: Output path for detailed maintainer report
/// - `matrix_file`: Output path for constraint analysis report
/// - `include_dev_dependencies`: Whether to analyze dev dependencies
/// - `exclude`: Package names to skip during analysis
/// - `test_commands`: Commands to run for compatibility testing
/// - `resolve_only`: Skip running tests, only check resolution
/// - `rate_limit_delay_ms`: Delay between Hex API requests
/// - `retry_delay_ms`: Delay before retrying after rate limit
/// - `max_retries`: Maximum retry attempts for rate-limited requests
/// - `strict`: Exit with error code if any issues found (for CI)
/// - `minimum_versions`: Override minimum versions to test per package
/// - `maximum_versions`: Override maximum versions to test per package
pub type Config {
  Config(
    compatibility_file: String,
    report_file: String,
    matrix_file: String,
    include_dev_dependencies: Bool,
    exclude: List(String),
    test_commands: List(String),
    resolve_only: Bool,
    rate_limit_delay_ms: Int,
    retry_delay_ms: Int,
    max_retries: Int,
    strict: Bool,
    minimum_versions: Dict(String, Version),
    maximum_versions: Dict(String, Version),
  )
}

/// Errors that can occur when loading configuration.
///
/// ## Variants
///
/// - `FileReadError`: Could not read the configuration file
/// - `TomlParseError`: The file is not valid TOML
/// - `InvalidValue`: A configuration value is invalid
pub type ConfigError {
  FileReadError(path: String, message: String)
  TomlParseError(message: String)
  InvalidValue(field: String, message: String)
}

/// Returns the default configuration with sensible values.
///
/// ## Default Values
///
/// - `compatibility_file`: "COMPATIBILITY.md"
/// - `report_file`: "COMPATIBILITY_REPORT.md"
/// - `matrix_file`: "CONSTRAINT_ANALYSIS.md"
/// - `include_dev_dependencies`: False
/// - `exclude`: []
/// - `test_commands`: ["gleam test"]
/// - `resolve_only`: False
/// - `rate_limit_delay_ms`: 650
/// - `retry_delay_ms`: 61000
/// - `max_retries`: 3
/// - `strict`: False
/// - `minimum_versions`: empty dict
/// - `maximum_versions`: empty dict
///
/// ## Example
///
/// ```gleam
/// let app_config = config.default()
/// app_config.compatibility_file  // "COMPATIBILITY.md"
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
    rate_limit_delay_ms: 650,
    retry_delay_ms: 61_000,
    max_retries: 3,
    strict: False,
    minimum_versions: dict.new(),
    maximum_versions: dict.new(),
  )
}

/// Parses a configuration file from the given path.
///
/// Missing values use defaults from `config.default()`.
/// The file must be valid TOML format.
///
/// ## Arguments
///
/// - `path`: Path to the TOML configuration file
/// - `filesystem`: Filesystem dependency for reading files
///
/// ## Returns
///
/// - `Ok(Config)`: Successfully parsed configuration
/// - `Error(ConfigError)`: What went wrong
///
/// ## Example
///
/// ```gleam
/// let filesystem = deps.production().filesystem
/// case config.parse_file("compatibility.toml", filesystem) {
///   Ok(loaded) -> loaded.compatibility_file
///   Error(error) -> {
///     io.println(config.error_to_string(error))
///     config.default()
///   }
/// }
/// ```
pub fn parse_file(
  path: String,
  filesystem: FileSystem,
) -> Result(Config, ConfigError) {
  use content <- result.try(read_file(path, filesystem))
  use parsed <- result.try(parse_toml(content))
  Ok(build_config(parsed))
}

/// Generates the default TOML configuration file content.
///
/// This can be written to a file to create a starter configuration
/// that users can customize.
///
/// ## Example
///
/// ```gleam
/// let content = config.generate_default_toml()
/// // Write content to "compatibility.toml"
/// ```
pub fn generate_default_toml() -> String {
  "# Dream Rangefinder Configuration
# See: https://github.com/trustbound/dream_rangefinder

[output]
# Path to the simple compatibility matrix (user-facing)
compatibility_file = \"COMPATIBILITY.md\"

# Path to the detailed compatibility report (maintainer-facing)
report_file = \"COMPATIBILITY_REPORT.md\"

# Path to the constraint analysis report
matrix_file = \"CONSTRAINT_ANALYSIS.md\"

[testing]
# Whether to include dev dependencies in analysis
include_dev_deps = false

# Packages to exclude from analysis
exclude = []

# Commands to run for compatibility testing
test_commands = [\"gleam test\"]

# Only check dependency resolution, skip running tests
resolve_only = false

# Override minimum versions to test (optional)
# [testing.minimum_versions]
# gleam_stdlib = \"0.30.0\"

# Override maximum versions to test (optional)
# [testing.maximum_versions]
# gleam_http = \"4.0.0\"

[api]
# Delay between Hex API requests in milliseconds
rate_limit_delay_ms = 650

# Delay before retrying after rate limit in milliseconds
retry_delay_ms = 61000

# Maximum retry attempts for rate-limited requests
max_retries = 3

[ci]
# Exit with error code if any issues found (for CI pipelines)
strict = false
"
}

/// Converts a configuration error to a human-readable string.
///
/// ## Example
///
/// ```gleam
/// case config.parse_file(path, filesystem) {
///   Ok(loaded) -> loaded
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
    TomlParseError(message) -> "Invalid TOML: " <> message
    InvalidValue(field, message) ->
      "Invalid value for '" <> field <> "': " <> message
  }
}

// Internal helpers

fn read_file(
  path: String,
  filesystem: FileSystem,
) -> Result(String, ConfigError) {
  filesystem.read(path)
  |> result.map_error(fn(error) { FileReadError(path, error) })
}

fn parse_toml(content: String) -> Result(Dict(String, tom.Toml), ConfigError) {
  tom.parse(content)
  |> result.map_error(fn(error) { TomlParseError(format_tom_error(error)) })
}

fn format_tom_error(error: tom.ParseError) -> String {
  case error {
    tom.Unexpected(got, expected) ->
      "Unexpected '" <> got <> "', expected " <> expected
    tom.KeyAlreadyInUse(key) ->
      "Key '" <> string.join(key, ".") <> "' is already defined"
  }
}

fn build_config(parsed: Dict(String, tom.Toml)) -> Config {
  let defaults = default()
  Config(
    compatibility_file: get_string(
      parsed,
      ["output", "compatibility_file"],
      defaults.compatibility_file,
    ),
    report_file: get_string(
      parsed,
      ["output", "report_file"],
      defaults.report_file,
    ),
    matrix_file: get_string(
      parsed,
      ["output", "matrix_file"],
      defaults.matrix_file,
    ),
    include_dev_dependencies: get_bool(
      parsed,
      ["testing", "include_dev_deps"],
      defaults.include_dev_dependencies,
    ),
    exclude: get_string_list(parsed, ["testing", "exclude"], defaults.exclude),
    test_commands: get_string_list(
      parsed,
      ["testing", "test_commands"],
      defaults.test_commands,
    ),
    resolve_only: get_bool(
      parsed,
      ["testing", "resolve_only"],
      defaults.resolve_only,
    ),
    rate_limit_delay_ms: get_int(
      parsed,
      ["api", "rate_limit_delay_ms"],
      defaults.rate_limit_delay_ms,
    ),
    retry_delay_ms: get_int(
      parsed,
      ["api", "retry_delay_ms"],
      defaults.retry_delay_ms,
    ),
    max_retries: get_int(parsed, ["api", "max_retries"], defaults.max_retries),
    strict: get_bool(parsed, ["ci", "strict"], defaults.strict),
    minimum_versions: get_version_dict(
      parsed,
      ["testing", "minimum_versions"],
      defaults.minimum_versions,
    ),
    maximum_versions: get_version_dict(
      parsed,
      ["testing", "maximum_versions"],
      defaults.maximum_versions,
    ),
  )
}

fn get_string(
  parsed: Dict(String, tom.Toml),
  path: List(String),
  default_value: String,
) -> String {
  case get_at_path(parsed, path) {
    Ok(tom.String(value)) -> value
    _ -> default_value
  }
}

fn get_bool(
  parsed: Dict(String, tom.Toml),
  path: List(String),
  default_value: Bool,
) -> Bool {
  case get_at_path(parsed, path) {
    Ok(tom.Bool(value)) -> value
    _ -> default_value
  }
}

fn get_int(
  parsed: Dict(String, tom.Toml),
  path: List(String),
  default_value: Int,
) -> Int {
  case get_at_path(parsed, path) {
    Ok(tom.Int(value)) -> value
    _ -> default_value
  }
}

fn get_string_list(
  parsed: Dict(String, tom.Toml),
  path: List(String),
  default_value: List(String),
) -> List(String) {
  case get_at_path(parsed, path) {
    Ok(tom.Array(items)) -> extract_strings(items)
    _ -> default_value
  }
}

fn extract_strings(items: List(tom.Toml)) -> List(String) {
  list.filter_map(items, fn(item) {
    case item {
      tom.String(value) -> Ok(value)
      _ -> Error(Nil)
    }
  })
}

fn get_version_dict(
  parsed: Dict(String, tom.Toml),
  path: List(String),
  default_value: Dict(String, Version),
) -> Dict(String, Version) {
  case get_at_path(parsed, path) {
    Ok(tom.Table(table)) -> parse_version_table(table)
    Ok(tom.InlineTable(table)) -> parse_version_table(table)
    _ -> default_value
  }
}

fn parse_version_table(table: Dict(String, tom.Toml)) -> Dict(String, Version) {
  dict.fold(table, dict.new(), fn(accumulator, key, value) {
    case value {
      tom.String(version_string) -> {
        case version.parse(version_string) {
          Ok(parsed_version) -> dict.insert(accumulator, key, parsed_version)
          Error(_) -> accumulator
        }
      }
      _ -> accumulator
    }
  })
}

fn get_at_path(
  parsed: Dict(String, tom.Toml),
  path: List(String),
) -> Result(tom.Toml, Nil) {
  case path {
    [] -> Error(Nil)
    [key] -> dict.get(parsed, key)
    [key, ..rest] -> {
      case dict.get(parsed, key) {
        Ok(tom.Table(nested)) -> get_at_path(nested, rest)
        Ok(tom.InlineTable(nested)) -> get_at_path(nested, rest)
        _ -> Error(Nil)
      }
    }
  }
}
