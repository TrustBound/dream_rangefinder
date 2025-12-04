//// Integration tests for the full analysis pipeline.
////
//// These tests verify that Dream Rangefinder correctly analyzes projects
//// end-to-end, from parsing gleam.toml to producing analysis results.
////
//// ## Running Tests
////
//// Normal mode (playback or passthrough):
//// ```bash
//// gleam test
//// ```
////
//// Record mode (update fixtures):
//// ```bash
//// RECORD_MODE=true HEX_API_KEY=your_key gleam test
//// ```

import dream_rangefinder
import dream_rangefinder/config
import dream_test/assertions/should.{be_error, be_ok, be_true, or_fail_with, should}
import dream_test/unit.{describe, it}
import fixtures/hex_fixtures
import gleam/list

pub fn analysis_tests() {
  describe("analysis", [
    describe("run with valid project", [
      it("returns Ok result for project with dependencies", fn() {
        // Arrange
        let assert Ok(environment) = hex_fixtures.create_test_environment()

        // Act
        let result =
          dream_rangefinder.new("./test-project")
          |> dream_rangefinder.with_http_client(environment.context.http_client)
          |> dream_rangefinder.with_filesystem(environment.filesystem)
          |> dream_rangefinder.with_shell(environment.shell)
          |> dream_rangefinder.with_console(hex_fixtures.silent_console())
          |> dream_rangefinder.run()

        // Cleanup
        hex_fixtures.cleanup_test_environment(environment)

        // Assert
        result
        |> should()
        |> be_ok()
        |> or_fail_with("Analysis should succeed for valid project")
      }),
      it("returns packages in result", fn() {
        // Arrange
        let assert Ok(environment) = hex_fixtures.create_test_environment()

        // Act
        let result =
          dream_rangefinder.new("./test-project")
          |> dream_rangefinder.with_http_client(environment.context.http_client)
          |> dream_rangefinder.with_filesystem(environment.filesystem)
          |> dream_rangefinder.with_shell(environment.shell)
          |> dream_rangefinder.with_console(hex_fixtures.silent_console())
          |> dream_rangefinder.run()

        // Cleanup
        hex_fixtures.cleanup_test_environment(environment)

        // Assert
        let assert Ok(analysis) = result
        let has_packages = analysis.packages != []
        has_packages
        |> should()
        |> be_true()
        |> or_fail_with("Result should contain packages")
      }),
      it("includes gleam_stdlib in analyzed packages", fn() {
        // Arrange
        let assert Ok(environment) = hex_fixtures.create_test_environment()

        // Act
        let result =
          dream_rangefinder.new("./test-project")
          |> dream_rangefinder.with_http_client(environment.context.http_client)
          |> dream_rangefinder.with_filesystem(environment.filesystem)
          |> dream_rangefinder.with_shell(environment.shell)
          |> dream_rangefinder.with_console(hex_fixtures.silent_console())
          |> dream_rangefinder.run()

        // Cleanup
        hex_fixtures.cleanup_test_environment(environment)

        // Assert
        let assert Ok(analysis) = result
        let has_stdlib =
          list.any(analysis.packages, fn(pkg) { pkg.name == "gleam_stdlib" })
        has_stdlib
        |> should()
        |> be_true()
        |> or_fail_with("Result should include gleam_stdlib")
      }),
    ]),
    describe("run with invalid project", [
      it("returns error for nonexistent project", fn() {
        // Arrange
        let assert Ok(environment) = hex_fixtures.create_test_environment()

        // Act
        let result =
          dream_rangefinder.new("./nonexistent-project")
          |> dream_rangefinder.with_http_client(environment.context.http_client)
          |> dream_rangefinder.with_filesystem(environment.filesystem)
          |> dream_rangefinder.with_shell(environment.shell)
          |> dream_rangefinder.with_console(hex_fixtures.silent_console())
          |> dream_rangefinder.run()

        // Cleanup
        hex_fixtures.cleanup_test_environment(environment)

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should return error for nonexistent project")
      }),
    ]),
    describe("run with resolve_only config", [
      it("skips test execution when resolve_only is true", fn() {
        // Arrange
        let assert Ok(environment) = hex_fixtures.create_test_environment()
        let app_config = config.Config(..config.default(), resolve_only: True)

        // Act - use panic shell to verify tests aren't run
        let result =
          dream_rangefinder.new("./test-project")
          |> dream_rangefinder.with_config(app_config)
          |> dream_rangefinder.with_http_client(environment.context.http_client)
          |> dream_rangefinder.with_filesystem(environment.filesystem)
          |> dream_rangefinder.with_shell(hex_fixtures.mock_panic_shell())
          |> dream_rangefinder.with_console(hex_fixtures.silent_console())
          |> dream_rangefinder.run()

        // Cleanup
        hex_fixtures.cleanup_test_environment(environment)

        // Assert - if we got here, shell wasn't called
        let assert Ok(analysis) = result
        let has_packages = analysis.packages != []
        has_packages
        |> should()
        |> be_true()
        |> or_fail_with("resolve_only should still return packages")
      }),
    ]),
  ])
}
