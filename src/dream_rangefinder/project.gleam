//// Project file management for dream_rangefinder.
////
//// This module handles backup and restore of project files during analysis.
//// The tool modifies `gleam.toml` and deletes `manifest.toml` during testing,
//// so we need to backup these files before starting and restore them after.
////
//// ## Safety
////
//// If the analysis is interrupted (Ctrl+C), the project files could be left
//// in a corrupted state. This module provides backup/restore functions to
//// ensure the project can be restored to its original state.
////
//// ## Example
////
//// ```gleam
//// import dream_rangefinder/project
////
//// // Before analysis
//// case project.create_backup("./my-project") {
////   Ok(backup) -> {
////     // Run analysis...
////     
////     // After analysis (success or failure)
////     project.restore_backup("./my-project", backup)
////     project.cleanup_backup("./my-project")
////   }
////   Error(message) -> io.println("Backup failed: " <> message)
//// }
//// ```

import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import simplifile

/// Backup of project files.
///
/// Stores the original content of `gleam.toml` and `manifest.toml`
/// so they can be restored after analysis.
pub type ProjectBackup {
  ProjectBackup(
    /// Original content of gleam.toml.
    gleam_toml_content: String,
    /// Original content of manifest.toml (None if it didn't exist).
    manifest_content: Option(String),
  )
}

/// Suffix for backup files.
const backup_suffix = ".dream_rangefinder_backup"

/// Create backups of project files before modification.
///
/// Backs up `gleam.toml` (required) and `manifest.toml` (if it exists).
/// Returns error if `gleam.toml` cannot be read.
///
/// ## Example
///
/// ```gleam
/// case project.create_backup("./my-project") {
///   Ok(backup) -> {
///     // Safe to modify project files
///     // ...
///     project.restore_backup("./my-project", backup)
///   }
///   Error(message) -> {
///     io.println("Cannot backup: " <> message)
///   }
/// }
/// ```
pub fn create_backup(project_path: String) -> Result(ProjectBackup, String) {
  let gleam_toml_path = project_path <> "/gleam.toml"
  let manifest_path = project_path <> "/manifest.toml"

  // Read gleam.toml (required)
  use gleam_toml_content <- result.try(
    simplifile.read(gleam_toml_path)
    |> result.map_error(format_file_error(gleam_toml_path, _)),
  )

  // Write gleam.toml backup file
  let gleam_backup_path = gleam_toml_path <> backup_suffix
  use _ <- result.try(
    simplifile.write(gleam_backup_path, gleam_toml_content)
    |> result.map_error(format_file_error(gleam_backup_path, _)),
  )

  // Read manifest.toml (optional - may not exist)
  let manifest_content = case simplifile.read(manifest_path) {
    Ok(content) -> {
      // Write manifest backup file
      let manifest_backup_path = manifest_path <> backup_suffix
      case simplifile.write(manifest_backup_path, content) {
        Ok(_) -> Some(content)
        Error(_) -> Some(content)
        // Still keep content even if backup file fails
      }
      Some(content)
    }
    Error(_) -> None
  }

  Ok(ProjectBackup(
    gleam_toml_content: gleam_toml_content,
    manifest_content: manifest_content,
  ))
}

/// Restore project files from backup.
///
/// Restores `gleam.toml` and `manifest.toml` (if it was backed up) to their
/// original state. Should be called after analysis completes (success or failure)
/// or if the analysis is interrupted.
///
/// ## Example
///
/// ```gleam
/// // After analysis
/// case project.restore_backup("./my-project", backup) {
///   Ok(Nil) -> io.println("Project restored")
///   Error(message) -> io.println("Restore failed: " <> message)
/// }
/// ```
pub fn restore_backup(
  project_path: String,
  backup: ProjectBackup,
) -> Result(Nil, String) {
  let gleam_toml_path = project_path <> "/gleam.toml"
  let manifest_path = project_path <> "/manifest.toml"

  // Restore gleam.toml
  use _ <- result.try(
    simplifile.write(gleam_toml_path, backup.gleam_toml_content)
    |> result.map_error(format_file_error(gleam_toml_path, _)),
  )

  // Restore manifest.toml if we had a backup
  case backup.manifest_content {
    Some(content) -> {
      simplifile.write(manifest_path, content)
      |> result.map_error(format_file_error(manifest_path, _))
    }
    None -> Ok(Nil)
  }
}

/// Clean up backup files after successful restore.
///
/// Removes the `.dream_rangefinder_backup` files created during backup.
/// This should be called after `restore_backup` succeeds.
///
/// ## Example
///
/// ```gleam
/// case project.restore_backup("./my-project", backup) {
///   Ok(Nil) -> {
///     project.cleanup_backup("./my-project")
///     io.println("Project restored and cleanup complete")
///   }
///   Error(message) -> io.println("Restore failed: " <> message)
/// }
/// ```
pub fn cleanup_backup(project_path: String) -> Nil {
  let gleam_backup_path = project_path <> "/gleam.toml" <> backup_suffix
  let manifest_backup_path = project_path <> "/manifest.toml" <> backup_suffix

  // Delete backup files (ignore errors - they may not exist)
  let _ = simplifile.delete(gleam_backup_path)
  let _ = simplifile.delete(manifest_backup_path)

  Nil
}

/// Check if backup files exist.
///
/// This can be used to detect if a previous run was interrupted.
///
/// ## Example
///
/// ```gleam
/// case project.has_existing_backup("./my-project") {
///   True -> io.println("Warning: Found backup from previous run")
///   False -> io.println("No existing backup")
/// }
/// ```
pub fn has_existing_backup(project_path: String) -> Bool {
  let gleam_backup_path = project_path <> "/gleam.toml" <> backup_suffix
  simplifile.is_file(gleam_backup_path)
  |> result.unwrap(False)
}

/// Restore from backup files on disk (for crash recovery).
///
/// This is useful if the previous run was interrupted and left backup files.
/// It reads the backup files from disk and restores the project.
///
/// ## Example
///
/// ```gleam
/// case project.has_existing_backup("./my-project") {
///   True -> {
///     case project.restore_from_backup_files("./my-project") {
///       Ok(Nil) -> io.println("Restored from previous backup")
///       Error(message) -> io.println("Restore failed: " <> message)
///     }
///   }
///   False -> Nil
/// }
/// ```
pub fn restore_from_backup_files(project_path: String) -> Result(Nil, String) {
  let gleam_toml_path = project_path <> "/gleam.toml"
  let gleam_backup_path = gleam_toml_path <> backup_suffix
  let manifest_path = project_path <> "/manifest.toml"
  let manifest_backup_path = manifest_path <> backup_suffix

  // Restore gleam.toml from backup
  use gleam_content <- result.try(
    simplifile.read(gleam_backup_path)
    |> result.map_error(format_file_error(gleam_backup_path, _)),
  )

  use _ <- result.try(
    simplifile.write(gleam_toml_path, gleam_content)
    |> result.map_error(format_file_error(gleam_toml_path, _)),
  )

  // Restore manifest.toml from backup (if it exists)
  case simplifile.read(manifest_backup_path) {
    Ok(manifest_content) -> {
      let _ = simplifile.write(manifest_path, manifest_content)
      Nil
    }
    Error(_) -> Nil
  }

  // Clean up backup files
  cleanup_backup(project_path)

  Ok(Nil)
}

/// Read the current gleam.toml content.
///
/// ## Example
///
/// ```gleam
/// case project.read_gleam_toml("./my-project") {
///   Ok(content) -> io.println("Read gleam.toml: " <> content)
///   Error(message) -> io.println("Error: " <> message)
/// }
/// ```
pub fn read_gleam_toml(project_path: String) -> Result(String, String) {
  let gleam_toml_path = project_path <> "/gleam.toml"
  simplifile.read(gleam_toml_path)
  |> result.map_error(format_file_error(gleam_toml_path, _))
}

/// Write content to gleam.toml.
///
/// ## Example
///
/// ```gleam
/// case project.write_gleam_toml("./my-project", modified_content) {
///   Ok(Nil) -> io.println("Updated gleam.toml")
///   Error(message) -> io.println("Error: " <> message)
/// }
/// ```
pub fn write_gleam_toml(
  project_path: String,
  content: String,
) -> Result(Nil, String) {
  let gleam_toml_path = project_path <> "/gleam.toml"
  simplifile.write(gleam_toml_path, content)
  |> result.map_error(format_file_error(gleam_toml_path, _))
}

/// Delete manifest.toml to force fresh dependency resolution.
///
/// ## Example
///
/// ```gleam
/// project.delete_manifest("./my-project")
/// // Next `gleam deps download` will do fresh resolution
/// ```
pub fn delete_manifest(project_path: String) -> Nil {
  let manifest_path = project_path <> "/manifest.toml"
  let _ = simplifile.delete(manifest_path)
  Nil
}

/// Read manifest.toml content if it exists.
///
/// ## Example
///
/// ```gleam
/// case project.read_manifest("./my-project") {
///   Ok(content) -> // parse the manifest
///   Error(_) -> // manifest doesn't exist
/// }
/// ```
pub fn read_manifest(project_path: String) -> Result(String, String) {
  let manifest_path = project_path <> "/manifest.toml"
  simplifile.read(manifest_path)
  |> result.map_error(format_file_error(manifest_path, _))
}

/// Check if a project directory exists and contains a gleam.toml.
///
/// ## Example
///
/// ```gleam
/// case project.is_valid_project("./my-project") {
///   True -> io.println("Valid Gleam project")
///   False -> io.println("Not a Gleam project")
/// }
/// ```
pub fn is_valid_project(project_path: String) -> Bool {
  let gleam_toml_path = project_path <> "/gleam.toml"
  simplifile.is_file(gleam_toml_path)
  |> result.unwrap(False)
}

// --- Internal helpers ---

fn format_file_error(path: String, error: simplifile.FileError) -> String {
  "Failed to access '" <> path <> "': " <> string.inspect(error)
}

