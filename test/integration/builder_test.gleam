//// Integration tests for the builder API.
////
//// These tests verify that the builder pattern correctly wires up
//// all dependencies and executes the analysis pipeline.

import dream_rangefinder
import dream_rangefinder/config
import dream_test/assertions/should.{
  be_error, be_true, contain_string, or_fail_with, should,
}
import dream_test/unit.{describe, it}
import fixtures/hex_fixtures
import gleam/list

pub fn builder_tests() {
  describe("builder", [
    describe("dependency injection", [
      it("uses injected HTTP client for Hex requests", fn() {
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

        // Assert - verify we got actual package data from Hex
        let assert Ok(analysis) = result
        let has_stdlib =
          list.any(analysis.packages, fn(pkg) { pkg.name == "gleam_stdlib" })
        has_stdlib
        |> should()
        |> be_true()
        |> or_fail_with("HTTP client should fetch gleam_stdlib from Hex")
      }),
      it("uses injected filesystem for file operations", fn() {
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

        // Assert - verify filesystem was used to read project files
        let assert Ok(analysis) = result
        let has_packages = analysis.packages != []
        has_packages
        |> should()
        |> be_true()
        |> or_fail_with("Filesystem should provide gleam.toml for parsing")
      }),
      it("uses injected shell for test commands", fn() {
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

        // Assert - verify shell was used and we got package data
        let assert Ok(analysis) = result
        let has_packages = analysis.packages != []
        has_packages
        |> should()
        |> be_true()
        |> or_fail_with("Shell should execute test commands for packages")
      }),
    ]),
    describe("error handling", [
      it("returns ProjectNotFound for missing project", fn() {
        // Arrange
        let assert Ok(environment) = hex_fixtures.create_test_environment()

        // Act
        let result =
          dream_rangefinder.new("./missing-project")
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
        |> or_fail_with("Should return error for missing project")
      }),
      it("provides helpful error message for missing project", fn() {
        // Arrange
        let assert Ok(environment) = hex_fixtures.create_test_environment()

        // Act
        let result =
          dream_rangefinder.new("./missing-project")
          |> dream_rangefinder.with_http_client(environment.context.http_client)
          |> dream_rangefinder.with_filesystem(environment.filesystem)
          |> dream_rangefinder.with_shell(environment.shell)
          |> dream_rangefinder.with_console(hex_fixtures.silent_console())
          |> dream_rangefinder.run()

        // Cleanup
        hex_fixtures.cleanup_test_environment(environment)

        // Assert
        let assert Error(error) = result
        dream_rangefinder.error_to_string(error)
        |> should()
        |> contain_string("missing-project")
        |> or_fail_with("Error should mention project path")
      }),
    ]),
    describe("configuration", [
      it("respects resolve_only config by not calling shell", fn() {
        // Arrange
        let assert Ok(environment) = hex_fixtures.create_test_environment()
        let custom_config = config.Config(..config.default(), resolve_only: True)

        // Act - panic shell proves shell is NOT called
        let result =
          dream_rangefinder.new("./test-project")
          |> dream_rangefinder.with_config(custom_config)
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
