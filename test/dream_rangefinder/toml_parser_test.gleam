import dream_rangefinder/toml_parser.{
  GitDependency, HexDependency, PathDependency,
}
import dream_rangefinder/types
import dream_test/assertions/should.{
  be_error, be_false, be_none, be_ok, be_some, be_true, equal, or_fail_with,
  should,
}
import dream_test/unit.{describe, it}

const fixtures_path = "test/fixtures/toml/"

fn filesystem() {
  types.production_filesystem()
}

pub fn tests() {
  describe("toml_parser", [
    describe("parse_file", [
      it("succeeds for simple gleam.toml", fn() {
        // Arrange
        let path = fixtures_path <> "simple.toml"

        // Act
        let result = toml_parser.parse_file(path, filesystem())

        // Assert
        result
        |> should()
        |> be_ok()
        |> or_fail_with("Should parse simple gleam.toml")
      }),
      it("parses hex dependencies from simple.toml", fn() {
        // Arrange
        let path = fixtures_path <> "simple.toml"

        // Act
        let assert Ok(parsed) = toml_parser.parse_file(path, filesystem())

        // Assert
        parsed.dependencies
        |> should()
        |> equal([
          HexDependency("gleam_json", ">= 1.0.0"),
          HexDependency("gleam_stdlib", ">= 0.34.0"),
        ])
        |> or_fail_with("Should have correct dependencies")
      }),
      it("parses dev-dependencies section", fn() {
        // Arrange
        let path = fixtures_path <> "with_dev_deps.toml"

        // Act
        let assert Ok(parsed) = toml_parser.parse_file(path, filesystem())

        // Assert
        parsed.dev_dependencies
        |> should()
        |> equal([HexDependency("gleeunit", ">= 1.0.0")])
        |> or_fail_with("Should have correct dev dependencies")
      }),
      it("parses git dependencies", fn() {
        // Arrange
        let path = fixtures_path <> "git_dependency.toml"

        // Act
        let assert Ok(parsed) = toml_parser.parse_file(path, filesystem())

        // Assert
        parsed.dependencies
        |> should()
        |> equal([
          GitDependency("my_lib", "https://github.com/example/my_lib.git"),
        ])
        |> or_fail_with("Should parse git dependency")
      }),
      it("parses path dependencies", fn() {
        // Arrange
        let path = fixtures_path <> "path_dependency.toml"

        // Act
        let assert Ok(parsed) = toml_parser.parse_file(path, filesystem())

        // Assert
        parsed.dependencies
        |> should()
        |> equal([PathDependency("local_lib", "../local_lib")])
        |> or_fail_with("Should parse path dependency")
      }),
      it("parses table format hex dependency with version key", fn() {
        // Arrange
        let path = fixtures_path <> "table_hex.toml"

        // Act
        let assert Ok(parsed) = toml_parser.parse_file(path, filesystem())

        // Assert
        parsed.dependencies
        |> should()
        |> equal([HexDependency("gleam_http", ">= 3.0.0")])
        |> or_fail_with("Should parse table format hex dependency")
      }),
      it("parses mixed dependency types", fn() {
        // Arrange
        let path = fixtures_path <> "mixed_deps.toml"

        // Act
        let assert Ok(parsed) = toml_parser.parse_file(path, filesystem())

        // Assert
        let dep_count = case parsed.dependencies {
          [_, _, _, _] -> 4
          _ -> 0
        }
        dep_count
        |> should()
        |> equal(4)
        |> or_fail_with("Should have 4 dependencies")
      }),
      it("handles empty dependencies section", fn() {
        // Arrange
        let path = fixtures_path <> "empty_deps.toml"

        // Act
        let assert Ok(parsed) = toml_parser.parse_file(path, filesystem())

        // Assert
        parsed.dependencies
        |> should()
        |> equal([])
        |> or_fail_with("Should have empty dependencies list")
      }),
      it("handles missing dependencies section", fn() {
        // Arrange
        let path = fixtures_path <> "no_deps.toml"

        // Act
        let assert Ok(parsed) = toml_parser.parse_file(path, filesystem())

        // Assert
        parsed.dependencies
        |> should()
        |> equal([])
        |> or_fail_with("Should have empty list when no dependencies section")
      }),
      it("preserves raw content", fn() {
        // Arrange
        let path = fixtures_path <> "no_deps.toml"

        // Act
        let assert Ok(parsed) = toml_parser.parse_file(path, filesystem())

        // Assert
        let has_content = case parsed.raw_content {
          "" -> False
          _ -> True
        }
        has_content
        |> should()
        |> be_true()
        |> or_fail_with("Should preserve raw content")
      }),
      it("returns error for non-existent file", fn() {
        // Arrange
        let path = fixtures_path <> "nonexistent_file_12345.toml"

        // Act
        let result = toml_parser.parse_file(path, filesystem())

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
        let result = toml_parser.parse_file(path, filesystem())

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should return error for invalid TOML")
      }),
    ]),
    describe("filter_hex_dependencies", [
      it("keeps only hex dependencies", fn() {
        // Arrange
        let dependencies = [
          HexDependency("hex_one", ">= 1.0.0"),
          GitDependency("git_dep", "https://example.com"),
          HexDependency("hex_two", ">= 2.0.0"),
          PathDependency("path_dep", "../local"),
        ]

        // Act
        let result = toml_parser.filter_hex_dependencies(dependencies)

        // Assert
        result
        |> should()
        |> equal([
          HexDependency("hex_one", ">= 1.0.0"),
          HexDependency("hex_two", ">= 2.0.0"),
        ])
        |> or_fail_with("Should filter to only hex dependencies")
      }),
      it("returns empty list when no hex dependencies", fn() {
        // Arrange
        let dependencies = [
          GitDependency("git_dep", "https://example.com"),
          PathDependency("path_dep", "../local"),
        ]

        // Act
        let result = toml_parser.filter_hex_dependencies(dependencies)

        // Assert
        result
        |> should()
        |> equal([])
        |> or_fail_with("Should return empty list")
      }),
      it("handles empty input list", fn() {
        // Arrange
        let dependencies = []

        // Act
        let result = toml_parser.filter_hex_dependencies(dependencies)

        // Assert
        result
        |> should()
        |> equal([])
        |> or_fail_with("Should handle empty input")
      }),
      it("preserves all when only hex dependencies", fn() {
        // Arrange
        let dependencies = [
          HexDependency("one", ">= 1.0.0"),
          HexDependency("two", ">= 2.0.0"),
        ]

        // Act
        let result = toml_parser.filter_hex_dependencies(dependencies)

        // Assert
        result
        |> should()
        |> equal(dependencies)
        |> or_fail_with("Should preserve all hex dependencies")
      }),
    ]),
    describe("get_name", [
      it("gets name from HexDependency", fn() {
        // Arrange
        let dependency = HexDependency("gleam_stdlib", ">= 1.0.0")

        // Act
        let result = toml_parser.get_name(dependency)

        // Assert
        result
        |> should()
        |> equal("gleam_stdlib")
        |> or_fail_with("Should get name from hex dependency")
      }),
      it("gets name from GitDependency", fn() {
        // Arrange
        let dependency = GitDependency("my_git_lib", "https://example.com")

        // Act
        let result = toml_parser.get_name(dependency)

        // Assert
        result
        |> should()
        |> equal("my_git_lib")
        |> or_fail_with("Should get name from git dependency")
      }),
      it("gets name from PathDependency", fn() {
        // Arrange
        let dependency = PathDependency("local_lib", "../path")

        // Act
        let result = toml_parser.get_name(dependency)

        // Assert
        result
        |> should()
        |> equal("local_lib")
        |> or_fail_with("Should get name from path dependency")
      }),
    ]),
    describe("get_constraint", [
      it("returns Some constraint for HexDependency", fn() {
        // Arrange
        let dependency = HexDependency("gleam_stdlib", ">= 1.0.0")

        // Act
        let result = toml_parser.get_constraint(dependency)

        // Assert
        result
        |> should()
        |> be_some()
        |> equal(">= 1.0.0")
        |> or_fail_with("Should return constraint for hex dependency")
      }),
      it("returns None for GitDependency", fn() {
        // Arrange
        let dependency = GitDependency("my_lib", "https://example.com")

        // Act
        let result = toml_parser.get_constraint(dependency)

        // Assert
        result
        |> should()
        |> be_none()
        |> or_fail_with("Should return None for git dependency")
      }),
      it("returns None for PathDependency", fn() {
        // Arrange
        let dependency = PathDependency("local_lib", "../path")

        // Act
        let result = toml_parser.get_constraint(dependency)

        // Assert
        result
        |> should()
        |> be_none()
        |> or_fail_with("Should return None for path dependency")
      }),
    ]),
    describe("is_hex_dependency", [
      it("returns true for HexDependency", fn() {
        // Arrange
        let dependency = HexDependency("gleam_stdlib", ">= 1.0.0")

        // Act
        let result = toml_parser.is_hex_dependency(dependency)

        // Assert
        result
        |> should()
        |> be_true()
        |> or_fail_with("Should return true for hex dependency")
      }),
      it("returns false for GitDependency", fn() {
        // Arrange
        let dependency = GitDependency("my_lib", "https://example.com")

        // Act
        let result = toml_parser.is_hex_dependency(dependency)

        // Assert
        result
        |> should()
        |> be_false()
        |> or_fail_with("Should return false for git dependency")
      }),
      it("returns false for PathDependency", fn() {
        // Arrange
        let dependency = PathDependency("local_lib", "../path")

        // Act
        let result = toml_parser.is_hex_dependency(dependency)

        // Assert
        result
        |> should()
        |> be_false()
        |> or_fail_with("Should return false for path dependency")
      }),
    ]),
  ])
}
