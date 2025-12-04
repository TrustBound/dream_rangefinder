import dream_rangefinder/project
import dream_rangefinder/types
import dream_test/assertions/should.{
  be_error, be_false, be_ok, be_true, contain_string, equal, or_fail_with,
  should,
}
import dream_test/unit.{describe, it}
import fixtures/project_fixtures
import gleam/option.{None, Some}

const valid_project_path = "test/fixtures/project/valid_project"

const empty_project_path = "test/fixtures/project/empty_project"

const nonexistent_path = "test/fixtures/project/does_not_exist"

pub fn tests() {
  // Clean temp directory at start of test suite
  project_fixtures.ensure_temp_base_clean()

  // Get production filesystem for tests
  let filesystem = types.production_filesystem()

  describe("project", [
    // Read-only tests can use the shared fixture
    describe("is_valid_project", [
      it("returns true for directory with gleam.toml", fn() {
        // Arrange & Act
        let result = project.is_valid_project(valid_project_path, filesystem)

        // Assert
        result
        |> should()
        |> be_true()
        |> or_fail_with("Should be valid project")
      }),
      it("returns false for directory without gleam.toml", fn() {
        // Arrange & Act
        let result = project.is_valid_project(empty_project_path, filesystem)

        // Assert
        result
        |> should()
        |> be_false()
        |> or_fail_with("Should not be valid project")
      }),
      it("returns false for nonexistent directory", fn() {
        // Arrange & Act
        let result = project.is_valid_project(nonexistent_path, filesystem)

        // Assert
        result
        |> should()
        |> be_false()
        |> or_fail_with("Should not be valid project")
      }),
    ]),
    // Read-only tests can use the shared fixture
    describe("read_gleam_toml", [
      it("succeeds for valid project", fn() {
        // Arrange & Act
        let result = project.read_gleam_toml(valid_project_path, filesystem)

        // Assert
        result
        |> should()
        |> be_ok()
        |> or_fail_with("Should read gleam.toml")
      }),
      it("returns content with project name", fn() {
        // Arrange & Act
        let assert Ok(content) =
          project.read_gleam_toml(valid_project_path, filesystem)

        // Assert
        content
        |> should()
        |> contain_string("test_project")
        |> or_fail_with("Should contain project name")
      }),
      it("returns error for nonexistent project", fn() {
        // Arrange & Act
        let result = project.read_gleam_toml(nonexistent_path, filesystem)

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should return error")
      }),
    ]),
    // Tests that modify files use isolated temp directories
    describe("read_manifest", [
      it("succeeds for project with manifest", fn() {
        // Arrange - create isolated directory
        let temp_path =
          project_fixtures.create_temp_project(project_fixtures.unique_id(
            "read_manifest_success",
          ))

        // Act
        let result = project.read_manifest(temp_path, filesystem)

        // Cleanup
        project_fixtures.cleanup_temp_directory(temp_path)

        // Assert
        result
        |> should()
        |> be_ok()
        |> or_fail_with("Should read manifest.toml")
      }),
      it("returns error for project without manifest", fn() {
        // Arrange & Act
        let result = project.read_manifest(empty_project_path, filesystem)

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should return error")
      }),
    ]),
    describe("create_backup", [
      it("succeeds for valid project", fn() {
        // Arrange
        let temp_path =
          project_fixtures.create_temp_project(project_fixtures.unique_id(
            "create_backup_success",
          ))

        // Act
        let result = project.create_backup(temp_path, filesystem)

        // Cleanup
        project_fixtures.cleanup_temp_directory(temp_path)

        // Assert
        result
        |> should()
        |> be_ok()
        |> or_fail_with("Should create backup")
      }),
      it("stores gleam.toml content in backup", fn() {
        // Arrange
        let temp_path =
          project_fixtures.create_temp_project(project_fixtures.unique_id(
            "create_backup_content",
          ))
        let assert Ok(original) = project.read_gleam_toml(temp_path, filesystem)
        let assert Ok(backup) = project.create_backup(temp_path, filesystem)

        // Cleanup
        project_fixtures.cleanup_temp_directory(temp_path)

        // Assert
        backup.gleam_toml_content
        |> should()
        |> equal(original)
        |> or_fail_with("Should store gleam.toml content")
      }),
      it("stores manifest content when it exists", fn() {
        // Arrange
        let temp_path =
          project_fixtures.create_temp_project(project_fixtures.unique_id(
            "create_backup_manifest",
          ))
        let assert Ok(backup) = project.create_backup(temp_path, filesystem)

        // Determine result
        let has_manifest = case backup.manifest_content {
          Some(_) -> True
          None -> False
        }

        // Cleanup
        project_fixtures.cleanup_temp_directory(temp_path)

        // Assert
        has_manifest
        |> should()
        |> be_true()
        |> or_fail_with("Should have manifest content")
      }),
      it("returns error for nonexistent project", fn() {
        // Arrange & Act
        let result = project.create_backup(nonexistent_path, filesystem)

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should return error")
      }),
    ]),
    describe("has_existing_backup", [
      it("returns false when no backup exists", fn() {
        // Arrange
        let temp_path =
          project_fixtures.create_temp_project(project_fixtures.unique_id(
            "has_backup_false",
          ))

        // Act
        let result = project.has_existing_backup(temp_path, filesystem)

        // Cleanup
        project_fixtures.cleanup_temp_directory(temp_path)

        // Assert
        result
        |> should()
        |> be_false()
        |> or_fail_with("Should have no backup")
      }),
      it("returns true after creating backup", fn() {
        // Arrange
        let temp_path =
          project_fixtures.create_temp_project(project_fixtures.unique_id(
            "has_backup_true",
          ))
        let assert Ok(_backup) = project.create_backup(temp_path, filesystem)

        // Act
        let result = project.has_existing_backup(temp_path, filesystem)

        // Cleanup
        project_fixtures.cleanup_temp_directory(temp_path)

        // Assert
        result
        |> should()
        |> be_true()
        |> or_fail_with("Should have backup")
      }),
    ]),
    describe("cleanup_backup", [
      it("removes backup files", fn() {
        // Arrange
        let temp_path =
          project_fixtures.create_temp_project(project_fixtures.unique_id(
            "cleanup_backup",
          ))
        let assert Ok(_backup) = project.create_backup(temp_path, filesystem)

        // Act
        project.cleanup_backup(temp_path, filesystem)

        // Get result before cleanup
        let has_after = project.has_existing_backup(temp_path, filesystem)

        // Cleanup
        project_fixtures.cleanup_temp_directory(temp_path)

        // Assert
        has_after
        |> should()
        |> be_false()
        |> or_fail_with("Should not have backup after cleanup")
      }),
    ]),
    describe("restore_backup", [
      it("restores gleam.toml content", fn() {
        // Arrange
        let temp_path =
          project_fixtures.create_temp_project(project_fixtures.unique_id(
            "restore_backup",
          ))
        let assert Ok(original) = project.read_gleam_toml(temp_path, filesystem)
        let assert Ok(backup) = project.create_backup(temp_path, filesystem)
        let assert Ok(Nil) =
          project.write_gleam_toml(temp_path, "modified = true", filesystem)

        // Act
        let assert Ok(Nil) =
          project.restore_backup(temp_path, backup, filesystem)
        let assert Ok(restored) = project.read_gleam_toml(temp_path, filesystem)

        // Cleanup
        project_fixtures.cleanup_temp_directory(temp_path)

        // Assert
        restored
        |> should()
        |> equal(original)
        |> or_fail_with("Should restore original content")
      }),
    ]),
    describe("write_gleam_toml", [
      it("writes content to gleam.toml", fn() {
        // Arrange
        let temp_path =
          project_fixtures.create_temp_project(project_fixtures.unique_id(
            "write_gleam_toml",
          ))
        let test_content = "name = \"modified\"\nversion = \"0.0.1\""
        let assert Ok(Nil) =
          project.write_gleam_toml(temp_path, test_content, filesystem)

        // Act
        let assert Ok(read_back) =
          project.read_gleam_toml(temp_path, filesystem)

        // Cleanup
        project_fixtures.cleanup_temp_directory(temp_path)

        // Assert
        read_back
        |> should()
        |> equal(test_content)
        |> or_fail_with("Should write content")
      }),
      it("returns error for nonexistent directory", fn() {
        // Arrange & Act
        let result =
          project.write_gleam_toml(nonexistent_path, "content", filesystem)

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should return error")
      }),
    ]),
    describe("delete_manifest", [
      it("makes manifest unreadable", fn() {
        // Arrange
        let temp_path =
          project_fixtures.create_temp_project(project_fixtures.unique_id(
            "delete_manifest",
          ))

        // Act
        project.delete_manifest(temp_path, filesystem)
        let result = project.read_manifest(temp_path, filesystem)

        // Cleanup
        project_fixtures.cleanup_temp_directory(temp_path)

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should not find manifest after delete")
      }),
    ]),
  ])
}
