//// Markdown formatters for dream_rangefinder reports.
////
//// This module generates three types of markdown reports:
//// - **COMPATIBILITY.md**: User-facing simple compatibility table
//// - **COMPATIBILITY_REPORT.md**: Detailed maintainer report
//// - **CONSTRAINT_ANALYSIS.md**: Constraint analysis report
////
//// All functions are pure and return strings.

import dream_rangefinder/config.{type Config}
import dream_rangefinder/constraint_matrix.{
  type Bottleneck, type ConstraintMatrix, type PackageConstraints,
}
import dream_rangefinder/hex_client
import dream_rangefinder/result.{
  type AnalysisResult, type AnalysisSummary, type CombinationResult,
  type PackageResult, type PackageStatus, type QuickWin, type TestError,
  CombinationFailed, CombinationPassed, CombinationSkipped, FullRangeFound,
  NoRangeFound, PartialRangeFound, Skipped,
}
import dream_rangefinder/version
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/set.{type Set}
import gleam/string

// ============================================================================
// Aligned Table Utilities
// ============================================================================

/// Build a properly aligned markdown table from headers and rows.
fn build_aligned_table(
  headers: List(String),
  rows: List(List(String)),
) -> String {
  let column_widths = calculate_column_widths(headers, rows)
  let header_line = build_table_row(headers, column_widths)
  let separator_line = build_separator_row(column_widths)
  let data_lines = list.map(rows, build_table_row(_, column_widths))

  [header_line, separator_line, ..data_lines]
  |> string.join("\n")
}

fn calculate_column_widths(
  headers: List(String),
  rows: List(List(String)),
) -> List(Int) {
  let header_widths = list.map(headers, string.length)
  list.fold(rows, header_widths, update_widths_for_row)
}

fn update_widths_for_row(
  current_widths: List(Int),
  row: List(String),
) -> List(Int) {
  list.map2(current_widths, row, max_width)
}

fn max_width(current: Int, cell: String) -> Int {
  let cell_width = string.length(cell)
  case cell_width > current {
    True -> cell_width
    False -> current
  }
}

fn build_table_row(cells: List(String), widths: List(Int)) -> String {
  let padded_cells = list.map2(cells, widths, pad_cell)
  "| " <> string.join(padded_cells, " | ") <> " |"
}

fn pad_cell(content: String, width: Int) -> String {
  let padding_needed = width - string.length(content)
  content <> string.repeat(" ", padding_needed)
}

fn build_separator_row(widths: List(Int)) -> String {
  let separators = list.map(widths, build_separator_cell)
  "|" <> string.join(separators, "|") <> "|"
}

fn build_separator_cell(width: Int) -> String {
  string.repeat("-", width + 2)
}

// ============================================================================
// COMPATIBILITY.md - User-facing simple report
// ============================================================================

/// Generate the user-facing COMPATIBILITY.md content.
///
/// This is a simple, clean report for library users showing the
/// compatible version ranges.
///
/// ## Example
///
/// ```gleam
/// let content = format.compatibility_markdown(analysis_result)
/// simplifile.write("COMPATIBILITY.md", content)
/// ```
pub fn compatibility_markdown(analysis: AnalysisResult) -> String {
  let headers = ["Package", "Minimum", "Maximum", "Status"]
  let rows = list.map(analysis.packages, compatibility_row_cells)
  let table = build_aligned_table(headers, rows)

  let test_command_text = case analysis.test_commands {
    [single] -> "All versions tested with: `" <> single <> "`"
    commands ->
      "All versions tested with: "
      <> string.join(list.map(commands, wrap_command_in_backticks), ", ")
  }

  [
    "# Compatibility",
    "",
    table,
    "",
    test_command_text,
    "",
    "Last tested: " <> analysis.started_at,
  ]
  |> string.join("\n")
}

fn wrap_command_in_backticks(command: String) -> String {
  "`" <> command <> "`"
}

fn compatibility_row_cells(package: PackageResult) -> List(String) {
  let minimum = case package.lowest_compatible {
    Some(compatible) -> version.to_string(compatible.version)
    None -> "N/A"
  }

  let maximum = case package.highest_compatible {
    Some(compatible) -> version.to_string(compatible.version)
    None -> "N/A"
  }

  let status = result.status_to_string(package.status)

  [package.name, minimum, maximum, status]
}

// ============================================================================
// COMPATIBILITY_REPORT.md - Maintainer-facing detailed report
// ============================================================================

/// Generate the maintainer-facing COMPATIBILITY_REPORT.md content.
///
/// This is a comprehensive report with summary statistics, quick wins,
/// bottleneck analysis, and detailed compatibility data.
///
/// ## Example
///
/// ```gleam
/// let content = format.report_markdown(analysis_result, config)
/// simplifile.write("COMPATIBILITY_REPORT.md", content)
/// ```
pub fn report_markdown(analysis: AnalysisResult, config: Config) -> String {
  let summary = result.summarize(analysis)
  let quick_wins = result.find_quick_wins(analysis)

  [
    format_report_header(analysis, summary),
    "",
    format_test_configuration(analysis, config),
    "",
    format_combination_section(analysis.combination_test),
    "",
    format_quick_wins_section(quick_wins),
    "",
    format_recommended_toml(analysis.packages),
    "",
    format_bottleneck_section(analysis.constraint_matrix),
    "",
    format_full_compatibility_table(analysis.packages),
    "",
    format_resolved_at_boundaries(analysis.packages),
    "",
    format_errors_section(analysis.errors),
    "",
    format_methodology_section(),
  ]
  |> string.join("\n")
}

fn format_report_header(
  analysis: AnalysisResult,
  summary: AnalysisSummary,
) -> String {
  let duration_text = format_duration(analysis.duration_ms)

  let summary_headers = ["Metric", "Value"]
  let summary_rows = [
    ["Packages analyzed", int.to_string(summary.total_packages)],
    ["Full range found", int.to_string(summary.full_range_found)],
    ["Partial range found", int.to_string(summary.partial_range_found)],
    ["No range found", int.to_string(summary.no_range_found)],
    ["Skipped", int.to_string(summary.skipped)],
    ["Versions tested", int.to_string(summary.total_versions_tested)],
    [
      "Versions skipped",
      int.to_string(summary.total_versions_skipped)
        <> " (below theoretical minimum)",
    ],
  ]
  let summary_table = build_aligned_table(summary_headers, summary_rows)

  [
    "# Dependency Compatibility Analysis Report",
    "",
    "**Project**: `" <> analysis.project_path <> "`",
    "**Generated**: " <> analysis.started_at,
    "**Duration**: " <> duration_text,
    "",
    "## Summary",
    "",
    summary_table,
  ]
  |> string.join("\n")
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

fn format_test_configuration(analysis: AnalysisResult, config: Config) -> String {
  let commands_text =
    list.map(analysis.test_commands, format_command_list_item)
    |> string.join("\n")

  let include_dev_text = case analysis.include_dev_dependencies {
    True -> "Yes"
    False -> "No"
  }

  let excluded_text = case analysis.excluded_packages {
    [] -> "None"
    packages -> string.join(packages, ", ")
  }

  let resolve_only_text = case config.resolve_only {
    True -> "Yes (tests skipped)"
    False -> "No"
  }

  [
    "## Test Configuration",
    "",
    "**Test commands**:",
    commands_text,
    "",
    "**Include dev dependencies**: " <> include_dev_text,
    "**Excluded packages**: " <> excluded_text,
    "**Resolve only**: " <> resolve_only_text,
  ]
  |> string.join("\n")
}

fn format_command_list_item(command: String) -> String {
  "  - `" <> command <> "`"
}

fn format_combination_section(combination: CombinationResult) -> String {
  case combination {
    CombinationPassed(resolved) -> format_combination_passed(resolved)
    CombinationFailed(error) -> format_combination_failed(error)
    CombinationSkipped(reason) -> format_combination_skipped(reason)
  }
}

fn format_combination_passed(resolved: Dict(String, String)) -> String {
  let sorted_entries =
    resolved
    |> dict.to_list
    |> list.sort(compare_entries_by_name)

  let headers = ["Package", "Version"]
  let rows = list.map(sorted_entries, entry_to_row)
  let table = build_aligned_table(headers, rows)

  [
    "## Combination Test Result: PASSED",
    "",
    "All discovered minimum versions work together!",
    "",
    "**Resolved versions at minimums**:",
    "",
    table,
  ]
  |> string.join("\n")
}

fn compare_entries_by_name(
  entry_a: #(String, String),
  entry_b: #(String, String),
) -> order.Order {
  string.compare(entry_a.0, entry_b.0)
}

fn entry_to_row(entry: #(String, String)) -> List(String) {
  let #(name, version_string) = entry
  [name, version_string]
}

fn format_combination_failed(error: String) -> String {
  [
    "## Combination Test Result: FAILED",
    "",
    "The discovered minimum versions do **not** work together.",
    "",
    "**Error**: " <> error,
    "",
    "This means some minimums need to be adjusted for mutual compatibility.",
  ]
  |> string.join("\n")
}

fn format_combination_skipped(reason: String) -> String {
  ["## Combination Test Result: SKIPPED", "", "**Reason**: " <> reason]
  |> string.join("\n")
}

fn format_quick_wins_section(quick_wins: List(QuickWin)) -> String {
  case quick_wins {
    [] -> format_no_quick_wins()
    wins -> format_quick_wins_list(wins)
  }
}

fn format_no_quick_wins() -> String {
  [
    "## Quick Wins",
    "",
    "No quick wins identified - your version constraints are already optimal!",
  ]
  |> string.join("\n")
}

fn format_quick_wins_list(wins: List(QuickWin)) -> String {
  let headers = ["Package", "Current Min", "Discovered Min", "Versions Gained"]
  let rows = list.map(wins, quick_win_to_row)
  let table = build_aligned_table(headers, rows)

  [
    "## Quick Wins",
    "",
    "These packages can have their minimum version lowered based on testing:",
    "",
    table,
  ]
  |> string.join("\n")
}

fn quick_win_to_row(win: QuickWin) -> List(String) {
  [
    win.package_name,
    version.to_string(win.current_minimum),
    "**" <> version.to_string(win.discovered_minimum) <> "**",
    "+" <> int.to_string(win.versions_gained),
  ]
}

fn format_recommended_toml(packages: List(PackageResult)) -> String {
  let lines = list.filter_map(packages, format_toml_line)

  case lines {
    [] -> format_no_recommendations()
    toml_lines -> format_toml_block(toml_lines)
  }
}

fn format_toml_line(package: PackageResult) -> Result(String, Nil) {
  case package.lowest_compatible, package.highest_compatible {
    Some(low), Some(high) -> Ok(format_full_constraint(package.name, low, high))
    Some(low), None -> Ok(format_lower_bound_only(package.name, low))
    _, _ -> Error(Nil)
  }
}

fn format_full_constraint(
  name: String,
  low: result.CompatibleVersion,
  high: result.CompatibleVersion,
) -> String {
  let next_major = int.to_string(high.version.major + 1)
  name
  <> " = \">= "
  <> version.to_string(low.version)
  <> " and < "
  <> next_major
  <> ".0.0\""
}

fn format_lower_bound_only(
  name: String,
  low: result.CompatibleVersion,
) -> String {
  name
  <> " = \">= "
  <> version.to_string(low.version)
  <> "\"  # Upper bound unknown"
}

fn format_no_recommendations() -> String {
  [
    "## Recommended gleam.toml",
    "",
    "Unable to generate recommendations - no compatible ranges found.",
  ]
  |> string.join("\n")
}

fn format_toml_block(toml_lines: List(String)) -> String {
  [
    "## Recommended gleam.toml",
    "",
    "Copy-paste these updated constraints:",
    "",
    "```toml",
    "[dependencies]",
    ..toml_lines
  ]
  |> list.append(["```"])
  |> string.join("\n")
}

fn format_bottleneck_section(matrix: ConstraintMatrix) -> String {
  case matrix.bottlenecks {
    [] -> format_no_bottlenecks()
    bottlenecks -> format_bottlenecks_list(bottlenecks)
  }
}

fn format_no_bottlenecks() -> String {
  [
    "## Bottleneck Analysis",
    "",
    "No bottlenecks identified in the constraint matrix.",
  ]
  |> string.join("\n")
}

fn format_bottlenecks_list(bottlenecks: List(Bottleneck)) -> String {
  let items = list.map(bottlenecks, format_bottleneck_item)

  [
    "## Bottleneck Analysis",
    "",
    "These dependencies have version constraints forced by other packages:",
    "",
    ..items
  ]
  |> string.join("\n")
}

fn format_bottleneck_item(bottleneck: Bottleneck) -> String {
  let forced_by_text = string.join(bottleneck.forced_by, ", ")
  let what_if_text = format_bottleneck_what_if(bottleneck)

  "- **"
  <> bottleneck.dependency_name
  <> "**: Minimum >= "
  <> version.to_string(bottleneck.minimum_version)
  <> " (forced by: "
  <> forced_by_text
  <> ")"
  <> what_if_text
}

fn format_bottleneck_what_if(bottleneck: Bottleneck) -> String {
  case bottleneck.could_be_lowered_to, bottleneck.if_you_loosen {
    Some(lower_version), [_, ..] as packages ->
      "\n  - **What-if**: Could be lowered to "
      <> version.to_string(lower_version)
      <> " if you loosen: "
      <> string.join(packages, ", ")
    _, _ -> ""
  }
}

fn format_full_compatibility_table(packages: List(PackageResult)) -> String {
  let headers = [
    "Package",
    "Current Constraint",
    "Lowest",
    "Highest",
    "Available",
    "Tested",
    "Status",
  ]
  let rows = list.map(packages, full_table_row_cells)
  let table = build_aligned_table(headers, rows)

  ["## Full Compatibility Table", "", table]
  |> string.join("\n")
}

fn full_table_row_cells(package: PackageResult) -> List(String) {
  let lowest = case package.lowest_compatible {
    Some(compatible) -> version.to_string(compatible.version)
    None -> "N/A"
  }

  let highest = case package.highest_compatible {
    Some(compatible) -> version.to_string(compatible.version)
    None -> "N/A"
  }

  let available = int.to_string(list.length(package.available_versions))
  let tested = int.to_string(package.versions_tested)
  let status_icon = status_to_icon(package.status)

  [
    package.name,
    package.current_constraint,
    lowest,
    highest,
    available,
    tested,
    status_icon,
  ]
}

fn status_to_icon(status: PackageStatus) -> String {
  case status {
    FullRangeFound -> "✅"
    PartialRangeFound -> "⚠️"
    NoRangeFound -> "❌"
    Skipped -> "⏭️"
  }
}

fn format_resolved_at_boundaries(packages: List(PackageResult)) -> String {
  let sections = list.filter_map(packages, format_boundary_section)

  case sections {
    [] -> ""
    _ ->
      [
        "## Resolved Dependencies at Boundaries",
        "",
        "What other dependencies resolved to when each package was pinned at its boundaries:",
        "",
        ..sections
      ]
      |> string.join("\n\n")
  }
}

fn format_boundary_section(package: PackageResult) -> Result(String, Nil) {
  case package.lowest_compatible, package.highest_compatible {
    Some(low), Some(high) -> {
      let low_deps = format_resolved_deps("lowest", low.resolved_dependencies)
      let high_deps =
        format_resolved_deps("highest", high.resolved_dependencies)

      Ok("### " <> package.name <> "\n\n" <> low_deps <> "\n\n" <> high_deps)
    }
    _, _ -> Error(Nil)
  }
}

fn format_resolved_deps(label: String, deps: Dict(String, String)) -> String {
  let sorted_entries =
    deps
    |> dict.to_list
    |> list.sort(compare_entries_by_name)

  let lines = list.map(sorted_entries, format_resolved_dep_line)

  "**At " <> label <> "**:\n" <> string.join(lines, "\n")
}

fn format_resolved_dep_line(entry: #(String, String)) -> String {
  let #(name, version_string) = entry
  "  - " <> name <> ": " <> version_string
}

fn format_errors_section(errors: List(TestError)) -> String {
  case errors {
    [] -> ""
    _ -> format_errors_table(errors)
  }
}

fn format_errors_table(errors: List(TestError)) -> String {
  let headers = ["Package", "Version", "Error"]
  let rows = list.map(errors, error_to_row)
  let table = build_aligned_table(headers, rows)

  [
    "## Errors Encountered",
    "",
    "These errors occurred during testing:",
    "",
    table,
  ]
  |> string.join("\n")
}

fn error_to_row(error: TestError) -> List(String) {
  let version_string = version.to_string(error.version)
  let message = truncate_string(error.message, 60)

  [error.package_name, version_string, message]
}

fn truncate_string(text: String, max_length: Int) -> String {
  case string.length(text) > max_length {
    True -> string.slice(text, 0, max_length - 3) <> "..."
    False -> text
  }
}

fn format_methodology_section() -> String {
  [
    "## Methodology",
    "",
    "1. Parse `gleam.toml` to extract dependencies",
    "2. Fetch available versions for each package from Hex.pm",
    "3. Build constraint matrix to identify theoretical minimum versions",
    "4. For each package, use binary search to find:",
    "   - **Lowest compatible**: Start from theoretical minimum, search upward",
    "   - **Highest compatible**: Start from newest version, search downward",
    "5. For each version tested:",
    "   - Pin the package to that exact version (`== X.Y.Z`)",
    "   - Open all other packages to `>= 0.0.0`",
    "   - Run `gleam deps download` to verify resolution",
    "   - Run configured test commands",
    "6. Test all discovered minimums together (combination test)",
    "7. Generate reports",
  ]
  |> string.join("\n")
}

// ============================================================================
// CONSTRAINT_ANALYSIS.md - Constraint analysis report
// ============================================================================

/// Generate the CONSTRAINT_ANALYSIS.md content.
///
/// This shows what each package requires of shared dependencies
/// and identifies bottlenecks.
///
/// ## Example
///
/// ```gleam
/// let content = format.matrix_markdown(analysis_result.constraint_matrix, dev_deps)
/// simplifile.write("CONSTRAINT_ANALYSIS.md", content)
/// ```
pub fn matrix_markdown(
  matrix: ConstraintMatrix,
  dev_dependencies: Set(String),
) -> String {
  [
    "# Constraint Matrix Analysis",
    "",
    format_matrix_table(matrix, dev_dependencies),
    "",
    format_matrix_bottlenecks(matrix.bottlenecks),
    "",
    format_what_if_analysis(matrix.bottlenecks),
    "",
    format_matrix_interpretation(),
  ]
  |> string.join("\n")
}

fn format_matrix_table(
  matrix: ConstraintMatrix,
  dev_dependencies: Set(String),
) -> String {
  let shared_dependencies = matrix.shared_dependencies

  case shared_dependencies {
    [] -> "No shared dependencies to analyze."
    _ ->
      format_matrix_table_with_data(
        matrix,
        shared_dependencies,
        dev_dependencies,
      )
  }
}

fn format_matrix_table_with_data(
  matrix: ConstraintMatrix,
  shared_dependencies: List(String),
  dev_dependencies: Set(String),
) -> String {
  let headers = ["Package (version)", ..shared_dependencies]
  let rows =
    list.map(matrix.packages, matrix_row_cells(
      shared_dependencies,
      dev_dependencies,
      _,
    ))
  let table = build_aligned_table(headers, rows)

  [
    "## What Each Package Requires",
    "",
    "This table shows the version constraints each package places on shared dependencies.",
    "",
    table,
  ]
  |> string.join("\n")
}

fn matrix_row_cells(
  shared_dependencies: List(String),
  dev_dependencies: Set(String),
  package: PackageConstraints,
) -> List(String) {
  let dev_marker = case set.contains(dev_dependencies, package.name) {
    True -> " [dev]"
    False -> ""
  }

  let package_label =
    package.name
    <> " ("
    <> version.to_string(package.version)
    <> ")"
    <> dev_marker

  let cells =
    list.map(shared_dependencies, format_requirement_cell(
      package.requirements,
      _,
    ))

  [package_label, ..cells]
}

fn format_requirement_cell(
  requirements: List(hex_client.Requirement),
  dependency_name: String,
) -> String {
  case find_requirement_by_name(requirements, dependency_name) {
    Ok(requirement) -> format_constraint(requirement.constraint)
    Error(_) -> "-"
  }
}

fn find_requirement_by_name(
  requirements: List(hex_client.Requirement),
  name: String,
) -> Result(hex_client.Requirement, Nil) {
  list.find(requirements, requirement_has_name(name, _))
}

fn requirement_has_name(
  name: String,
  requirement: hex_client.Requirement,
) -> Bool {
  requirement.name == name
}

fn format_constraint(constraint: String) -> String {
  case hex_client.extract_minimum_version(constraint) {
    Ok(parsed_version) -> ">= " <> version.to_string(parsed_version)
    Error(_) -> string.trim(constraint)
  }
}

fn format_matrix_bottlenecks(bottlenecks: List(Bottleneck)) -> String {
  case bottlenecks {
    [] -> format_no_matrix_bottlenecks()
    _ -> format_matrix_bottlenecks_list(bottlenecks)
  }
}

fn format_no_matrix_bottlenecks() -> String {
  ["## Bottleneck Analysis", "", "No bottlenecks identified."]
  |> string.join("\n")
}

fn format_matrix_bottlenecks_list(bottlenecks: List(Bottleneck)) -> String {
  let items = list.map(bottlenecks, format_matrix_bottleneck_item)

  [
    "## Bottleneck Analysis",
    "",
    "These packages are forcing the highest minimum versions:",
    "",
    ..items
  ]
  |> string.join("\n")
}

fn format_matrix_bottleneck_item(bottleneck: Bottleneck) -> String {
  "- **"
  <> bottleneck.dependency_name
  <> "**: Minimum >= "
  <> version.to_string(bottleneck.minimum_version)
  <> " (forced by: "
  <> string.join(bottleneck.forced_by, ", ")
  <> ")"
}

fn format_what_if_analysis(bottlenecks: List(Bottleneck)) -> String {
  let what_ifs = list.filter_map(bottlenecks, format_what_if_item)

  case what_ifs {
    [] -> ""
    items -> format_what_if_section(items)
  }
}

fn format_what_if_item(bottleneck: Bottleneck) -> Result(String, Nil) {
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

fn format_what_if_section(items: List(String)) -> String {
  [
    "## What-If Analysis",
    "",
    "Potential ways to widen your compatibility:",
    "",
    ..items
  ]
  |> string.join("\n")
}

fn format_matrix_interpretation() -> String {
  [
    "## Interpretation",
    "",
    "- If you want to support older versions of a dependency, you need to also",
    "  support older versions of the packages that force it higher.",
    "- Packages marked with `-` don't have a direct dependency on that column's package.",
    "- Packages marked with `[dev]` are dev-dependencies.",
  ]
  |> string.join("\n")
}
