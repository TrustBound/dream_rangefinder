//// Parse gleam.toml files to extract dependency information

import gleam/dict.{type Dict}
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import simplifile
import tom.{type Toml}

/// Represents a dependency from gleam.toml
pub type Dependency {
  /// A Hex package dependency with version constraint
  HexDependency(name: String, constraint: String)
  /// A git dependency (will be skipped)
  GitDependency(name: String, url: String)
  /// A path dependency (will be skipped)
  PathDependency(name: String, path: String)
}

/// Result of parsing a gleam.toml file
pub type ParsedToml {
  ParsedToml(
    dependencies: List(Dependency),
    dev_dependencies: List(Dependency),
    raw_content: String,
  )
}

/// Parse a gleam.toml file and extract dependencies
pub fn parse_file(path: String) -> Result(ParsedToml, String) {
  use content <- result.try(
    simplifile.read(path)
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

/// Format a file read error
fn format_read_error(error: simplifile.FileError) -> String {
  "Failed to read file: " <> string.inspect(error)
}

/// Format a TOML parse error
fn format_parse_error(error: tom.ParseError) -> String {
  "Failed to parse TOML: " <> string.inspect(error)
}

/// Extract dependencies from a specific section of the TOML
fn extract_dependencies(
  toml: Dict(String, Toml),
  key: List(String),
) -> List(Dependency) {
  case tom.get_table(toml, key) {
    Ok(dependency_table) -> parse_dependency_table(dependency_table)
    Error(_) -> []
  }
}

/// Parse a dependencies table into a list of Dependency
fn parse_dependency_table(table: Dict(String, Toml)) -> List(Dependency) {
  let entries = dict.to_list(table)
  parse_dependency_entries(entries, [])
}

/// Loop helper for parsing dependency entries
fn parse_dependency_entries(
  remaining: List(#(String, Toml)),
  accumulator: List(Dependency),
) -> List(Dependency) {
  case remaining {
    [] -> list.reverse(accumulator)
    [entry, ..rest] -> {
      let #(name, value) = entry
      let updated_accumulator =
        case parse_dependency(name, value) {
          Ok(dependency) -> [dependency, ..accumulator]
          Error(_) -> accumulator
        }
      parse_dependency_entries(rest, updated_accumulator)
    }
  }
}

/// Parse a single dependency entry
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

/// Parse a table-format dependency
fn parse_table_dependency(
  name: String,
  table: Dict(String, Toml),
) -> Result(Dependency, Nil) {
  // Check for git dependency
  case dict.get(table, "git") {
    Ok(tom.String(url)) -> Ok(GitDependency(name, url))
    _ ->
      // Check for path dependency
      case dict.get(table, "path") {
        Ok(tom.String(path)) -> Ok(PathDependency(name, path))
        _ ->
          // Check for version in table format
          case dict.get(table, "version") {
            Ok(tom.String(constraint)) -> Ok(HexDependency(name, constraint))
            _ -> Error(Nil)
          }
      }
  }
}

/// Filter to only Hex dependencies (skip git/path)
pub fn filter_hex_dependencies(
  dependencies: List(Dependency),
) -> List(Dependency) {
  filter_hex_dependencies_loop(dependencies, [])
}

/// Loop helper for filtering Hex dependencies
fn filter_hex_dependencies_loop(
  remaining: List(Dependency),
  accumulator: List(Dependency),
) -> List(Dependency) {
  case remaining {
    [] -> list.reverse(accumulator)
    [dependency, ..rest] -> {
      let updated_accumulator =
        case is_hex_dependency(dependency) {
          True -> [dependency, ..accumulator]
          False -> accumulator
        }
      filter_hex_dependencies_loop(rest, updated_accumulator)
    }
  }
}

/// Get the name of a dependency
pub fn get_name(dependency: Dependency) -> String {
  case dependency {
    HexDependency(name, _) -> name
    GitDependency(name, _) -> name
    PathDependency(name, _) -> name
  }
}

/// Get the constraint of a Hex dependency
pub fn get_constraint(dependency: Dependency) -> Option(String) {
  case dependency {
    HexDependency(_, constraint) -> Some(constraint)
    GitDependency(_, _) -> None
    PathDependency(_, _) -> None
  }
}

/// Check if a dependency is a Hex package
pub fn is_hex_dependency(dependency: Dependency) -> Bool {
  case dependency {
    HexDependency(_, _) -> True
    GitDependency(_, _) -> False
    PathDependency(_, _) -> False
  }
}

/// Print dependency information for debugging
pub fn debug_print_dependencies(parsed: ParsedToml) -> Nil {
  io.println("Dependencies:")
  print_dependency_list(parsed.dependencies)

  io.println("\nDev Dependencies:")
  print_dependency_list(parsed.dev_dependencies)
}

/// Print a list of dependencies
fn print_dependency_list(dependencies: List(Dependency)) -> Nil {
  case dependencies {
    [] -> Nil
    [dependency, ..rest] -> {
      print_single_dependency(dependency)
      print_dependency_list(rest)
    }
  }
}

/// Print a single dependency
fn print_single_dependency(dependency: Dependency) -> Nil {
  case dependency {
    HexDependency(name, constraint) ->
      io.println("  " <> name <> " = " <> constraint)
    GitDependency(name, url) ->
      io.println("  " <> name <> " (git: " <> url <> ") [SKIPPED]")
    PathDependency(name, path) ->
      io.println("  " <> name <> " (path: " <> path <> ") [SKIPPED]")
  }
}
