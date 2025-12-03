//// Version parsing and comparison utilities for semantic versioning

import gleam/int
import gleam/list
import gleam/order.{type Order}
import gleam/result
import gleam/string

/// A semantic version with major, minor, and patch components
pub type Version {
  Version(major: Int, minor: Int, patch: Int)
}

/// Parse a version string like "1.2.3" into a Version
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

/// Convert a Version back to a string
pub fn to_string(version: Version) -> String {
  int.to_string(version.major)
  <> "."
  <> int.to_string(version.minor)
  <> "."
  <> int.to_string(version.patch)
}

/// Compare two versions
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

/// Sort versions in ascending order
pub fn sort_ascending(versions: List(Version)) -> List(Version) {
  list.sort(versions, compare)
}

/// Sort versions in descending order
pub fn sort_descending(versions: List(Version)) -> List(Version) {
  list.sort(versions, compare_descending)
}

/// Compare versions in descending order (for sorting)
fn compare_descending(version_a: Version, version_b: Version) -> order.Order {
  compare(version_b, version_a)
}

/// Check if version a is less than version b
pub fn is_less_than(a: Version, b: Version) -> Bool {
  compare(a, b) == order.Lt
}

/// Check if version a is greater than version b
pub fn is_greater_than(a: Version, b: Version) -> Bool {
  compare(a, b) == order.Gt
}

/// Check if version a equals version b
pub fn is_equal(a: Version, b: Version) -> Bool {
  compare(a, b) == order.Eq
}

