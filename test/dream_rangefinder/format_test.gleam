import dream_rangefinder/config
import dream_rangefinder/format
import dream_rangefinder/result.{
  AnalysisResult, CombinationPassed, CombinationSkipped, FullRangeFound,
  NoRangeFound, PartialRangeFound,
}
import dream_rangefinder/version.{Version}
import dream_test/assertions/should.{contain_string, or_fail_with, should}
import dream_test/unit.{describe, it}
import fixtures/constraint_matrix_fixtures
import fixtures/result_fixtures
import gleam/dict
import gleam/option.{Some}
import gleam/set

pub fn tests() {
  describe("format", [
    describe("compatibility_markdown", [
      it("includes Compatibility heading", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()

        // Act
        let markdown = format.compatibility_markdown(analysis)

        // Assert
        markdown
        |> should()
        |> contain_string("# Compatibility")
        |> or_fail_with("Should include heading")
      }),
      it("includes Package column header", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()

        // Act
        let markdown = format.compatibility_markdown(analysis)

        // Assert
        markdown
        |> should()
        |> contain_string("Package")
        |> or_fail_with("Should include Package header")
      }),
      it("includes Minimum column header", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()

        // Act
        let markdown = format.compatibility_markdown(analysis)

        // Assert
        markdown
        |> should()
        |> contain_string("Minimum")
        |> or_fail_with("Should include Minimum header")
      }),
      it("includes Maximum column header", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()

        // Act
        let markdown = format.compatibility_markdown(analysis)

        // Assert
        markdown
        |> should()
        |> contain_string("Maximum")
        |> or_fail_with("Should include Maximum header")
      }),
      it("includes Status column header", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()

        // Act
        let markdown = format.compatibility_markdown(analysis)

        // Assert
        markdown
        |> should()
        |> contain_string("Status")
        |> or_fail_with("Should include Status header")
      }),
      it("includes test command info", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()

        // Act
        let markdown = format.compatibility_markdown(analysis)

        // Assert
        markdown
        |> should()
        |> contain_string("gleam test")
        |> or_fail_with("Should include test command")
      }),
      it("includes Last tested date", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()

        // Act
        let markdown = format.compatibility_markdown(analysis)

        // Assert
        markdown
        |> should()
        |> contain_string("Last tested:")
        |> or_fail_with("Should include last tested")
      }),
      it("includes package name in table", fn() {
        // Arrange
        let package =
          result_fixtures.package_with_range(
            "my_test_package",
            FullRangeFound,
            Version(1, 0, 0),
            Version(2, 0, 0),
          )
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [package])

        // Act
        let markdown = format.compatibility_markdown(analysis)

        // Assert
        markdown
        |> should()
        |> contain_string("my_test_package")
        |> or_fail_with("Should include package name")
      }),
      it("includes minimum version in table", fn() {
        // Arrange
        let package =
          result_fixtures.package_with_lowest_compatible(
            "pkg",
            PartialRangeFound,
            ">= 1.0.0",
            Version(1, 2, 3),
          )
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [package])

        // Act
        let markdown = format.compatibility_markdown(analysis)

        // Assert
        markdown
        |> should()
        |> contain_string("1.2.3")
        |> or_fail_with("Should include minimum version")
      }),
      it("shows N/A when no compatible version found", fn() {
        // Arrange
        let analysis =
          AnalysisResult(
            ..result_fixtures.empty_analysis(),
            packages: [result_fixtures.package_result("pkg", NoRangeFound, 0, 0)],
          )

        // Act
        let markdown = format.compatibility_markdown(analysis)

        // Assert
        markdown
        |> should()
        |> contain_string("N/A")
        |> or_fail_with("Should show N/A for missing version")
      }),
    ]),
    describe("report_markdown", [
      it("includes Report heading", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()
        let app_config = config.default()

        // Act
        let markdown = format.report_markdown(analysis, app_config)

        // Assert
        markdown
        |> should()
        |> contain_string("Compatibility Analysis Report")
        |> or_fail_with("Should include report heading")
      }),
      it("includes Summary section", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()
        let app_config = config.default()

        // Act
        let markdown = format.report_markdown(analysis, app_config)

        // Assert
        markdown
        |> should()
        |> contain_string("## Summary")
        |> or_fail_with("Should include Summary section")
      }),
      it("includes Test Configuration section", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()
        let app_config = config.default()

        // Act
        let markdown = format.report_markdown(analysis, app_config)

        // Assert
        markdown
        |> should()
        |> contain_string("## Test Configuration")
        |> or_fail_with("Should include Test Configuration section")
      }),
      it("includes Combination Test section", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()
        let app_config = config.default()

        // Act
        let markdown = format.report_markdown(analysis, app_config)

        // Assert
        markdown
        |> should()
        |> contain_string("Combination Test Result")
        |> or_fail_with("Should include Combination Test section")
      }),
      it("includes Quick Wins section", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()
        let app_config = config.default()

        // Act
        let markdown = format.report_markdown(analysis, app_config)

        // Assert
        markdown
        |> should()
        |> contain_string("## Quick Wins")
        |> or_fail_with("Should include Quick Wins section")
      }),
      it("includes Recommended gleam.toml section", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()
        let app_config = config.default()

        // Act
        let markdown = format.report_markdown(analysis, app_config)

        // Assert
        markdown
        |> should()
        |> contain_string("## Recommended gleam.toml")
        |> or_fail_with("Should include Recommended gleam.toml section")
      }),
      it("includes Full Compatibility Table section", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()
        let app_config = config.default()

        // Act
        let markdown = format.report_markdown(analysis, app_config)

        // Assert
        markdown
        |> should()
        |> contain_string("## Full Compatibility Table")
        |> or_fail_with("Should include Full Compatibility Table section")
      }),
      it("includes Methodology section", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()
        let app_config = config.default()

        // Act
        let markdown = format.report_markdown(analysis, app_config)

        // Assert
        markdown
        |> should()
        |> contain_string("## Methodology")
        |> or_fail_with("Should include Methodology section")
      }),
      it("shows PASSED when combination test passes", fn() {
        // Arrange
        let analysis =
          AnalysisResult(
            ..result_fixtures.empty_analysis(),
            combination_test: CombinationPassed(dict.new()),
          )
        let app_config = config.default()

        // Act
        let markdown = format.report_markdown(analysis, app_config)

        // Assert
        markdown
        |> should()
        |> contain_string("PASSED")
        |> or_fail_with("Should show PASSED")
      }),
      it("shows SKIPPED when combination test skipped", fn() {
        // Arrange
        let analysis =
          AnalysisResult(
            ..result_fixtures.empty_analysis(),
            combination_test: CombinationSkipped("test skipped reason"),
          )
        let app_config = config.default()

        // Act
        let markdown = format.report_markdown(analysis, app_config)

        // Assert
        markdown
        |> should()
        |> contain_string("SKIPPED")
        |> or_fail_with("Should show SKIPPED")
      }),
      it("includes project path", fn() {
        // Arrange
        let analysis =
          AnalysisResult(
            ..result_fixtures.empty_analysis(),
            project_path: "/custom/project/path",
          )
        let app_config = config.default()

        // Act
        let markdown = format.report_markdown(analysis, app_config)

        // Assert
        markdown
        |> should()
        |> contain_string("/custom/project/path")
        |> or_fail_with("Should include project path")
      }),
    ]),
    describe("matrix_markdown", [
      it("includes Constraint Matrix Analysis heading", fn() {
        // Arrange
        let matrix = constraint_matrix_fixtures.empty_matrix()
        let dev_dependencies = set.new()

        // Act
        let markdown = format.matrix_markdown(matrix, dev_dependencies)

        // Assert
        markdown
        |> should()
        |> contain_string("# Constraint Matrix Analysis")
        |> or_fail_with("Should include heading")
      }),
      it("includes Bottleneck Analysis section", fn() {
        // Arrange
        let matrix = constraint_matrix_fixtures.empty_matrix()
        let dev_dependencies = set.new()

        // Act
        let markdown = format.matrix_markdown(matrix, dev_dependencies)

        // Assert
        markdown
        |> should()
        |> contain_string("## Bottleneck Analysis")
        |> or_fail_with("Should include Bottleneck Analysis section")
      }),
      it("includes Interpretation section", fn() {
        // Arrange
        let matrix = constraint_matrix_fixtures.empty_matrix()
        let dev_dependencies = set.new()

        // Act
        let markdown = format.matrix_markdown(matrix, dev_dependencies)

        // Assert
        markdown
        |> should()
        |> contain_string("## Interpretation")
        |> or_fail_with("Should include Interpretation section")
      }),
      it("shows no shared dependencies message when empty", fn() {
        // Arrange
        let matrix = constraint_matrix_fixtures.empty_matrix()
        let dev_dependencies = set.new()

        // Act
        let markdown = format.matrix_markdown(matrix, dev_dependencies)

        // Assert
        markdown
        |> should()
        |> contain_string("No shared dependencies")
        |> or_fail_with("Should show no shared dependencies message")
      }),
      it("includes bottleneck dependency name", fn() {
        // Arrange
        let bottleneck =
          constraint_matrix_fixtures.bottleneck(
            "gleam_stdlib",
            Version(0, 34, 0),
            ["my_lib"],
          )
        let matrix =
          constraint_matrix_fixtures.matrix_with_bottlenecks([bottleneck])
        let dev_dependencies = set.new()

        // Act
        let markdown = format.matrix_markdown(matrix, dev_dependencies)

        // Assert
        markdown
        |> should()
        |> contain_string("gleam_stdlib")
        |> or_fail_with("Should include bottleneck dependency name")
      }),
      it("includes bottleneck minimum version", fn() {
        // Arrange
        let bottleneck =
          constraint_matrix_fixtures.bottleneck(
            "gleam_stdlib",
            Version(0, 34, 0),
            ["my_lib"],
          )
        let matrix =
          constraint_matrix_fixtures.matrix_with_bottlenecks([bottleneck])
        let dev_dependencies = set.new()

        // Act
        let markdown = format.matrix_markdown(matrix, dev_dependencies)

        // Assert
        markdown
        |> should()
        |> contain_string("0.34.0")
        |> or_fail_with("Should include bottleneck minimum version")
      }),
      it("includes forced by package name", fn() {
        // Arrange
        let bottleneck =
          constraint_matrix_fixtures.bottleneck(
            "dep",
            Version(1, 0, 0),
            ["forcing_package"],
          )
        let matrix =
          constraint_matrix_fixtures.matrix_with_bottlenecks([bottleneck])
        let dev_dependencies = set.new()

        // Act
        let markdown = format.matrix_markdown(matrix, dev_dependencies)

        // Assert
        markdown
        |> should()
        |> contain_string("forcing_package")
        |> or_fail_with("Should include forced by package name")
      }),
      it("includes What-If section when available", fn() {
        // Arrange
        let bottleneck =
          constraint_matrix_fixtures.bottleneck_with_what_if(
            "dep",
            Version(2, 0, 0),
            ["pkg"],
            Some(Version(1, 0, 0)),
            ["dev_pkg"],
          )
        let matrix =
          constraint_matrix_fixtures.matrix_with_bottlenecks([bottleneck])
        let dev_dependencies = set.new()

        // Act
        let markdown = format.matrix_markdown(matrix, dev_dependencies)

        // Assert
        markdown
        |> should()
        |> contain_string("What-If Analysis")
        |> or_fail_with("Should include What-If section")
      }),
    ]),
  ])
}
