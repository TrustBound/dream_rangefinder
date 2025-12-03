//// Semantic versioning utilities for dream_rangefinder.
////
//// This module provides types and functions for working with semantic versions
//// (SemVer). Semantic versions follow the format `MAJOR.MINOR.PATCH` where:
////
//// - **MAJOR**: Incremented for incompatible API changes
//// - **MINOR**: Incremented for backwards-compatible functionality additions
//// - **PATCH**: Incremented for backwards-compatible bug fixes
////
//// ## Parsing
////
//// The parser handles various version formats commonly found in the Gleam ecosystem:
////
//// ```gleam
//// // Standard format
//// version.parse("1.2.3")       // Ok(Version(1, 2, 3))
////
//// // With optional "v" prefix
//// version.parse("v1.2.3")      // Ok(Version(1, 2, 3))
////
//// // Two-part versions (patch defaults to 0)
//// version.parse("1.2")         // Ok(Version(1, 2, 0))
////
//// // Pre-release suffixes are stripped
//// version.parse("1.0.0-rc1")   // Ok(Version(1, 0, 0))
//// ```
////
//// ## Comparison
////
//// Versions are compared component-by-component (major, then minor, then patch):
////
//// ```gleam
//// version.compare(Version(1, 0, 0), Version(2, 0, 0))  // Lt
//// version.compare(Version(1, 2, 0), Version(1, 1, 0))  // Gt
//// version.compare(Version(1, 0, 0), Version(1, 0, 0))  // Eq
//// ```

import gleam/int
import gleam/list
import gleam/order.{type Order}
import gleam/result
import gleam/string

/// A semantic version with major, minor, and patch components.
///
/// Versions follow the SemVer 2.0.0 specification (without pre-release or
/// build metadata). Each component is a non-negative integer.
///
/// ## Fields
///
/// - `major`: The major version number. Incremented for breaking changes.
/// - `minor`: The minor version number. Incremented for new features.
/// - `patch`: The patch version number. Incremented for bug fixes.
///
/// ## Examples
///
/// ```gleam
/// let version = Version(major: 1, minor: 2, patch: 3)
/// // Represents version 1.2.3
/// ```
pub type Version {
  Version(major: Int, minor: Int, patch: Int)
}

/// Parse a version string into a `Version`.
///
/// Accepts various formats commonly used in the Gleam/Hex ecosystem:
///
/// - `"1.2.3"` - Standard three-part version
/// - `"v1.2.3"` - With optional "v" prefix (common in git tags)
/// - `"1.2"` - Two-part version (patch defaults to 0)
/// - `"1.0.0-rc1"` - Pre-release suffix is stripped (only base version kept)
///
/// ## Arguments
///
/// - `version_string`: The string to parse
///
/// ## Returns
///
/// - `Ok(Version)`: Successfully parsed version
/// - `Error(String)`: Human-readable error message explaining what went wrong
///
/// ## Examples
///
/// ```gleam
/// version.parse("1.2.3")
/// // -> Ok(Version(1, 2, 3))
///
/// version.parse("v2.0.0")
/// // -> Ok(Version(2, 0, 0))
///
/// version.parse("0.34")
/// // -> Ok(Version(0, 34, 0))
///
/// version.parse("invalid")
/// // -> Error("Invalid version format: invalid")
///
/// version.parse("1.x.3")
/// // -> Error("Invalid minor version: x")
/// ```
pub fn parse(version_string: String) -> Result(Version, String) {
  let trimmed = string.trim(version_string)

  // Remove "v" prefix if present
  let cleaned = case string.starts_with(trimmed, "v") {
    True -> string.drop_start(trimmed, 1)
    False -> trimmed
  }

  case string.split(cleaned, ".") {
    [major_str, minor_str, patch_str] -> {
      use major <- result.try(
        int.parse(major_str)
        |> result.replace_error("Invalid major version: " <> major_str),
      )
      use minor <- result.try(
        int.parse(minor_str)
        |> result.replace_error("Invalid minor version: " <> minor_str),
      )
      // Handle patch with pre-release suffix like "0-rc1"
      let patch_clean = case string.split(patch_str, "-") {
        [patch, ..] -> patch
        [] -> patch_str
      }
      use patch <- result.try(
        int.parse(patch_clean)
        |> result.replace_error("Invalid patch version: " <> patch_str),
      )
      Ok(Version(major, minor, patch))
    }
    [major_str, minor_str] -> {
      use major <- result.try(
        int.parse(major_str)
        |> result.replace_error("Invalid major version: " <> major_str),
      )
      use minor <- result.try(
        int.parse(minor_str)
        |> result.replace_error("Invalid minor version: " <> minor_str),
      )
      Ok(Version(major, minor, 0))
    }
    _ -> Error("Invalid version format: " <> version_string)
  }
}

/// Convert a `Version` to its canonical string representation.
///
/// Always produces the three-part format `"MAJOR.MINOR.PATCH"`.
///
/// ## Arguments
///
/// - `version`: The version to convert
///
/// ## Returns
///
/// A string in the format `"X.Y.Z"`
///
/// ## Examples
///
/// ```gleam
/// version.to_string(Version(1, 2, 3))
/// // -> "1.2.3"
///
/// version.to_string(Version(0, 34, 0))
/// // -> "0.34.0"
/// ```
pub fn to_string(version: Version) -> String {
  int.to_string(version.major)
  <> "."
  <> int.to_string(version.minor)
  <> "."
  <> int.to_string(version.patch)
}

/// Compare two versions according to semantic versioning rules.
///
/// Comparison is performed component-by-component:
/// 1. Major versions are compared first
/// 2. If equal, minor versions are compared
/// 3. If equal, patch versions are compared
///
/// ## Arguments
///
/// - `a`: The first version
/// - `b`: The second version
///
/// ## Returns
///
/// - `order.Lt` if `a` is less than `b`
/// - `order.Eq` if `a` equals `b`
/// - `order.Gt` if `a` is greater than `b`
///
/// ## Examples
///
/// ```gleam
/// version.compare(Version(1, 0, 0), Version(2, 0, 0))
/// // -> order.Lt
///
/// version.compare(Version(1, 2, 0), Version(1, 1, 0))
/// // -> order.Gt
///
/// version.compare(Version(1, 0, 0), Version(1, 0, 0))
/// // -> order.Eq
/// ```
pub fn compare(a: Version, b: Version) -> Order {
  case int.compare(a.major, b.major) {
    order.Eq ->
      case int.compare(a.minor, b.minor) {
        order.Eq -> int.compare(a.patch, b.patch)
        other -> other
      }
    other -> other
  }
}

/// Sort a list of versions in ascending order (oldest first).
///
/// ## Arguments
///
/// - `versions`: The list of versions to sort
///
/// ## Returns
///
/// A new list sorted from lowest to highest version.
///
/// ## Examples
///
/// ```gleam
/// let versions = [Version(2, 0, 0), Version(1, 0, 0), Version(1, 5, 0)]
/// version.sort_ascending(versions)
/// // -> [Version(1, 0, 0), Version(1, 5, 0), Version(2, 0, 0)]
/// ```
pub fn sort_ascending(versions: List(Version)) -> List(Version) {
  list.sort(versions, compare)
}

/// Sort a list of versions in descending order (newest first).
///
/// ## Arguments
///
/// - `versions`: The list of versions to sort
///
/// ## Returns
///
/// A new list sorted from highest to lowest version.
///
/// ## Examples
///
/// ```gleam
/// let versions = [Version(1, 0, 0), Version(2, 0, 0), Version(1, 5, 0)]
/// version.sort_descending(versions)
/// // -> [Version(2, 0, 0), Version(1, 5, 0), Version(1, 0, 0)]
/// ```
pub fn sort_descending(versions: List(Version)) -> List(Version) {
  list.sort(versions, compare_descending)
}

/// Compare versions in descending order (for sorting).
fn compare_descending(version_a: Version, version_b: Version) -> order.Order {
  compare(version_b, version_a)
}

/// Check if version `a` is strictly less than version `b`.
///
/// ## Arguments
///
/// - `a`: The first version
/// - `b`: The second version
///
/// ## Returns
///
/// `True` if `a < b`, `False` otherwise.
///
/// ## Examples
///
/// ```gleam
/// version.is_less_than(Version(1, 0, 0), Version(2, 0, 0))
/// // -> True
///
/// version.is_less_than(Version(2, 0, 0), Version(1, 0, 0))
/// // -> False
///
/// version.is_less_than(Version(1, 0, 0), Version(1, 0, 0))
/// // -> False
/// ```
pub fn is_less_than(a: Version, b: Version) -> Bool {
  compare(a, b) == order.Lt
}

/// Check if version `a` is strictly greater than version `b`.
///
/// ## Arguments
///
/// - `a`: The first version
/// - `b`: The second version
///
/// ## Returns
///
/// `True` if `a > b`, `False` otherwise.
///
/// ## Examples
///
/// ```gleam
/// version.is_greater_than(Version(2, 0, 0), Version(1, 0, 0))
/// // -> True
///
/// version.is_greater_than(Version(1, 0, 0), Version(2, 0, 0))
/// // -> False
///
/// version.is_greater_than(Version(1, 0, 0), Version(1, 0, 0))
/// // -> False
/// ```
pub fn is_greater_than(a: Version, b: Version) -> Bool {
  compare(a, b) == order.Gt
}

/// Check if version `a` equals version `b`.
///
/// ## Arguments
///
/// - `a`: The first version
/// - `b`: The second version
///
/// ## Returns
///
/// `True` if `a == b`, `False` otherwise.
///
/// ## Examples
///
/// ```gleam
/// version.is_equal(Version(1, 0, 0), Version(1, 0, 0))
/// // -> True
///
/// version.is_equal(Version(1, 0, 0), Version(1, 0, 1))
/// // -> False
/// ```
pub fn is_equal(a: Version, b: Version) -> Bool {
  compare(a, b) == order.Eq
}
