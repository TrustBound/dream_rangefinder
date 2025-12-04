//// Injectable dependency types for external I/O operations.
////
//// This module provides type definitions and production constructors for
//// dependencies that can be injected for testing. Each type wraps an external
//// I/O operation (filesystem, shell, console) to enable mock implementations.
////
//// ## Design Philosophy
////
//// Rather than bundling all dependencies into a single record, functions accept
//// only the specific dependencies they need. This makes dependencies explicit
//// and avoids hiding what a function actually uses.
////
//// ## Usage
////
//// Production code uses the `production_*` constructors:
////
//// ```gleam
//// import dream_rangefinder/types
////
//// let filesystem = types.production_filesystem()
//// let console = types.production_console()
//// ```
////
//// Tests can create mock implementations:
////
//// ```gleam
//// let mock_filesystem = types.FileSystem(
////   read: fn(_path) { Ok("mock content") },
////   write: fn(_path, _content) { Ok(Nil) },
////   delete: fn(_path) { Ok(Nil) },
////   is_file: fn(_path) { Ok(True) },
//// )
//// ```

import gleam/io
import gleam/result
import gleam/string
import simplifile

// =============================================================================
// CONSOLE
// =============================================================================

/// Console output abstraction for printing to stdout.
///
/// Wraps console printing to enable silent tests or output capture.
/// Functions that produce user-visible output accept this type so tests
/// can verify what gets printed.
///
/// ## Fields
///
/// - `println`: Print a line to stdout with a trailing newline
///
/// ## Example
///
/// ```gleam
/// let console = types.production_console()
/// console.println("Hello, world!")
/// ```
pub type Console {
  Console(println: fn(String) -> Nil)
}

/// Creates a console that prints to stdout.
///
/// Uses `io.println` from the Gleam standard library.
///
/// ## Example
///
/// ```gleam
/// let console = types.production_console()
/// console.println("Analysis complete!")
/// ```
pub fn production_console() -> Console {
  Console(println: io.println)
}

/// Creates a console that discards all output.
///
/// Useful for tests that don't need to verify console output
/// and want to avoid noise in test output.
///
/// ## Example
///
/// ```gleam
/// let console = types.silent_console()
/// console.println("This goes nowhere")
/// ```
pub fn silent_console() -> Console {
  Console(println: discard_output)
}

fn discard_output(_message: String) -> Nil {
  Nil
}

// =============================================================================
// FILESYSTEM
// =============================================================================

/// Filesystem abstraction for file operations.
///
/// Wraps file read/write/delete operations to enable testing with mock
/// or in-memory filesystems. Error types are abstracted to `String` so
/// callers don't need to handle `simplifile.FileError` directly.
///
/// ## Fields
///
/// - `read`: Read file contents as a UTF-8 string
/// - `write`: Write string contents to a file (creates or overwrites)
/// - `delete`: Delete a file
/// - `is_file`: Check if a path points to an existing file
///
/// ## Example
///
/// ```gleam
/// let filesystem = types.production_filesystem()
/// case filesystem.read("gleam.toml") {
///   Ok(content) -> // parse content
///   Error(message) -> // handle error
/// }
/// ```
pub type FileSystem {
  FileSystem(
    read: fn(String) -> Result(String, String),
    write: fn(String, String) -> Result(Nil, String),
    delete: fn(String) -> Result(Nil, String),
    is_file: fn(String) -> Result(Bool, String),
  )
}

/// Creates a filesystem that performs real file operations.
///
/// Uses `simplifile` for all operations. Errors are converted to
/// human-readable strings.
///
/// ## Example
///
/// ```gleam
/// let filesystem = types.production_filesystem()
/// filesystem.write("output.txt", "Hello!")
/// ```
pub fn production_filesystem() -> FileSystem {
  FileSystem(
    read: read_file,
    write: write_file,
    delete: delete_file,
    is_file: check_is_file,
  )
}

fn read_file(path: String) -> Result(String, String) {
  simplifile.read(path)
  |> result.map_error(format_file_error)
}

fn write_file(path: String, content: String) -> Result(Nil, String) {
  simplifile.write(path, content)
  |> result.map_error(format_file_error)
}

fn delete_file(path: String) -> Result(Nil, String) {
  simplifile.delete(path)
  |> result.map_error(format_file_error)
}

fn check_is_file(path: String) -> Result(Bool, String) {
  simplifile.is_file(path)
  |> result.map_error(format_file_error)
}

fn format_file_error(error: simplifile.FileError) -> String {
  string.inspect(error)
}

// =============================================================================
// SHELL RUNNER
// =============================================================================

/// Shell command runner abstraction.
///
/// Wraps shell command execution to enable testing without running
/// actual commands. Essential for testing code that runs `gleam test`
/// or other shell commands.
///
/// ## Fields
///
/// - `run`: Execute a command and return its exit code
/// - `run_with_output`: Execute a command and return exit code + combined stdout/stderr
///
/// ## Example
///
/// ```gleam
/// let shell = types.production_shell()
/// let exit_code = shell.run("gleam test")
/// case exit_code {
///   0 -> // tests passed
///   _ -> // tests failed
/// }
/// ```
pub type ShellRunner {
  ShellRunner(
    run: fn(String) -> Int,
    run_with_output: fn(String) -> #(Int, String),
  )
}

/// Creates a shell runner that executes real commands.
///
/// Uses FFI to run shell commands through the operating system.
///
/// ## Example
///
/// ```gleam
/// let shell = types.production_shell()
/// let #(exit_code, output) = shell.run_with_output("gleam --version")
/// ```
pub fn production_shell() -> ShellRunner {
  ShellRunner(run: run_command, run_with_output: run_command_with_output)
}

// FFI for shell commands
@external(erlang, "dream_rangefinder_ffi", "run_command")
fn run_command(command: String) -> Int

@external(erlang, "dream_rangefinder_ffi", "run_command_with_output")
fn run_command_with_output(command: String) -> #(Int, String)
