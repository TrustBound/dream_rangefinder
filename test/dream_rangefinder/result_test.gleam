import dream_rangefinder/result.{
  AnalysisResult, AuthenticationError, BackupError, ConfigError, FullRangeFound,
  HexApiError, HexApiFailed, NoRangeFound, PartialRangeFound, RateLimitExceeded,
  RateLimited, ResolutionFailed, RestoreError, Skipped, TestCommandFailed,
  TomlParseError,
}
import dream_rangefinder/version.{Version}
import dream_test/assertions/should.{contain_string, equal, or_fail_with, should}
import dream_test/unit.{describe, it}
import fixtures/result_fixtures
import gleam/list

pub fn tests() {
  describe("result", [
    describe("error_to_string", [
      it("formats ConfigError", fn() {
        // Arrange
        let error = ConfigError(message: "invalid setting")

        // Act
        let formatted = result.error_to_string(error)

        // Assert
        formatted
        |> should()
        |> contain_string("invalid setting")
        |> or_fail_with("Should include error message")
      }),
      it("includes Configuration in ConfigError output", fn() {
        // Arrange
        let error = ConfigError(message: "test")

        // Act
        let formatted = result.error_to_string(error)

        // Assert
        formatted
        |> should()
        |> contain_string("Configuration")
        |> or_fail_with("Should mention configuration")
      }),
      it("formats AuthenticationError with message", fn() {
        // Arrange
        let error = AuthenticationError(message: "invalid key")

        // Act
        let formatted = result.error_to_string(error)

        // Assert
        formatted
        |> should()
        |> contain_string("invalid key")
        |> or_fail_with("Should include error message")
      }),
      it("formats ProjectNotFound with path", fn() {
        // Arrange
        let error = result.ProjectNotFound(path: "/some/path")

        // Act
        let formatted = result.error_to_string(error)

        // Assert
        formatted
        |> should()
        |> contain_string("/some/path")
        |> or_fail_with("Should include path")
      }),
      it("formats TomlParseError with path", fn() {
        // Arrange
        let error = TomlParseError(path: "gleam.toml", message: "syntax error")

        // Act
        let formatted = result.error_to_string(error)

        // Assert
        formatted
        |> should()
        |> contain_string("gleam.toml")
        |> or_fail_with("Should include path")
      }),
      it("formats TomlParseError with message", fn() {
        // Arrange
        let error = TomlParseError(path: "gleam.toml", message: "syntax error")

        // Act
        let formatted = result.error_to_string(error)

        // Assert
        formatted
        |> should()
        |> contain_string("syntax error")
        |> or_fail_with("Should include message")
      }),
      it("formats HexApiError with package name", fn() {
        // Arrange
        let error = HexApiError(package: "gleam_json", message: "timeout")

        // Act
        let formatted = result.error_to_string(error)

        // Assert
        formatted
        |> should()
        |> contain_string("gleam_json")
        |> or_fail_with("Should include package name")
      }),
      it("formats RateLimitExceeded with package name", fn() {
        // Arrange
        let error = RateLimitExceeded(package: "gleam_stdlib")

        // Act
        let formatted = result.error_to_string(error)

        // Assert
        formatted
        |> should()
        |> contain_string("gleam_stdlib")
        |> or_fail_with("Should include package name")
      }),
      it("formats BackupError with message", fn() {
        // Arrange
        let error = BackupError(message: "disk full")

        // Act
        let formatted = result.error_to_string(error)

        // Assert
        formatted
        |> should()
        |> contain_string("disk full")
        |> or_fail_with("Should include message")
      }),
      it("formats RestoreError with message", fn() {
        // Arrange
        let error = RestoreError(message: "file corrupted")

        // Act
        let formatted = result.error_to_string(error)

        // Assert
        formatted
        |> should()
        |> contain_string("file corrupted")
        |> or_fail_with("Should include message")
      }),
    ]),
    describe("status_to_string", [
      it("formats FullRangeFound as Tested", fn() {
        // Arrange
        let status = FullRangeFound

        // Act
        let formatted = result.status_to_string(status)

        // Assert
        formatted
        |> should()
        |> equal("Tested")
        |> or_fail_with("Should be Tested")
      }),
      it("formats PartialRangeFound as Partial", fn() {
        // Arrange
        let status = PartialRangeFound

        // Act
        let formatted = result.status_to_string(status)

        // Assert
        formatted
        |> should()
        |> equal("Partial")
        |> or_fail_with("Should be Partial")
      }),
      it("formats NoRangeFound as Failed", fn() {
        // Arrange
        let status = NoRangeFound

        // Act
        let formatted = result.status_to_string(status)

        // Assert
        formatted
        |> should()
        |> equal("Failed")
        |> or_fail_with("Should be Failed")
      }),
      it("formats Skipped as Skipped", fn() {
        // Arrange
        let status = Skipped

        // Act
        let formatted = result.status_to_string(status)

        // Assert
        formatted
        |> should()
        |> equal("Skipped")
        |> or_fail_with("Should be Skipped")
      }),
    ]),
    describe("test_error_type_to_string", [
      it("formats ResolutionFailed", fn() {
        // Arrange
        let error_type = ResolutionFailed

        // Act
        let formatted = result.test_error_type_to_string(error_type)

        // Assert
        formatted
        |> should()
        |> contain_string("Resolution")
        |> or_fail_with("Should mention resolution")
      }),
      it("formats TestCommandFailed with command", fn() {
        // Arrange
        let error_type = TestCommandFailed(command: "gleam test", exit_code: 1)

        // Act
        let formatted = result.test_error_type_to_string(error_type)

        // Assert
        formatted
        |> should()
        |> contain_string("gleam test")
        |> or_fail_with("Should include command")
      }),
      it("formats TestCommandFailed with exit code", fn() {
        // Arrange
        let error_type = TestCommandFailed(command: "gleam test", exit_code: 42)

        // Act
        let formatted = result.test_error_type_to_string(error_type)

        // Assert
        formatted
        |> should()
        |> contain_string("42")
        |> or_fail_with("Should include exit code")
      }),
      it("formats RateLimited", fn() {
        // Arrange
        let error_type = RateLimited

        // Act
        let formatted = result.test_error_type_to_string(error_type)

        // Assert
        formatted
        |> should()
        |> contain_string("Rate")
        |> or_fail_with("Should mention rate limiting")
      }),
      it("formats HexApiFailed", fn() {
        // Arrange
        let error_type = HexApiFailed

        // Act
        let formatted = result.test_error_type_to_string(error_type)

        // Assert
        formatted
        |> should()
        |> contain_string("Hex")
        |> or_fail_with("Should mention Hex")
      }),
    ]),
    describe("summarize", [
      it("counts total packages", fn() {
        // Arrange
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [
            result_fixtures.package_result("a", FullRangeFound, 5, 2),
            result_fixtures.package_result("b", PartialRangeFound, 3, 1),
            result_fixtures.package_result("c", NoRangeFound, 0, 0),
          ])

        // Act
        let summary = result.summarize(analysis)

        // Assert
        summary.total_packages
        |> should()
        |> equal(3)
        |> or_fail_with("Should count 3 packages")
      }),
      it("counts full range found", fn() {
        // Arrange
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [
            result_fixtures.package_result("a", FullRangeFound, 5, 2),
            result_fixtures.package_result("b", FullRangeFound, 3, 1),
            result_fixtures.package_result("c", NoRangeFound, 0, 0),
          ])

        // Act
        let summary = result.summarize(analysis)

        // Assert
        summary.full_range_found
        |> should()
        |> equal(2)
        |> or_fail_with("Should count 2 full range found")
      }),
      it("counts partial range found", fn() {
        // Arrange
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [
            result_fixtures.package_result("a", PartialRangeFound, 5, 2),
            result_fixtures.package_result("b", FullRangeFound, 3, 1),
          ])

        // Act
        let summary = result.summarize(analysis)

        // Assert
        summary.partial_range_found
        |> should()
        |> equal(1)
        |> or_fail_with("Should count 1 partial range found")
      }),
      it("counts no range found", fn() {
        // Arrange
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [
            result_fixtures.package_result("a", NoRangeFound, 0, 0),
            result_fixtures.package_result("b", NoRangeFound, 0, 0),
          ])

        // Act
        let summary = result.summarize(analysis)

        // Assert
        summary.no_range_found
        |> should()
        |> equal(2)
        |> or_fail_with("Should count 2 no range found")
      }),
      it("counts skipped packages", fn() {
        // Arrange
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [
            result_fixtures.package_result("a", Skipped, 0, 0),
            result_fixtures.package_result("b", FullRangeFound, 5, 2),
          ])

        // Act
        let summary = result.summarize(analysis)

        // Assert
        summary.skipped
        |> should()
        |> equal(1)
        |> or_fail_with("Should count 1 skipped")
      }),
      it("sums total versions tested", fn() {
        // Arrange
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [
            result_fixtures.package_result("a", FullRangeFound, 5, 2),
            result_fixtures.package_result("b", FullRangeFound, 10, 3),
          ])

        // Act
        let summary = result.summarize(analysis)

        // Assert
        summary.total_versions_tested
        |> should()
        |> equal(15)
        |> or_fail_with("Should sum to 15 versions tested")
      }),
      it("sums total versions skipped", fn() {
        // Arrange
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [
            result_fixtures.package_result("a", FullRangeFound, 5, 2),
            result_fixtures.package_result("b", FullRangeFound, 10, 8),
          ])

        // Act
        let summary = result.summarize(analysis)

        // Assert
        summary.total_versions_skipped
        |> should()
        |> equal(10)
        |> or_fail_with("Should sum to 10 versions skipped")
      }),
      it("handles empty packages list", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()

        // Act
        let summary = result.summarize(analysis)

        // Assert
        summary.total_packages
        |> should()
        |> equal(0)
        |> or_fail_with("Should have 0 packages")
      }),
    ]),
    describe("find_quick_wins", [
      it("returns empty list when no packages", fn() {
        // Arrange
        let analysis = result_fixtures.empty_analysis()

        // Act
        let wins = result.find_quick_wins(analysis)

        // Assert
        list.length(wins)
        |> should()
        |> equal(0)
        |> or_fail_with("Should find no quick wins")
      }),
      it("returns empty list when no lowest compatible found", fn() {
        // Arrange
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [
            result_fixtures.package_result("a", NoRangeFound, 0, 0),
          ])

        // Act
        let wins = result.find_quick_wins(analysis)

        // Assert
        list.length(wins)
        |> should()
        |> equal(0)
        |> or_fail_with("Should find no quick wins")
      }),
      it("finds quick win when discovered minimum is lower", fn() {
        // Arrange
        let package_with_win =
          result_fixtures.package_with_lowest_compatible(
            "test_pkg",
            PartialRangeFound,
            ">= 2.0.0",
            Version(1, 0, 0),
          )
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [
            package_with_win,
          ])

        // Act
        let wins = result.find_quick_wins(analysis)

        // Assert
        list.length(wins)
        |> should()
        |> equal(1)
        |> or_fail_with("Should find 1 quick win")
      }),
      it("extracts correct package name in quick win", fn() {
        // Arrange
        let package_with_win =
          result_fixtures.package_with_lowest_compatible(
            "my_package",
            PartialRangeFound,
            ">= 2.0.0",
            Version(1, 0, 0),
          )
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [
            package_with_win,
          ])

        // Act
        let wins = result.find_quick_wins(analysis)
        let assert [win] = wins

        // Assert
        win.package_name
        |> should()
        |> equal("my_package")
        |> or_fail_with("Should have correct package name")
      }),
      it("extracts current minimum version in quick win", fn() {
        // Arrange
        let package_with_win =
          result_fixtures.package_with_lowest_compatible(
            "pkg",
            PartialRangeFound,
            ">= 2.5.0",
            Version(1, 0, 0),
          )
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [
            package_with_win,
          ])

        // Act
        let wins = result.find_quick_wins(analysis)
        let assert [win] = wins

        // Assert
        win.current_minimum
        |> should()
        |> equal(Version(2, 5, 0))
        |> or_fail_with("Should have correct current minimum")
      }),
      it("extracts discovered minimum version in quick win", fn() {
        // Arrange
        let package_with_win =
          result_fixtures.package_with_lowest_compatible(
            "pkg",
            PartialRangeFound,
            ">= 2.0.0",
            Version(1, 3, 5),
          )
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [
            package_with_win,
          ])

        // Act
        let wins = result.find_quick_wins(analysis)
        let assert [win] = wins

        // Assert
        win.discovered_minimum
        |> should()
        |> equal(Version(1, 3, 5))
        |> or_fail_with("Should have correct discovered minimum")
      }),
      it("excludes package when discovered is not lower than current", fn() {
        // Arrange
        let package_no_improvement =
          result_fixtures.package_with_lowest_compatible(
            "pkg",
            PartialRangeFound,
            ">= 1.0.0",
            Version(1, 5, 0),
          )
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [
            package_no_improvement,
          ])

        // Act
        let wins = result.find_quick_wins(analysis)

        // Assert
        list.length(wins)
        |> should()
        |> equal(0)
        |> or_fail_with("Should find no quick wins when discovered is higher")
      }),
      it("sorts quick wins by versions gained descending", fn() {
        // Arrange
        let small_win =
          result_fixtures.package_with_lowest_compatible(
            "small",
            PartialRangeFound,
            ">= 1.1.0",
            Version(1, 0, 0),
          )
        let big_win =
          result_fixtures.package_with_lowest_compatible(
            "big",
            PartialRangeFound,
            ">= 3.0.0",
            Version(1, 0, 0),
          )
        let analysis =
          AnalysisResult(..result_fixtures.empty_analysis(), packages: [
            small_win,
            big_win,
          ])

        // Act
        let wins = result.find_quick_wins(analysis)
        let assert [first, _second] = wins

        // Assert
        first.package_name
        |> should()
        |> equal("big")
        |> or_fail_with("Should sort by versions gained descending")
      }),
    ]),
  ])
}
