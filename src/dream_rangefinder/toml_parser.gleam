//// Parse gleam.toml files to extract dependency information.
////
//// This module provides functions to parse Gleam project files and extract
//// dependency declarations. It handles all three dependency types:
////
//// - **Hex dependencies**: Published packages from hex.pm with version constraints
//// - **Git dependencies**: Packages from git repositories (skipped in analysis)
//// - **Path dependencies**: Local packages (skipped in analysis)
////
//// ## Example
////
//// ```gleam
//// import dream_rangefinder/toml_parser
//// import dream_rangefinder/deps
////
//// let filesystem = deps.production().filesystem
//// case toml_parser.parse_file("./gleam.toml", filesystem) {
////   Ok(parsed) -> {
////     // Get all Hex dependencies for analysis
////     let hex_deps = toml_parser.filter_hex_dependencies(parsed.dependencies)
////     // hex_deps now contains only HexDependency entries
////   }
////   Error(message) -> {
////     io.println("Failed to parse: " <> message)
////   }
//// }
//// ```
////
//// ## Supported gleam.toml Formats
////
//// ```toml
//// [dependencies]
//// # Simple version constraint
//// gleam_stdlib = ">= 0.34.0"
////
//// # Table format with version key
//// gleam_json = { version = ">= 1.0.0" }
////
//// # Git dependencies (will be skipped)
//// my_lib = { git = "https://github.com/user/repo" }
////
//// # Path dependencies (will be skipped)
//// local_lib = { path = "../local_lib" }
////
//// [dev-dependencies]
//// gleeunit = ">= 1.0.0"
//// ```

import dream_rangefinder/types.{type FileSystem}
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import tom.{type Toml}

/// Represents a dependency from gleam.toml.
///
/// Dependencies come in three flavors:
///
/// - `HexDependency`: A package published on hex.pm with a version constraint
/// - `GitDependency`: A package from a git repository (not analyzed)
/// - `PathDependency`: A local package on the filesystem (not analyzed)
///
/// Only `HexDependency` entries are used in compatibility analysis.
///
/// ## Examples
///
/// ```gleam
/// // Hex dependency with version constraint
/// HexDependency(name: "gleam_stdlib", constraint: ">= 0.34.0")
///
/// // Git dependency (skipped in analysis)
/// GitDependency(name: "my_lib", url: "https://github.com/user/repo")
///
/// // Path dependency (skipped in analysis)
/// PathDependency(name: "local_lib", path: "../local_lib")
/// ```
pub type Dependency {
  /// A Hex package dependency with version constraint.
  HexDependency(name: String, constraint: String)
  /// A git dependency (will be skipped during analysis).
  GitDependency(name: String, url: String)
  /// A path dependency (will be skipped during analysis).
  PathDependency(name: String, path: String)
}

/// Result of parsing a gleam.toml file.
///
/// Contains both regular dependencies and dev-dependencies, plus the raw
/// file content for modification during testing.
///
/// ## Fields
///
/// - `dependencies`: Regular production dependencies
/// - `dev_dependencies`: Development-only dependencies
/// - `raw_content`: Original file content (used for toml modification)
///
/// ## Example
///
/// ```gleam
/// let assert Ok(parsed) = toml_parser.parse_file("./gleam.toml")
/// io.println("Found " <> int.to_string(list.length(parsed.dependencies)) <> " deps")
/// io.println("Found " <> int.to_string(list.length(parsed.dev_dependencies)) <> " dev deps")
/// ```
pub type ParsedToml {
  ParsedToml(
    dependencies: List(Dependency),
    dev_dependencies: List(Dependency),
    raw_content: String,
  )
}

/// Parse a gleam.toml file and extract dependencies.
///
/// Reads the file at the given path and parses it to extract both regular
/// dependencies and dev-dependencies.
///
/// ## Arguments
///
/// - `path`: Path to the gleam.toml file
/// - `filesystem`: FileSystem dependency for reading files
///
/// ## Returns
///
/// - `Ok(ParsedToml)`: Successfully parsed file with all dependencies
/// - `Error(String)`: Human-readable error message
///
/// ## Errors
///
/// Returns an error if:
/// - The file doesn't exist or can't be read
/// - The file contains invalid TOML syntax
///
/// ## Example
///
/// ```gleam
/// let filesystem = deps.production().filesystem
/// case toml_parser.parse_file("./my-project/gleam.toml", filesystem) {
///   Ok(parsed) -> {
///     // Use parsed.dependencies, parsed.dev_dependencies
///   }
///   Error(message) -> {
///     io.println("Parse error: " <> message)
///   }
/// }
/// ```
pub fn parse_file(
  path: String,
  filesystem: FileSystem,
) -> Result(ParsedToml, String) {
  use content <- result.try(
    filesystem.read(path)
    |> result.map_error(format_read_error),
  )

  use parsed <- result.try(
    tom.parse(content)
    |> result.map_error(format_parse_error),
  )

  let dependencies = extract_dependencies(parsed, ["dependencies"])
  let dev_dependencies = extract_dependencies(parsed, ["dev-dependencies"])

  Ok(ParsedToml(
    dependencies: dependencies,
    dev_dependencies: dev_dependencies,
    raw_content: content,
  ))
}

/// Format a file read error.
fn format_read_error(error: String) -> String {
  "Failed to read file: " <> error
}

/// Format a TOML parse error.
fn format_parse_error(error: tom.ParseError) -> String {
  "Failed to parse TOML: " <> string.inspect(error)
}

/// Extract dependencies from a specific section of the TOML.
fn extract_dependencies(
  toml: Dict(String, Toml),
  key: List(String),
) -> List(Dependency) {
  case tom.get_table(toml, key) {
    Ok(dependency_table) -> parse_dependency_table(dependency_table)
    Error(_) -> []
  }
}

/// Parse a dependencies table into a list of Dependency.
fn parse_dependency_table(table: Dict(String, Toml)) -> List(Dependency) {
  let entries = dict.to_list(table)
  parse_dependency_entries(entries, [])
}

/// Loop helper for parsing dependency entries.
fn parse_dependency_entries(
  remaining: List(#(String, Toml)),
  accumulator: List(Dependency),
) -> List(Dependency) {
  case remaining {
    [] -> list.reverse(accumulator)
    [entry, ..rest] -> {
      let #(name, value) = entry
      let updated_accumulator =
        prepend_if_ok(parse_dependency(name, value), accumulator)
      parse_dependency_entries(rest, updated_accumulator)
    }
  }
}

/// Prepend value to list if Result is Ok, otherwise return list unchanged.
fn prepend_if_ok(
  parsed_result: Result(Dependency, Nil),
  accumulator: List(Dependency),
) -> List(Dependency) {
  case parsed_result {
    Ok(dependency) -> [dependency, ..accumulator]
    Error(_) -> accumulator
  }
}

/// Parse a single dependency entry.
fn parse_dependency(name: String, value: Toml) -> Result(Dependency, Nil) {
  case value {
    // Simple version constraint: `gleam_stdlib = ">= 1.0.0"`
    tom.String(constraint) -> Ok(HexDependency(name, constraint))

    // Table format: could be git, path, or complex hex
    tom.InlineTable(table) | tom.Table(table) ->
      parse_table_dependency(name, table)

    _ -> Error(Nil)
  }
}

/// Parse a table-format dependency.
fn parse_table_dependency(
  name: String,
  table: Dict(String, Toml),
) -> Result(Dependency, Nil) {
  // Check for git dependency first
  case dict.get(table, "git") {
    Ok(tom.String(url)) -> Ok(GitDependency(name, url))
    _ -> parse_path_or_hex_dependency(name, table)
  }
}

/// Check for path dependency, then fall back to hex version.
fn parse_path_or_hex_dependency(
  name: String,
  table: Dict(String, Toml),
) -> Result(Dependency, Nil) {
  case dict.get(table, "path") {
    Ok(tom.String(path)) -> Ok(PathDependency(name, path))
    _ -> parse_hex_version_dependency(name, table)
  }
}

/// Check for version key in table format hex dependency.
fn parse_hex_version_dependency(
  name: String,
  table: Dict(String, Toml),
) -> Result(Dependency, Nil) {
  case dict.get(table, "version") {
    Ok(tom.String(constraint)) -> Ok(HexDependency(name, constraint))
    _ -> Error(Nil)
  }
}

/// Filter a list of dependencies to only include Hex dependencies.
///
/// Git and path dependencies are excluded since they cannot be analyzed
/// via the Hex.pm API.
///
/// ## Arguments
///
/// - `dependencies`: List of all dependencies
///
/// ## Returns
///
/// A new list containing only `HexDependency` entries.
///
/// ## Example
///
/// ```gleam
/// let all_deps = [
///   HexDependency("gleam_stdlib", ">= 0.34.0"),
///   GitDependency("my_lib", "https://github.com/..."),
///   HexDependency("gleam_json", ">= 1.0.0"),
/// ]
/// let hex_only = toml_parser.filter_hex_dependencies(all_deps)
/// // -> [HexDependency("gleam_stdlib", ">= 0.34.0"), HexDependency("gleam_json", ">= 1.0.0")]
/// ```
pub fn filter_hex_dependencies(
  dependencies: List(Dependency),
) -> List(Dependency) {
  filter_hex_dependencies_loop(dependencies, [])
}

/// Loop helper for filtering Hex dependencies.
fn filter_hex_dependencies_loop(
  remaining: List(Dependency),
  accumulator: List(Dependency),
) -> List(Dependency) {
  case remaining {
    [] -> list.reverse(accumulator)
    [dependency, ..rest] -> {
      let updated_accumulator =
        prepend_if_hex_dependency(dependency, accumulator)
      filter_hex_dependencies_loop(rest, updated_accumulator)
    }
  }
}

/// Prepend dependency to list if it is a Hex dependency.
fn prepend_if_hex_dependency(
  dependency: Dependency,
  accumulator: List(Dependency),
) -> List(Dependency) {
  case is_hex_dependency(dependency) {
    True -> [dependency, ..accumulator]
    False -> accumulator
  }
}

/// Get the name of a dependency.
///
/// Works for all dependency types (Hex, Git, and Path).
///
/// ## Arguments
///
/// - `dependency`: The dependency to get the name from
///
/// ## Returns
///
/// The package name string.
///
/// ## Example
///
/// ```gleam
/// toml_parser.get_name(HexDependency("gleam_stdlib", ">= 0.34.0"))
/// // -> "gleam_stdlib"
///
/// toml_parser.get_name(GitDependency("my_lib", "https://..."))
/// // -> "my_lib"
/// ```
pub fn get_name(dependency: Dependency) -> String {
  case dependency {
    HexDependency(name, _) -> name
    GitDependency(name, _) -> name
    PathDependency(name, _) -> name
  }
}

/// Get the version constraint of a dependency.
///
/// Only Hex dependencies have version constraints. Git and path dependencies
/// return `None`.
///
/// ## Arguments
///
/// - `dependency`: The dependency to get the constraint from
///
/// ## Returns
///
/// - `Some(constraint)` for Hex dependencies
/// - `None` for Git and Path dependencies
///
/// ## Example
///
/// ```gleam
/// toml_parser.get_constraint(HexDependency("gleam_stdlib", ">= 0.34.0"))
/// // -> Some(">= 0.34.0")
///
/// toml_parser.get_constraint(GitDependency("my_lib", "https://..."))
/// // -> None
/// ```
pub fn get_constraint(dependency: Dependency) -> Option(String) {
  case dependency {
    HexDependency(_, constraint) -> Some(constraint)
    GitDependency(_, _) -> None
    PathDependency(_, _) -> None
  }
}

/// Check if a dependency is a Hex package.
///
/// ## Arguments
///
/// - `dependency`: The dependency to check
///
/// ## Returns
///
/// `True` if this is a `HexDependency`, `False` for Git or Path dependencies.
///
/// ## Example
///
/// ```gleam
/// toml_parser.is_hex_dependency(HexDependency("gleam_stdlib", ">= 0.34.0"))
/// // -> True
///
/// toml_parser.is_hex_dependency(GitDependency("my_lib", "https://..."))
/// // -> False
/// ```
pub fn is_hex_dependency(dependency: Dependency) -> Bool {
  case dependency {
    HexDependency(_, _) -> True
    GitDependency(_, _) -> False
    PathDependency(_, _) -> False
  }
}
