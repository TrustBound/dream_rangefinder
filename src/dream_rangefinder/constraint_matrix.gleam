//// Constraint matrix analysis for identifying version bottlenecks.
////
//// This module builds a matrix showing what version constraints each package
//// places on shared dependencies. It's used to:
////
//// 1. Identify which packages are forcing high minimum versions
//// 2. Calculate theoretical minimum versions before testing
//// 3. Suggest "what-if" scenarios for widening compatibility
////
//// ## How It Works
////
//// For each dependency in your project, we fetch its requirements from Hex
//// and extract the minimum version it requires for shared dependencies.
//// By comparing these across all packages, we can identify bottlenecks.
////
//// ## Example
////
//// If your project has:
//// - gleam_json requiring gleam_stdlib >= 0.34.0
//// - gleam_http requiring gleam_stdlib >= 0.36.0
////
//// The matrix will show that gleam_http is the bottleneck forcing
//// gleam_stdlib to >= 0.36.0.
////
//// ```gleam
//// import dream_rangefinder/constraint_matrix
////
//// let matrix = constraint_matrix.build_matrix(package_names, current_versions)
//// let bottlenecks = constraint_matrix.find_bottlenecks(matrix)
////
//// list.each(bottlenecks, fn(bottleneck) {
////   io.println(bottleneck.dependency_name <> " >= " <>
////     version.to_string(bottleneck.minimum_version) <>
////     " (forced by: " <> string.join(bottleneck.forced_by, ", ") <> ")")
//// })
//// ```

import dream_http_client/client.{type ClientRequest}
import dream_rangefinder/hex_client.{type Requirement}
import dream_rangefinder/types.{type Console}
import dream_rangefinder/version.{type Version}
import gleam/dict.{type Dict}
import gleam/erlang/process
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/set.{type Set}
import gleam/string

/// Delay between Hex API calls to avoid rate limiting (milliseconds).
const api_delay_ms = 700

/// A package with its version and requirements on other packages.
///
/// This represents one row in the constraint matrix, showing what
/// constraints this package places on shared dependencies.
///
/// ## Fields
///
/// - `name`: Package name
/// - `version`: The version we fetched requirements for
/// - `is_dev_dependency`: Whether this is a dev-dependency
/// - `requirements`: List of requirements this package has
///
/// ## Example
///
/// ```gleam
/// PackageConstraints(
///   name: "gleam_json",
///   version: Version(2, 0, 0),
///   is_dev_dependency: False,
///   requirements: [
///     Requirement("gleam_stdlib", ">= 0.34.0 and < 2.0.0"),
///   ],
/// )
/// ```
pub type PackageConstraints {
  PackageConstraints(
    name: String,
    version: Version,
    is_dev_dependency: Bool,
    requirements: List(Requirement),
  )
}

/// The constraint matrix showing what each package requires.
///
/// Contains the full analysis including packages, shared dependencies,
/// and identified bottlenecks.
///
/// ## Fields
///
/// - `packages`: List of packages with their constraints
/// - `shared_dependencies`: Dependencies that appear in multiple packages
/// - `bottlenecks`: Identified version bottlenecks
///
/// ## Example
///
/// ```gleam
/// let matrix = constraint_matrix.build_matrix(packages, versions)
/// io.println("Analyzing " <> int.to_string(list.length(matrix.packages)) <> " packages")
/// io.println("Found " <> int.to_string(list.length(matrix.bottlenecks)) <> " bottlenecks")
/// ```
pub type ConstraintMatrix {
  ConstraintMatrix(
    packages: List(PackageConstraints),
    shared_dependencies: List(String),
    bottlenecks: List(Bottleneck),
  )
}

/// Information about a version bottleneck.
///
/// A bottleneck occurs when one or more packages force a minimum version
/// higher than others require. This information helps maintainers understand
/// why they can't support older versions.
///
/// ## Fields
///
/// - `dependency_name`: The dependency being constrained
/// - `minimum_version`: The highest required minimum version
/// - `forced_by`: Package(s) requiring this version
/// - `could_be_lowered_to`: If dev deps removed, what could it be lowered to
/// - `if_you_loosen`: Which dev deps to loosen to achieve lower version
///
/// ## Example
///
/// ```gleam
/// Bottleneck(
///   dependency_name: "gleam_stdlib",
///   minimum_version: Version(0, 36, 0),
///   forced_by: ["gleam_http"],
///   could_be_lowered_to: Some(Version(0, 34, 0)),
///   if_you_loosen: ["gleeunit"],
/// )
/// ```
pub type Bottleneck {
  Bottleneck(
    dependency_name: String,
    minimum_version: Version,
    forced_by: List(String),
    could_be_lowered_to: option.Option(Version),
    if_you_loosen: List(String),
  )
}

/// Build the constraint matrix by fetching requirements for each package.
///
/// This fetches the requirements for each package from Hex and builds
/// a matrix showing version constraints. Uses rate limiting to avoid
/// hitting Hex API limits.
///
/// ## Arguments
///
/// - `package_names`: List of package names to analyze
/// - `current_versions`: Map of package names to their current versions
///
/// ## Returns
///
/// A `ConstraintMatrix` with packages, shared dependencies, and bottlenecks.
///
/// ## Example
///
/// ```gleam
/// let packages = ["gleam_stdlib", "gleam_json", "gleam_http"]
/// let versions = dict.from_list([
///   #("gleam_stdlib", Version(0, 36, 0)),
///   #("gleam_json", Version(2, 0, 0)),
///   #("gleam_http", Version(3, 6, 0)),
/// ])
/// let matrix = constraint_matrix.build_matrix(packages, versions)
/// ```
pub fn build_matrix(
  package_names: List(String),
  current_versions: Dict(String, Version),
  http_client: ClientRequest,
  console: Console,
) -> ConstraintMatrix {
  build_matrix_with_dev_deps(package_names, current_versions, set.new(), http_client, console)
}

/// Build the constraint matrix with dev dependency information.
///
/// Like `build_matrix`, but also tracks which packages are dev dependencies.
/// This enables the "what-if" analysis to suggest removing dev deps.
///
/// ## Arguments
///
/// - `package_names`: List of package names to analyze
/// - `current_versions`: Map of package names to their current versions
/// - `dev_dependencies`: Set of package names that are dev dependencies
/// - `http_client`: Pre-configured HTTP client with auth headers
/// - `console`: Console for progress output
///
/// ## Returns
///
/// A `ConstraintMatrix` with packages marked as dev/production.
pub fn build_matrix_with_dev_deps(
  package_names: List(String),
  current_versions: Dict(String, Version),
  dev_dependencies: Set(String),
  http_client: ClientRequest,
  console: Console,
) -> ConstraintMatrix {
  console.println("\n=== Building Constraint Matrix ===")
  console.println("Fetching requirements for each package (with rate limiting)...")

  // Fetch requirements for each package at its current version
  let packages =
    fetch_all_package_constraints(package_names, current_versions, dev_dependencies, http_client, console)

  // Shared deps are the ones we're analyzing
  let shared_deps_list = package_names

  // Calculate bottlenecks
  let bottlenecks =
    calculate_bottlenecks(packages, shared_deps_list, dev_dependencies)

  ConstraintMatrix(
    packages: packages,
    shared_dependencies: shared_deps_list,
    bottlenecks: bottlenecks,
  )
}

/// Fetch package constraints for all packages with rate limiting.
fn fetch_all_package_constraints(
  package_names: List(String),
  current_versions: Dict(String, Version),
  dev_dependencies: Set(String),
  http_client: ClientRequest,
  console: Console,
) -> List(PackageConstraints) {
  fetch_package_constraints_loop(
    package_names,
    current_versions,
    dev_dependencies,
    0,
    [],
    http_client,
    console,
  )
}

/// Loop helper for fetching package constraints.
fn fetch_package_constraints_loop(
  remaining_names: List(String),
  current_versions: Dict(String, Version),
  dev_dependencies: Set(String),
  index: Int,
  accumulator: List(PackageConstraints),
  http_client: ClientRequest,
  console: Console,
) -> List(PackageConstraints) {
  case remaining_names {
    [] -> list.reverse(accumulator)
    [name, ..rest] -> {
      apply_rate_limit_delay(index)

      let updated_accumulator =
        case fetch_single_package_constraints(name, current_versions, dev_dependencies, http_client, console) {
          Ok(constraints) -> [constraints, ..accumulator]
          Error(_) -> accumulator
        }

      fetch_package_constraints_loop(
        rest,
        current_versions,
        dev_dependencies,
        index + 1,
        updated_accumulator,
        http_client,
        console,
      )
    }
  }
}

fn apply_rate_limit_delay(index: Int) -> Nil {
  case index > 0 {
    True -> process.sleep(api_delay_ms)
    False -> Nil
  }
}

/// Fetch constraints for a single package.
fn fetch_single_package_constraints(
  name: String,
  current_versions: Dict(String, Version),
  dev_dependencies: Set(String),
  http_client: ClientRequest,
  console: Console,
) -> Result(PackageConstraints, Nil) {
  case dict.get(current_versions, name) {
    Ok(current_version) ->
      fetch_requirements_for_version(
        name,
        current_version,
        dev_dependencies,
        http_client,
        console,
      )
    Error(_) -> Error(Nil)
  }
}

/// Fetch requirements for a package at a specific version.
fn fetch_requirements_for_version(
  name: String,
  current_version: Version,
  dev_dependencies: Set(String),
  http_client: ClientRequest,
  console: Console,
) -> Result(PackageConstraints, Nil) {
  console.println("  " <> name <> " @ " <> version.to_string(current_version))
  case hex_client.fetch_requirements(name, current_version, http_client, console) {
    Ok(requirements) -> {
      let is_dev = set.contains(dev_dependencies, name)
      Ok(PackageConstraints(
        name: name,
        version: current_version,
        is_dev_dependency: is_dev,
        requirements: requirements,
      ))
    }
    Error(error) -> {
      console.println("    Failed: " <> string.inspect(error))
      Error(Nil)
    }
  }
}

/// Calculate bottlenecks from package constraints.
fn calculate_bottlenecks(
  packages: List(PackageConstraints),
  shared_deps: List(String),
  dev_dependencies: Set(String),
) -> List(Bottleneck) {
  calculate_bottlenecks_loop(packages, shared_deps, dev_dependencies, [])
}

/// Loop helper for calculating bottlenecks.
fn calculate_bottlenecks_loop(
  packages: List(PackageConstraints),
  remaining_deps: List(String),
  dev_dependencies: Set(String),
  accumulator: List(Bottleneck),
) -> List(Bottleneck) {
  case remaining_deps {
    [] -> list.reverse(accumulator)
    [dependency_name, ..rest] -> {
      let updated_accumulator =
        case analyze_dependency(packages, dependency_name, dev_dependencies) {
          Ok(bottleneck) -> [bottleneck, ..accumulator]
          Error(_) -> accumulator
        }
      calculate_bottlenecks_loop(packages, rest, dev_dependencies, updated_accumulator)
    }
  }
}

/// Analyze a single dependency for bottlenecks.
fn analyze_dependency(
  packages: List(PackageConstraints),
  dependency_name: String,
  dev_dependencies: Set(String),
) -> Result(Bottleneck, Nil) {
  // Collect all constraints on this dependency
  let constraints =
    collect_constraints_for_dependency(packages, dependency_name)

  case constraints {
    [] -> Error(Nil)
    _ ->
      build_bottleneck_from_constraints(
        constraints,
        dependency_name,
        dev_dependencies,
      )
  }
}

/// Collect version constraints for a dependency from all packages.
fn collect_constraints_for_dependency(
  packages: List(PackageConstraints),
  dependency_name: String,
) -> List(#(String, Version, Bool)) {
  collect_constraints_loop(packages, dependency_name, [])
}

/// Loop helper for collecting constraints.
fn collect_constraints_loop(
  remaining_packages: List(PackageConstraints),
  dependency_name: String,
  accumulator: List(#(String, Version, Bool)),
) -> List(#(String, Version, Bool)) {
  case remaining_packages {
    [] -> list.reverse(accumulator)
    [package, ..rest] -> {
      let updated_accumulator =
        case extract_constraint_for_dependency(package, dependency_name) {
          Ok(constraint) -> [constraint, ..accumulator]
          Error(_) -> accumulator
        }
      collect_constraints_loop(rest, dependency_name, updated_accumulator)
    }
  }
}

/// Extract the constraint a package places on a dependency.
fn extract_constraint_for_dependency(
  package: PackageConstraints,
  dependency_name: String,
) -> Result(#(String, Version, Bool), Nil) {
  case find_requirement_by_name(package.requirements, dependency_name) {
    Ok(requirement) ->
      extract_minimum_from_requirement(package, requirement)
    Error(_) -> Error(Nil)
  }
}

/// Find a requirement by name in a list.
fn find_requirement_by_name(
  requirements: List(Requirement),
  target_name: String,
) -> Result(Requirement, Nil) {
  case requirements {
    [] -> Error(Nil)
    [requirement, ..rest] ->
      case requirement.name == target_name {
        True -> Ok(requirement)
        False -> find_requirement_by_name(rest, target_name)
      }
  }
}

/// Extract minimum version from a requirement.
fn extract_minimum_from_requirement(
  package: PackageConstraints,
  requirement: Requirement,
) -> Result(#(String, Version, Bool), Nil) {
  case hex_client.extract_minimum_version(requirement.constraint) {
    Ok(minimum_version) ->
      Ok(#(package.name, minimum_version, package.is_dev_dependency))
    Error(_) -> Error(Nil)
  }
}

/// Build a bottleneck from collected constraints.
fn build_bottleneck_from_constraints(
  constraints: List(#(String, Version, Bool)),
  dependency_name: String,
  dev_dependencies: Set(String),
) -> Result(Bottleneck, Nil) {
  // Sort by version descending to find highest
  let sorted = sort_constraints_by_version_descending(constraints)

  case sorted {
    [#(_, highest_version, _), ..] -> {
      // Find all packages forcing this version
      let forcing = find_packages_forcing_version(constraints, highest_version)

      // What-if analysis: could we lower if we loosened dev deps?
      let #(could_lower, loosen) =
        what_if_loosen_dev_deps(constraints, highest_version, dev_dependencies)

      Ok(Bottleneck(
        dependency_name: dependency_name,
        minimum_version: highest_version,
        forced_by: forcing,
        could_be_lowered_to: could_lower,
        if_you_loosen: loosen,
      ))
    }
    [] -> Error(Nil)
  }
}

/// Sort constraints by version in descending order.
fn sort_constraints_by_version_descending(
  constraints: List(#(String, Version, Bool)),
) -> List(#(String, Version, Bool)) {
  list.sort(constraints, compare_constraints_by_version_descending)
}

/// Compare two constraints by version in descending order.
fn compare_constraints_by_version_descending(
  constraint_a: #(String, Version, Bool),
  constraint_b: #(String, Version, Bool),
) -> order.Order {
  let #(_, version_a, _) = constraint_a
  let #(_, version_b, _) = constraint_b
  version.compare(version_b, version_a)
}

/// Find packages that are forcing a specific version.
fn find_packages_forcing_version(
  constraints: List(#(String, Version, Bool)),
  target_version: Version,
) -> List(String) {
  find_packages_forcing_version_loop(constraints, target_version, [])
}

/// Loop helper for finding forcing packages.
fn find_packages_forcing_version_loop(
  remaining: List(#(String, Version, Bool)),
  target_version: Version,
  accumulator: List(String),
) -> List(String) {
  case remaining {
    [] -> list.reverse(accumulator)
    [constraint, ..rest] -> {
      let #(package_name, constraint_version, _) = constraint
      let updated_accumulator =
        case version.compare(constraint_version, target_version) {
          order.Eq -> [package_name, ..accumulator]
          _ -> accumulator
        }
      find_packages_forcing_version_loop(rest, target_version, updated_accumulator)
    }
  }
}

/// What-if analysis: check if we could lower the minimum by loosening dev deps.
fn what_if_loosen_dev_deps(
  constraints: List(#(String, Version, Bool)),
  highest_version: Version,
  dev_dependencies: Set(String),
) -> #(Option(Version), List(String)) {
  // Find dev deps that are forcing the highest version
  let dev_forcers =
    find_dev_deps_forcing_version(constraints, highest_version)

  case dev_forcers {
    [] -> #(None, [])
    forcers -> {
      // Find highest non-dev constraint
      let non_dev_constraints =
        filter_non_dev_constraints(constraints, dev_dependencies)

      analyze_non_dev_constraints(non_dev_constraints, highest_version, forcers)
    }
  }
}

/// Find dev dependencies forcing a version.
fn find_dev_deps_forcing_version(
  constraints: List(#(String, Version, Bool)),
  target_version: Version,
) -> List(String) {
  find_dev_deps_forcing_version_loop(constraints, target_version, [])
}

/// Loop helper for finding dev deps forcing version.
fn find_dev_deps_forcing_version_loop(
  remaining: List(#(String, Version, Bool)),
  target_version: Version,
  accumulator: List(String),
) -> List(String) {
  case remaining {
    [] -> list.reverse(accumulator)
    [constraint, ..rest] -> {
      let #(package_name, constraint_version, is_dev) = constraint
      let is_forcing = version.compare(constraint_version, target_version) == order.Eq
      let updated_accumulator =
        case is_dev && is_forcing {
          True -> [package_name, ..accumulator]
          False -> accumulator
        }
      find_dev_deps_forcing_version_loop(rest, target_version, updated_accumulator)
    }
  }
}

/// Filter constraints to only non-dev dependencies.
fn filter_non_dev_constraints(
  constraints: List(#(String, Version, Bool)),
  dev_dependencies: Set(String),
) -> List(#(String, Version, Bool)) {
  filter_non_dev_constraints_loop(constraints, dev_dependencies, [])
}

/// Loop helper for filtering non-dev constraints.
fn filter_non_dev_constraints_loop(
  remaining: List(#(String, Version, Bool)),
  dev_dependencies: Set(String),
  accumulator: List(#(String, Version, Bool)),
) -> List(#(String, Version, Bool)) {
  case remaining {
    [] -> list.reverse(accumulator)
    [constraint, ..rest] -> {
      let #(package_name, _, _) = constraint
      let updated_accumulator =
        case set.contains(dev_dependencies, package_name) {
          True -> accumulator
          False -> [constraint, ..accumulator]
        }
      filter_non_dev_constraints_loop(rest, dev_dependencies, updated_accumulator)
    }
  }
}

/// Analyze non-dev constraints for what-if analysis.
fn analyze_non_dev_constraints(
  non_dev_constraints: List(#(String, Version, Bool)),
  highest_version: Version,
  forcers: List(String),
) -> #(Option(Version), List(String)) {
  case non_dev_constraints {
    [] -> #(None, forcers)
    _ -> {
      let sorted_non_dev =
        sort_constraints_by_version_descending(non_dev_constraints)
      extract_what_if_result(sorted_non_dev, highest_version, forcers)
    }
  }
}

/// Extract what-if result from sorted non-dev constraints.
fn extract_what_if_result(
  sorted_constraints: List(#(String, Version, Bool)),
  highest_version: Version,
  forcers: List(String),
) -> #(Option(Version), List(String)) {
  case sorted_constraints {
    [#(_, non_dev_highest, _), ..] -> {
      case version.compare(non_dev_highest, highest_version) {
        order.Lt -> #(Some(non_dev_highest), forcers)
        _ -> #(None, [])
      }
    }
    [] -> #(None, forcers)
  }
}

/// Get bottlenecks from the matrix.
///
/// Returns the pre-calculated bottlenecks from when the matrix was built.
///
/// ## Arguments
///
/// - `matrix`: The constraint matrix
///
/// ## Returns
///
/// List of identified bottlenecks.
///
/// ## Example
///
/// ```gleam
/// let bottlenecks = constraint_matrix.find_bottlenecks(matrix)
/// list.each(bottlenecks, fn(bottleneck) {
///   io.println(bottleneck.dependency_name <> " is a bottleneck")
/// })
/// ```
pub fn find_bottlenecks(matrix: ConstraintMatrix) -> List(Bottleneck) {
  matrix.bottlenecks
}

/// Generate markdown report of the constraint matrix.
///
/// Produces a formatted markdown string showing the constraint matrix,
/// bottleneck analysis, and what-if suggestions.
///
/// ## Arguments
///
/// - `matrix`: The constraint matrix to report on
/// - `dev_deps`: Set of dev dependency names (for marking in output)
///
/// ## Returns
///
/// Markdown-formatted string suitable for writing to a file.
///
/// ## Example
///
/// ```gleam
/// let report = constraint_matrix.generate_report(matrix, dev_deps)
/// simplifile.write("CONSTRAINT_ANALYSIS.md", report)
/// ```
pub fn generate_report(
  matrix: ConstraintMatrix,
  dev_deps: Set(String),
) -> String {
  let bottlenecks = find_bottlenecks(matrix)

  // Get sorted list of shared deps for columns
  let shared_deps_list = list.sort(matrix.shared_dependencies, string.compare)

  // Build header
  let header =
    "| Package (version) | " <> string.join(shared_deps_list, " | ") <> " |"

  let separator = build_separator(shared_deps_list)

  // Build rows - mark dev deps
  let rows = build_package_rows(matrix.packages, shared_deps_list, dev_deps)

  // Build bottleneck analysis
  let bottleneck_lines = build_bottleneck_lines(bottlenecks)

  // Generate what-if analysis
  let what_if_lines = generate_what_if_analysis(bottlenecks)

  build_report_string(header, separator, rows, bottleneck_lines, what_if_lines)
}

/// Build the separator line for the table.
fn build_separator(shared_deps_list: List(String)) -> String {
  let column_separators = build_column_separators(shared_deps_list, [])
  "|-------------------|" <> string.join(column_separators, "|") <> "|"
}

/// Build column separator strings.
fn build_column_separators(
  remaining: List(String),
  accumulator: List(String),
) -> List(String) {
  case remaining {
    [] -> list.reverse(accumulator)
    [_, ..rest] -> build_column_separators(rest, ["-------", ..accumulator])
  }
}

/// Build rows for all packages.
fn build_package_rows(
  packages: List(PackageConstraints),
  shared_deps_list: List(String),
  dev_deps: Set(String),
) -> List(String) {
  build_package_rows_loop(packages, shared_deps_list, dev_deps, [])
}

/// Loop helper for building package rows.
fn build_package_rows_loop(
  remaining: List(PackageConstraints),
  shared_deps_list: List(String),
  dev_deps: Set(String),
  accumulator: List(String),
) -> List(String) {
  case remaining {
    [] -> list.reverse(accumulator)
    [package, ..rest] -> {
      let row = build_single_package_row(package, shared_deps_list, dev_deps)
      build_package_rows_loop(rest, shared_deps_list, dev_deps, [row, ..accumulator])
    }
  }
}

/// Build a single package row.
fn build_single_package_row(
  package: PackageConstraints,
  shared_deps_list: List(String),
  dev_deps: Set(String),
) -> String {
  let dev_marker = case set.contains(dev_deps, package.name) {
    True -> " [dev]"
    False -> ""
  }
  let package_label =
    package.name
    <> " ("
    <> version.to_string(package.version)
    <> ")"
    <> dev_marker
  let cells = build_row_cells(package.requirements, shared_deps_list, [])

  "| " <> package_label <> " | " <> string.join(cells, " | ") <> " |"
}

/// Build cells for a row.
fn build_row_cells(
  requirements: List(Requirement),
  remaining_deps: List(String),
  accumulator: List(String),
) -> List(String) {
  case remaining_deps {
    [] -> list.reverse(accumulator)
    [dependency_name, ..rest] -> {
      let cell = build_cell_for_dependency(requirements, dependency_name)
      build_row_cells(requirements, rest, [cell, ..accumulator])
    }
  }
}

/// Build a cell for a specific dependency.
fn build_cell_for_dependency(
  requirements: List(Requirement),
  dependency_name: String,
) -> String {
  case find_requirement_by_name(requirements, dependency_name) {
    Ok(requirement) -> format_constraint(requirement.constraint)
    Error(_) -> "-"
  }
}

/// Build bottleneck description lines.
fn build_bottleneck_lines(bottlenecks: List(Bottleneck)) -> List(String) {
  build_bottleneck_lines_loop(bottlenecks, [])
}

/// Loop helper for building bottleneck lines.
fn build_bottleneck_lines_loop(
  remaining: List(Bottleneck),
  accumulator: List(String),
) -> List(String) {
  case remaining {
    [] -> list.reverse(accumulator)
    [bottleneck, ..rest] -> {
      let line =
        "- **"
        <> bottleneck.dependency_name
        <> "**: Minimum >= "
        <> version.to_string(bottleneck.minimum_version)
        <> " (forced by: "
        <> string.join(bottleneck.forced_by, ", ")
        <> ")"
      build_bottleneck_lines_loop(rest, [line, ..accumulator])
    }
  }
}

/// Generate what-if analysis - suggest ways to widen compatibility.
fn generate_what_if_analysis(bottlenecks: List(Bottleneck)) -> List(String) {
  generate_what_if_analysis_loop(bottlenecks, [])
}

/// Loop helper for what-if analysis.
fn generate_what_if_analysis_loop(
  remaining: List(Bottleneck),
  accumulator: List(String),
) -> List(String) {
  case remaining {
    [] -> list.reverse(accumulator)
    [bottleneck, ..rest] -> {
      let updated_accumulator =
        case format_what_if_line(bottleneck) {
          Ok(line) -> [line, ..accumulator]
          Error(_) -> accumulator
        }
      generate_what_if_analysis_loop(rest, updated_accumulator)
    }
  }
}

/// Format a single what-if analysis line.
fn format_what_if_line(bottleneck: Bottleneck) -> Result(String, Nil) {
  case bottleneck.could_be_lowered_to, bottleneck.if_you_loosen {
    Some(lower_version), [_, ..] as packages ->
      Ok(
        "- **"
        <> bottleneck.dependency_name
        <> "**: Could be lowered to >= "
        <> version.to_string(lower_version)
        <> " if you loosen dev-deps: "
        <> string.join(packages, ", "),
      )
    _, _ -> Error(Nil)
  }
}

/// Build the complete report string.
fn build_report_string(
  header: String,
  separator: String,
  rows: List(String),
  bottleneck_lines: List(String),
  what_if_lines: List(String),
) -> String {
  [
    "# Constraint Matrix Analysis",
    "",
    "## What Each Package Requires",
    "",
    "This table shows the version constraints each package places on shared dependencies.",
    "",
    header,
    separator,
    ..rows
  ]
  |> list.append([
    "",
    "## Bottleneck Analysis",
    "",
    "These are the packages forcing the highest minimum versions:",
    "",
    ..bottleneck_lines
  ])
  |> list.append([
    "",
    "## What-If Analysis",
    "",
    "Potential ways to widen your compatibility:",
    "",
    ..what_if_lines
  ])
  |> list.append([
    "",
    "## Interpretation",
    "",
    "- If you want to support older versions of a dependency, you need to also support older versions of the packages that force it higher.",
    "- Packages marked with `-` don't have a direct dependency on that column's package.",
    "",
  ])
  |> string.join("\n")
}

/// Format a constraint for display (shorten it).
fn format_constraint(constraint: String) -> String {
  let trimmed = string.trim(constraint)

  // Extract just the minimum version for brevity
  case hex_client.extract_minimum_version(trimmed) {
    Ok(parsed_version) -> ">= " <> version.to_string(parsed_version)
    Error(_) -> trimmed
  }
}

/// Print the constraint matrix to stdout.
///
/// Generates and prints the report. Useful for debugging.
///
/// ## Arguments
///
/// - `matrix`: The constraint matrix to print
/// - `dev_deps`: Set of dev dependency names
/// - `console`: Console dependency for printing
pub fn print_matrix(
  matrix: ConstraintMatrix,
  dev_deps: Set(String),
  console: Console,
) -> Nil {
  let report = generate_report(matrix, dev_deps)
  console.println("\n" <> report)
}

/// Get the theoretical minimum versions based on bottleneck analysis.
///
/// Returns a dictionary mapping each dependency to its theoretical minimum
/// version (the highest minimum required by any package).
///
/// ## Arguments
///
/// - `matrix`: The constraint matrix
///
/// ## Returns
///
/// Dict mapping package names to minimum versions.
///
/// ## Example
///
/// ```gleam
/// let minimums = constraint_matrix.get_theoretical_minimums(matrix)
/// case dict.get(minimums, "gleam_stdlib") {
///   Ok(minimum_version) -> io.println("Minimum: " <> version.to_string(minimum_version))
///   Error(_) -> io.println("No minimum found")
/// }
/// ```
pub fn get_theoretical_minimums(
  matrix: ConstraintMatrix,
) -> Dict(String, Version) {
  let bottlenecks = find_bottlenecks(matrix)
  build_minimums_dict(bottlenecks, dict.new())
}

/// Build a dict of minimum versions from bottlenecks.
fn build_minimums_dict(
  remaining: List(Bottleneck),
  accumulator: Dict(String, Version),
) -> Dict(String, Version) {
  case remaining {
    [] -> accumulator
    [bottleneck, ..rest] -> {
      let updated =
        dict.insert(
          accumulator,
          bottleneck.dependency_name,
          bottleneck.minimum_version,
        )
      build_minimums_dict(rest, updated)
    }
  }
}

/// Filter versions to only those at or above the theoretical minimum.
///
/// Uses the bottleneck analysis to skip versions that can't possibly work
/// because they're below what other packages require.
///
/// ## Arguments
///
/// - `package_name`: The package to filter versions for
/// - `versions`: List of available versions
/// - `minimums`: Theoretical minimums from `get_theoretical_minimums`
///
/// ## Returns
///
/// Filtered list containing only viable versions.
///
/// ## Example
///
/// ```gleam
/// let minimums = constraint_matrix.get_theoretical_minimums(matrix)
/// let viable = constraint_matrix.filter_viable_versions("gleam_stdlib", all_versions, minimums)
/// // viable now contains only versions >= theoretical minimum
/// ```
pub fn filter_viable_versions(
  package_name: String,
  versions: List(Version),
  minimums: Dict(String, Version),
) -> List(Version) {
  case dict.get(minimums, package_name) {
    Ok(minimum_version) ->
      filter_versions_by_minimum(versions, minimum_version, [])
    Error(_) -> versions
    // No minimum constraint, keep all
  }
}

/// Filter versions to those >= minimum.
fn filter_versions_by_minimum(
  remaining: List(Version),
  minimum_version: Version,
  accumulator: List(Version),
) -> List(Version) {
  case remaining {
    [] -> list.reverse(accumulator)
    [candidate_version, ..rest] -> {
      let updated_accumulator =
        case version.compare(candidate_version, minimum_version) {
          order.Lt -> accumulator
          _ -> [candidate_version, ..accumulator]
        }
      filter_versions_by_minimum(rest, minimum_version, updated_accumulator)
    }
  }
}
