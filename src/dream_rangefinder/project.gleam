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
//// ## Dependency Injection
////
//// All functions in this module require a `FileSystem` dependency for file
//// operations. This enables testing without touching the real filesystem.
////
//// ## Example
////
//// ```gleam
//// import dream_rangefinder/deps
//// import dream_rangefinder/project
////
//// let filesystem = deps.production().filesystem
////
//// // Before analysis
//// case project.create_backup("./my-project", filesystem) {
////   Ok(backup) -> {
////     // Run analysis...
////     
////     // After analysis (success or failure)
////     project.restore_backup("./my-project", backup, filesystem)
////     project.cleanup_backup("./my-project", filesystem)
////   }
////   Error(message) -> {
////     // Handle backup failure
////   }
//// }
//// ```

import dream_rangefinder/types.{type FileSystem}
import gleam/option.{type Option, None, Some}
import gleam/result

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
/// ## Arguments
///
/// - `project_path`: Path to the Gleam project directory
/// - `filesystem`: FileSystem dependency for file operations
///
/// ## Returns
///
/// - `Ok(ProjectBackup)`: Backup containing original file contents
/// - `Error(String)`: Error message if backup fails
///
/// ## Example
///
/// ```gleam
/// let filesystem = deps.production().filesystem
/// case project.create_backup("./my-project", filesystem) {
///   Ok(backup) -> {
///     // Safe to modify project files
///     // ...
///     project.restore_backup("./my-project", backup, filesystem)
///   }
///   Error(message) -> {
///     // Handle backup failure
///   }
/// }
/// ```
pub fn create_backup(
  project_path: String,
  filesystem: FileSystem,
) -> Result(ProjectBackup, String) {
  let gleam_toml_path = project_path <> "/gleam.toml"
  let manifest_path = project_path <> "/manifest.toml"

  // Read gleam.toml (required)
  use gleam_toml_content <- result.try(
    filesystem.read(gleam_toml_path)
    |> result.map_error(format_read_error(gleam_toml_path, _)),
  )

  // Write gleam.toml backup file
  let gleam_backup_path = gleam_toml_path <> backup_suffix
  use _ <- result.try(
    filesystem.write(gleam_backup_path, gleam_toml_content)
    |> result.map_error(format_write_error(gleam_backup_path, _)),
  )

  // Read manifest.toml (optional - may not exist)
  let manifest_content = case filesystem.read(manifest_path) {
    Ok(content) -> {
      // Write manifest backup file
      let manifest_backup_path = manifest_path <> backup_suffix
      case filesystem.write(manifest_backup_path, content) {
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
/// ## Arguments
///
/// - `project_path`: Path to the Gleam project directory
/// - `backup`: The backup created by `create_backup`
/// - `filesystem`: FileSystem dependency for file operations
///
/// ## Returns
///
/// - `Ok(Nil)`: Project files successfully restored
/// - `Error(String)`: Error message if restore fails
///
/// ## Example
///
/// ```gleam
/// let filesystem = deps.production().filesystem
/// // After analysis
/// case project.restore_backup("./my-project", backup, filesystem) {
///   Ok(Nil) -> {
///     // Project restored successfully
///   }
///   Error(message) -> {
///     // Handle restore failure
///   }
/// }
/// ```
pub fn restore_backup(
  project_path: String,
  backup: ProjectBackup,
  filesystem: FileSystem,
) -> Result(Nil, String) {
  let gleam_toml_path = project_path <> "/gleam.toml"
  let manifest_path = project_path <> "/manifest.toml"

  // Restore gleam.toml
  use _ <- result.try(
    filesystem.write(gleam_toml_path, backup.gleam_toml_content)
    |> result.map_error(format_write_error(gleam_toml_path, _)),
  )

  // Restore manifest.toml if we had a backup
  case backup.manifest_content {
    Some(content) -> {
      filesystem.write(manifest_path, content)
      |> result.map_error(format_write_error(manifest_path, _))
    }
    None -> Ok(Nil)
  }
}

/// Clean up backup files after successful restore.
///
/// Removes the `.dream_rangefinder_backup` files created during backup.
/// This should be called after `restore_backup` succeeds.
///
/// ## Arguments
///
/// - `project_path`: Path to the Gleam project directory
/// - `filesystem`: FileSystem dependency for file operations
///
/// ## Example
///
/// ```gleam
/// let filesystem = deps.production().filesystem
/// case project.restore_backup("./my-project", backup, filesystem) {
///   Ok(Nil) -> {
///     project.cleanup_backup("./my-project", filesystem)
///     // Project restored and cleanup complete
///   }
///   Error(message) -> {
///     // Handle restore failure
///   }
/// }
/// ```
pub fn cleanup_backup(project_path: String, filesystem: FileSystem) -> Nil {
  let gleam_backup_path = project_path <> "/gleam.toml" <> backup_suffix
  let manifest_backup_path = project_path <> "/manifest.toml" <> backup_suffix

  // Delete backup files (ignore errors - they may not exist)
  let _ = filesystem.delete(gleam_backup_path)
  let _ = filesystem.delete(manifest_backup_path)

  Nil
}

/// Check if backup files exist.
///
/// This can be used to detect if a previous run was interrupted.
///
/// ## Arguments
///
/// - `project_path`: Path to the Gleam project directory
/// - `filesystem`: FileSystem dependency for file operations
///
/// ## Returns
///
/// `True` if a backup file exists from a previous run, `False` otherwise.
///
/// ## Example
///
/// ```gleam
/// let filesystem = deps.production().filesystem
/// case project.has_existing_backup("./my-project", filesystem) {
///   True -> {
///     // Warning: Found backup from previous run
///   }
///   False -> {
///     // No existing backup
///   }
/// }
/// ```
pub fn has_existing_backup(project_path: String, filesystem: FileSystem) -> Bool {
  let gleam_backup_path = project_path <> "/gleam.toml" <> backup_suffix
  filesystem.is_file(gleam_backup_path)
  |> result.unwrap(False)
}

/// Restore from backup files on disk (for crash recovery).
///
/// This is useful if the previous run was interrupted and left backup files.
/// It reads the backup files from disk and restores the project.
///
/// ## Arguments
///
/// - `project_path`: Path to the Gleam project directory
/// - `filesystem`: FileSystem dependency for file operations
///
/// ## Returns
///
/// - `Ok(Nil)`: Project files successfully restored from backup
/// - `Error(String)`: Error message if restore fails
///
/// ## Example
///
/// ```gleam
/// let filesystem = deps.production().filesystem
/// case project.has_existing_backup("./my-project", filesystem) {
///   True -> {
///     case project.restore_from_backup_files("./my-project", filesystem) {
///       Ok(Nil) -> {
///         // Restored from previous backup
///       }
///       Error(message) -> {
///         // Handle restore failure
///       }
///     }
///   }
///   False -> Nil
/// }
/// ```
pub fn restore_from_backup_files(
  project_path: String,
  filesystem: FileSystem,
) -> Result(Nil, String) {
  let gleam_toml_path = project_path <> "/gleam.toml"
  let gleam_backup_path = gleam_toml_path <> backup_suffix
  let manifest_path = project_path <> "/manifest.toml"
  let manifest_backup_path = manifest_path <> backup_suffix

  // Restore gleam.toml from backup
  use gleam_content <- result.try(
    filesystem.read(gleam_backup_path)
    |> result.map_error(format_read_error(gleam_backup_path, _)),
  )

  use _ <- result.try(
    filesystem.write(gleam_toml_path, gleam_content)
    |> result.map_error(format_write_error(gleam_toml_path, _)),
  )

  // Restore manifest.toml from backup (if it exists)
  case filesystem.read(manifest_backup_path) {
    Ok(manifest_content) -> {
      let _ = filesystem.write(manifest_path, manifest_content)
      Nil
    }
    Error(_) -> Nil
  }

  // Clean up backup files
  cleanup_backup(project_path, filesystem)

  Ok(Nil)
}

/// Read the current gleam.toml content.
///
/// ## Arguments
///
/// - `project_path`: Path to the Gleam project directory
/// - `filesystem`: FileSystem dependency for file operations
///
/// ## Returns
///
/// - `Ok(String)`: Content of the gleam.toml file
/// - `Error(String)`: Error message if read fails
///
/// ## Example
///
/// ```gleam
/// let filesystem = deps.production().filesystem
/// case project.read_gleam_toml("./my-project", filesystem) {
///   Ok(content) -> {
///     // Process gleam.toml content
///   }
///   Error(message) -> {
///     // Handle read failure
///   }
/// }
/// ```
pub fn read_gleam_toml(
  project_path: String,
  filesystem: FileSystem,
) -> Result(String, String) {
  let gleam_toml_path = project_path <> "/gleam.toml"
  filesystem.read(gleam_toml_path)
  |> result.map_error(format_read_error(gleam_toml_path, _))
}

/// Write content to gleam.toml.
///
/// ## Arguments
///
/// - `project_path`: Path to the Gleam project directory
/// - `content`: New content to write to gleam.toml
/// - `filesystem`: FileSystem dependency for file operations
///
/// ## Returns
///
/// - `Ok(Nil)`: Content successfully written
/// - `Error(String)`: Error message if write fails
///
/// ## Example
///
/// ```gleam
/// let filesystem = deps.production().filesystem
/// case project.write_gleam_toml("./my-project", modified_content, filesystem) {
///   Ok(Nil) -> {
///     // Updated gleam.toml successfully
///   }
///   Error(message) -> {
///     // Handle write failure
///   }
/// }
/// ```
pub fn write_gleam_toml(
  project_path: String,
  content: String,
  filesystem: FileSystem,
) -> Result(Nil, String) {
  let gleam_toml_path = project_path <> "/gleam.toml"
  filesystem.write(gleam_toml_path, content)
  |> result.map_error(format_write_error(gleam_toml_path, _))
}

/// Delete manifest.toml to force fresh dependency resolution.
///
/// This is used during testing to ensure each version is resolved
/// independently without caching from previous resolutions.
///
/// ## Arguments
///
/// - `project_path`: Path to the Gleam project directory
/// - `filesystem`: FileSystem dependency for file operations
///
/// ## Example
///
/// ```gleam
/// let filesystem = deps.production().filesystem
/// project.delete_manifest("./my-project", filesystem)
/// // Next `gleam deps download` will do fresh resolution
/// ```
pub fn delete_manifest(project_path: String, filesystem: FileSystem) -> Nil {
  let manifest_path = project_path <> "/manifest.toml"
  let _ = filesystem.delete(manifest_path)
  Nil
}

/// Read manifest.toml content if it exists.
///
/// The manifest contains the resolved versions of all dependencies.
///
/// ## Arguments
///
/// - `project_path`: Path to the Gleam project directory
/// - `filesystem`: FileSystem dependency for file operations
///
/// ## Returns
///
/// - `Ok(String)`: Content of the manifest.toml file
/// - `Error(String)`: Error message if manifest doesn't exist or can't be read
///
/// ## Example
///
/// ```gleam
/// let filesystem = deps.production().filesystem
/// case project.read_manifest("./my-project", filesystem) {
///   Ok(content) -> {
///     // Parse the manifest content
///   }
///   Error(_) -> {
///     // Manifest doesn't exist or can't be read
///   }
/// }
/// ```
pub fn read_manifest(
  project_path: String,
  filesystem: FileSystem,
) -> Result(String, String) {
  let manifest_path = project_path <> "/manifest.toml"
  filesystem.read(manifest_path)
  |> result.map_error(format_read_error(manifest_path, _))
}

/// Check if a project directory exists and contains a gleam.toml.
///
/// ## Arguments
///
/// - `project_path`: Path to the potential Gleam project directory
/// - `filesystem`: FileSystem dependency for file operations
///
/// ## Returns
///
/// `True` if the directory contains a gleam.toml file, `False` otherwise.
///
/// ## Example
///
/// ```gleam
/// let filesystem = deps.production().filesystem
/// case project.is_valid_project("./my-project", filesystem) {
///   True -> {
///     // Valid Gleam project
///   }
///   False -> {
///     // Not a Gleam project (no gleam.toml)
///   }
/// }
/// ```
pub fn is_valid_project(project_path: String, filesystem: FileSystem) -> Bool {
  let gleam_toml_path = project_path <> "/gleam.toml"
  filesystem.is_file(gleam_toml_path)
  |> result.unwrap(False)
}

// --- Internal helpers ---

/// Format a read error message.
fn format_read_error(path: String, error: String) -> String {
  "Failed to read '" <> path <> "': " <> error
}

/// Format a write error message.
fn format_write_error(path: String, error: String) -> String {
  "Failed to write '" <> path <> "': " <> error
}

