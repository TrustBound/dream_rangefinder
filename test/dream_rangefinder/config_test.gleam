import dream_rangefinder/config.{FileReadError, InvalidValue, TomlParseError}
import dream_rangefinder/types
import dream_rangefinder/version.{Version}
import dream_test/assertions/should.{
  be_error, be_ok, contain_string, equal, or_fail_with, should,
}
import dream_test/unit.{describe, it}
import gleam/dict

const fixtures_path = "test/fixtures/config/"

fn filesystem() {
  types.production_filesystem()
}

pub fn tests() {
  describe("config", [
    describe("default", [
      it("returns COMPATIBILITY.md as compatibility_file", fn() {
        // Arrange & Act
        let result = config.default()

        // Assert
        result.compatibility_file
        |> should()
        |> equal("COMPATIBILITY.md")
        |> or_fail_with("Should default to COMPATIBILITY.md")
      }),
      it("returns COMPATIBILITY_REPORT.md as report_file", fn() {
        // Arrange & Act
        let result = config.default()

        // Assert
        result.report_file
        |> should()
        |> equal("COMPATIBILITY_REPORT.md")
        |> or_fail_with("Should default to COMPATIBILITY_REPORT.md")
      }),
      it("returns CONSTRAINT_ANALYSIS.md as matrix_file", fn() {
        // Arrange & Act
        let result = config.default()

        // Assert
        result.matrix_file
        |> should()
        |> equal("CONSTRAINT_ANALYSIS.md")
        |> or_fail_with("Should default to CONSTRAINT_ANALYSIS.md")
      }),
      it("returns false for include_dev_dependencies", fn() {
        // Arrange & Act
        let result = config.default()

        // Assert
        result.include_dev_dependencies
        |> should()
        |> equal(False)
        |> or_fail_with("Should default to False")
      }),
      it("returns empty list for exclude", fn() {
        // Arrange & Act
        let result = config.default()

        // Assert
        result.exclude
        |> should()
        |> equal([])
        |> or_fail_with("Should default to empty list")
      }),
      it("returns gleam test as test_commands", fn() {
        // Arrange & Act
        let result = config.default()

        // Assert
        result.test_commands
        |> should()
        |> equal(["gleam test"])
        |> or_fail_with("Should default to gleam test")
      }),
      it("returns false for resolve_only", fn() {
        // Arrange & Act
        let result = config.default()

        // Assert
        result.resolve_only
        |> should()
        |> equal(False)
        |> or_fail_with("Should default to False")
      }),
      it("returns 650 for rate_limit_delay_ms", fn() {
        // Arrange & Act
        let result = config.default()

        // Assert
        result.rate_limit_delay_ms
        |> should()
        |> equal(650)
        |> or_fail_with("Should default to 650")
      }),
      it("returns 61000 for retry_delay_ms", fn() {
        // Arrange & Act
        let result = config.default()

        // Assert
        result.retry_delay_ms
        |> should()
        |> equal(61_000)
        |> or_fail_with("Should default to 61000")
      }),
      it("returns 3 for max_retries", fn() {
        // Arrange & Act
        let result = config.default()

        // Assert
        result.max_retries
        |> should()
        |> equal(3)
        |> or_fail_with("Should default to 3")
      }),
      it("returns false for strict", fn() {
        // Arrange & Act
        let result = config.default()

        // Assert
        result.strict
        |> should()
        |> equal(False)
        |> or_fail_with("Should default to False")
      }),
      it("returns empty minimum_versions dict", fn() {
        // Arrange & Act
        let result = config.default()

        // Assert
        dict.size(result.minimum_versions)
        |> should()
        |> equal(0)
        |> or_fail_with("Should have empty minimum_versions")
      }),
      it("returns empty maximum_versions dict", fn() {
        // Arrange & Act
        let result = config.default()

        // Assert
        dict.size(result.maximum_versions)
        |> should()
        |> equal(0)
        |> or_fail_with("Should have empty maximum_versions")
      }),
    ]),
    describe("parse_file", [
      it("succeeds for valid full config file", fn() {
        // Arrange
        let path = fixtures_path <> "full.toml"

        // Act
        let result = config.parse_file(path, filesystem())

        // Assert
        result
        |> should()
        |> be_ok()
        |> or_fail_with("Should parse full config file")
      }),
      it("parses compatibility_file from full config", fn() {
        // Arrange
        let path = fixtures_path <> "full.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        parsed.compatibility_file
        |> should()
        |> equal("COMPAT.md")
        |> or_fail_with("Should parse compatibility_file")
      }),
      it("parses report_file from full config", fn() {
        // Arrange
        let path = fixtures_path <> "full.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        parsed.report_file
        |> should()
        |> equal("REPORT.md")
        |> or_fail_with("Should parse report_file")
      }),
      it("parses matrix_file from full config", fn() {
        // Arrange
        let path = fixtures_path <> "full.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        parsed.matrix_file
        |> should()
        |> equal("MATRIX.md")
        |> or_fail_with("Should parse matrix_file")
      }),
      it("parses include_dev_deps from full config", fn() {
        // Arrange
        let path = fixtures_path <> "full.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        parsed.include_dev_dependencies
        |> should()
        |> equal(True)
        |> or_fail_with("Should parse include_dev_deps")
      }),
      it("parses resolve_only from full config", fn() {
        // Arrange
        let path = fixtures_path <> "full.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        parsed.resolve_only
        |> should()
        |> equal(True)
        |> or_fail_with("Should parse resolve_only")
      }),
      it("parses exclude list from full config", fn() {
        // Arrange
        let path = fixtures_path <> "full.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        parsed.exclude
        |> should()
        |> equal(["gleam_otp", "gleam_erlang"])
        |> or_fail_with("Should parse exclude list")
      }),
      it("parses test_commands list from full config", fn() {
        // Arrange
        let path = fixtures_path <> "full.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        parsed.test_commands
        |> should()
        |> equal(["gleam build", "gleam test"])
        |> or_fail_with("Should parse test_commands list")
      }),
      it("parses rate_limit_delay_ms from full config", fn() {
        // Arrange
        let path = fixtures_path <> "full.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        parsed.rate_limit_delay_ms
        |> should()
        |> equal(1000)
        |> or_fail_with("Should parse rate_limit_delay_ms")
      }),
      it("parses retry_delay_ms from full config", fn() {
        // Arrange
        let path = fixtures_path <> "full.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        parsed.retry_delay_ms
        |> should()
        |> equal(30_000)
        |> or_fail_with("Should parse retry_delay_ms")
      }),
      it("parses max_retries from full config", fn() {
        // Arrange
        let path = fixtures_path <> "full.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        parsed.max_retries
        |> should()
        |> equal(5)
        |> or_fail_with("Should parse max_retries")
      }),
      it("parses strict from full config", fn() {
        // Arrange
        let path = fixtures_path <> "full.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        parsed.strict
        |> should()
        |> equal(True)
        |> or_fail_with("Should parse strict")
      }),
      it("parses gleam_stdlib minimum_version", fn() {
        // Arrange
        let path = fixtures_path <> "version_overrides.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        dict.get(parsed.minimum_versions, "gleam_stdlib")
        |> should()
        |> be_ok()
        |> equal(Version(0, 30, 0))
        |> or_fail_with("Should parse gleam_stdlib minimum version")
      }),
      it("parses gleam_json minimum_version", fn() {
        // Arrange
        let path = fixtures_path <> "version_overrides.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        dict.get(parsed.minimum_versions, "gleam_json")
        |> should()
        |> be_ok()
        |> equal(Version(1, 0, 0))
        |> or_fail_with("Should parse gleam_json minimum version")
      }),
      it("parses gleam_http maximum_version", fn() {
        // Arrange
        let path = fixtures_path <> "version_overrides.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        dict.get(parsed.maximum_versions, "gleam_http")
        |> should()
        |> be_ok()
        |> equal(Version(4, 0, 0))
        |> or_fail_with("Should parse gleam_http maximum version")
      }),
      it("uses parsed value from partial config", fn() {
        // Arrange
        let path = fixtures_path <> "partial.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        parsed.compatibility_file
        |> should()
        |> equal("CUSTOM.md")
        |> or_fail_with("Should use parsed value")
      }),
      it("uses default for missing value in partial config", fn() {
        // Arrange
        let path = fixtures_path <> "partial.toml"

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        parsed.report_file
        |> should()
        |> equal("COMPATIBILITY_REPORT.md")
        |> or_fail_with("Should use default for missing value")
      }),
      it("uses default compatibility_file for empty config", fn() {
        // Arrange
        let path = fixtures_path <> "empty.toml"
        let defaults = config.default()

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        parsed.compatibility_file
        |> should()
        |> equal(defaults.compatibility_file)
        |> or_fail_with("Should use default compatibility_file")
      }),
      it("uses default test_commands for empty config", fn() {
        // Arrange
        let path = fixtures_path <> "empty.toml"
        let defaults = config.default()

        // Act
        let assert Ok(parsed) = config.parse_file(path, filesystem())

        // Assert
        parsed.test_commands
        |> should()
        |> equal(defaults.test_commands)
        |> or_fail_with("Should use default test_commands")
      }),
      it("returns error for non-existent file", fn() {
        // Arrange
        let path = fixtures_path <> "nonexistent.toml"

        // Act
        let result = config.parse_file(path, filesystem())

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should return error for missing file")
      }),
      it("returns error for invalid TOML", fn() {
        // Arrange
        let path = fixtures_path <> "invalid.toml"

        // Act
        let result = config.parse_file(path, filesystem())

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should return error for invalid TOML")
      }),
    ]),
    describe("generate_default_toml", [
      it("includes output section", fn() {
        // Arrange & Act
        let result = config.generate_default_toml()

        // Assert
        result
        |> should()
        |> contain_string("[output]")
        |> or_fail_with("Should include output section")
      }),
      it("includes testing section", fn() {
        // Arrange & Act
        let result = config.generate_default_toml()

        // Assert
        result
        |> should()
        |> contain_string("[testing]")
        |> or_fail_with("Should include testing section")
      }),
      it("includes api section", fn() {
        // Arrange & Act
        let result = config.generate_default_toml()

        // Assert
        result
        |> should()
        |> contain_string("[api]")
        |> or_fail_with("Should include api section")
      }),
      it("includes ci section", fn() {
        // Arrange & Act
        let result = config.generate_default_toml()

        // Assert
        result
        |> should()
        |> contain_string("[ci]")
        |> or_fail_with("Should include ci section")
      }),
      it("includes default compatibility_file value", fn() {
        // Arrange & Act
        let result = config.generate_default_toml()

        // Assert
        result
        |> should()
        |> contain_string("COMPATIBILITY.md")
        |> or_fail_with("Should include default compatibility_file")
      }),
      it("includes default test_commands", fn() {
        // Arrange & Act
        let result = config.generate_default_toml()

        // Assert
        result
        |> should()
        |> contain_string("gleam test")
        |> or_fail_with("Should include default test command")
      }),
    ]),
    describe("error_to_string", [
      it("includes file path for FileReadError", fn() {
        // Arrange
        let error = FileReadError(path: "config.toml", message: "not found")

        // Act
        let result = config.error_to_string(error)

        // Assert
        result
        |> should()
        |> contain_string("config.toml")
        |> or_fail_with("Should include file path")
      }),
      it("includes message for FileReadError", fn() {
        // Arrange
        let error = FileReadError(path: "config.toml", message: "not found")

        // Act
        let result = config.error_to_string(error)

        // Assert
        result
        |> should()
        |> contain_string("not found")
        |> or_fail_with("Should include error message")
      }),
      it("mentions TOML for TomlParseError", fn() {
        // Arrange
        let error = TomlParseError(message: "unexpected token")

        // Act
        let result = config.error_to_string(error)

        // Assert
        result
        |> should()
        |> contain_string("TOML")
        |> or_fail_with("Should mention TOML")
      }),
      it("includes message for TomlParseError", fn() {
        // Arrange
        let error = TomlParseError(message: "unexpected token")

        // Act
        let result = config.error_to_string(error)

        // Assert
        result
        |> should()
        |> contain_string("unexpected token")
        |> or_fail_with("Should include error message")
      }),
      it("includes field name for InvalidValue", fn() {
        // Arrange
        let error =
          InvalidValue(field: "rate_limit", message: "must be positive")

        // Act
        let result = config.error_to_string(error)

        // Assert
        result
        |> should()
        |> contain_string("rate_limit")
        |> or_fail_with("Should include field name")
      }),
      it("includes message for InvalidValue", fn() {
        // Arrange
        let error =
          InvalidValue(field: "rate_limit", message: "must be positive")

        // Act
        let result = config.error_to_string(error)

        // Assert
        result
        |> should()
        |> contain_string("must be positive")
        |> or_fail_with("Should include error message")
      }),
    ]),
  ])
}
