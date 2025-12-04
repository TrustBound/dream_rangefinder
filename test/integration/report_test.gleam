//// Integration tests for report generation.
////
//// These tests verify that Dream Rangefinder correctly generates
//// markdown reports from analysis results.

import dream_rangefinder
import dream_rangefinder/config
import dream_test/assertions/should.{contain_string, or_fail_with, should}
import dream_test/unit.{describe, it}
import fixtures/hex_fixtures

pub fn report_tests() {
  describe("report generation", [
    describe("format_compatibility", [
      it("produces markdown with Compatibility heading", fn() {
        // Arrange
        let assert Ok(environment) = hex_fixtures.create_test_environment()
        let app_config = config.default()

        let assert Ok(analysis) =
          dream_rangefinder.new("./test-project")
          |> dream_rangefinder.with_config(app_config)
          |> dream_rangefinder.with_http_client(environment.context.http_client)
          |> dream_rangefinder.with_filesystem(environment.filesystem)
          |> dream_rangefinder.with_shell(environment.shell)
          |> dream_rangefinder.with_console(hex_fixtures.silent_console())
          |> dream_rangefinder.run()

        // Act
        let markdown = dream_rangefinder.format_compatibility(analysis)

        // Cleanup
        hex_fixtures.cleanup_test_environment(environment)

        // Assert
        markdown
        |> should()
        |> contain_string("# Compatibility")
        |> or_fail_with("Should include Compatibility heading")
      }),
      it("includes package name in table", fn() {
        // Arrange
        let assert Ok(environment) = hex_fixtures.create_test_environment()
        let app_config = config.default()

        let assert Ok(analysis) =
          dream_rangefinder.new("./test-project")
          |> dream_rangefinder.with_config(app_config)
          |> dream_rangefinder.with_http_client(environment.context.http_client)
          |> dream_rangefinder.with_filesystem(environment.filesystem)
          |> dream_rangefinder.with_shell(environment.shell)
          |> dream_rangefinder.with_console(hex_fixtures.silent_console())
          |> dream_rangefinder.run()

        // Act
        let markdown = dream_rangefinder.format_compatibility(analysis)

        // Cleanup
        hex_fixtures.cleanup_test_environment(environment)

        // Assert
        markdown
        |> should()
        |> contain_string("gleam_stdlib")
        |> or_fail_with("Should include package name")
      }),
    ]),
    describe("format_report", [
      it("produces markdown with Report heading", fn() {
        // Arrange
        let assert Ok(environment) = hex_fixtures.create_test_environment()
        let app_config = config.default()

        let assert Ok(analysis) =
          dream_rangefinder.new("./test-project")
          |> dream_rangefinder.with_config(app_config)
          |> dream_rangefinder.with_http_client(environment.context.http_client)
          |> dream_rangefinder.with_filesystem(environment.filesystem)
          |> dream_rangefinder.with_shell(environment.shell)
          |> dream_rangefinder.with_console(hex_fixtures.silent_console())
          |> dream_rangefinder.run()

        // Act
        let markdown = dream_rangefinder.format_report(analysis, app_config)

        // Cleanup
        hex_fixtures.cleanup_test_environment(environment)

        // Assert
        markdown
        |> should()
        |> contain_string("# Dependency Compatibility Analysis Report")
        |> or_fail_with("Should include Report heading")
      }),
      it("includes Summary section", fn() {
        // Arrange
        let assert Ok(environment) = hex_fixtures.create_test_environment()
        let app_config = config.default()

        let assert Ok(analysis) =
          dream_rangefinder.new("./test-project")
          |> dream_rangefinder.with_config(app_config)
          |> dream_rangefinder.with_http_client(environment.context.http_client)
          |> dream_rangefinder.with_filesystem(environment.filesystem)
          |> dream_rangefinder.with_shell(environment.shell)
          |> dream_rangefinder.with_console(hex_fixtures.silent_console())
          |> dream_rangefinder.run()

        // Act
        let markdown = dream_rangefinder.format_report(analysis, app_config)

        // Cleanup
        hex_fixtures.cleanup_test_environment(environment)

        // Assert
        markdown
        |> should()
        |> contain_string("## Summary")
        |> or_fail_with("Should include Summary section")
      }),
    ]),
    describe("format_matrix", [
      it("produces markdown with Constraint Matrix heading", fn() {
        // Arrange
        let assert Ok(environment) = hex_fixtures.create_test_environment()
        let app_config = config.default()

        let assert Ok(analysis) =
          dream_rangefinder.new("./test-project")
          |> dream_rangefinder.with_config(app_config)
          |> dream_rangefinder.with_http_client(environment.context.http_client)
          |> dream_rangefinder.with_filesystem(environment.filesystem)
          |> dream_rangefinder.with_shell(environment.shell)
          |> dream_rangefinder.with_console(hex_fixtures.silent_console())
          |> dream_rangefinder.run()

        // Act
        let markdown = dream_rangefinder.format_matrix(analysis)

        // Cleanup
        hex_fixtures.cleanup_test_environment(environment)

        // Assert
        markdown
        |> should()
        |> contain_string("# Constraint Matrix Analysis")
        |> or_fail_with("Should include Matrix heading")
      }),
    ]),
  ])
}
