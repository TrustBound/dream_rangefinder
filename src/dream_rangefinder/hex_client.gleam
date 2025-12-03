//// HTTP client for fetching package information from Hex.pm API

import dream_http_client/client
import dream_rangefinder/version.{type Version}
import envoy
import gleam/dict
import gleam/dynamic
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/http
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/result
import gleam/string

/// Maximum number of retries for rate-limited requests
const max_retries = 3

/// Rate limit window is 60 seconds - when we hit rate limit, wait for reset
const rate_limit_wait_ms = 61_000

/// Result of fetching versions from Hex
pub type HexResult {
  HexResult(package_name: String, versions: List(Version))
}

/// Error from Hex API
pub type HexError {
  RequestError(String)
  ParseError(String)
  NotFound(String)
  RateLimited
  NotAuthenticated(String)
}

/// Check for Hex API authentication
/// Returns the API key if found, or an error explaining how to authenticate
pub fn check_authentication() -> Result(String, String) {
  // Check HEX_API_KEY environment variable (this is the recommended way)
  case envoy.get("HEX_API_KEY") {
    Ok(key) -> {
      io.println("✓ Using HEX_API_KEY environment variable")
      Ok(key)
    }
    Error(_) -> {
      Error(
        "
╔══════════════════════════════════════════════════════════════════════╗
║                    HEX_API_KEY REQUIRED                               ║
╠══════════════════════════════════════════════════════════════════════╣
║  This tool requires the HEX_API_KEY environment variable.             ║
║                                                                        ║
║  Unauthenticated: 100 requests/minute (too slow for this tool)        ║
║  Authenticated:   500 requests/minute (5x faster!)                    ║
║                                                                        ║
║  To set up:                                                            ║
║                                                                        ║
║  1. Generate an API key at: https://hex.pm/settings                   ║
║     (Under 'API keys', create a new key with 'api:read' permission)   ║
║                                                                        ║
║  2. Set the environment variable:                                      ║
║     export HEX_API_KEY=\"your-api-key-here\"                            ║
║                                                                        ║
║  Note: Keys in ~/.hex/hex.config are encrypted and cannot be used.    ║
╚══════════════════════════════════════════════════════════════════════╝
",
      )
    }
  }
}

/// Fetch all available versions for a package from Hex.pm (with retries)
pub fn fetch_versions(package_name: String) -> Result(HexResult, HexError) {
  case check_authentication() {
    Ok(api_key) -> fetch_versions_authenticated(package_name, api_key)
    Error(error_message) -> Error(NotAuthenticated(error_message))
  }
}

/// Fetch versions with authentication
fn fetch_versions_authenticated(
  package_name: String,
  api_key: String,
) -> Result(HexResult, HexError) {
  fetch_versions_with_retry(package_name, api_key, 0)
}

/// Internal: fetch with retry logic
fn fetch_versions_with_retry(
  package_name: String,
  api_key: String,
  attempt: Int,
) -> Result(HexResult, HexError) {
  let result =
    client.new
    |> client.scheme(http.Https)
    |> client.host("hex.pm")
    |> client.path("/api/packages/" <> package_name)
    |> client.method(http.Get)
    |> client.add_header("accept", "application/json")
    |> client.add_header("user-agent", "dream_rangefinder/0.1.0")
    |> client.add_header("authorization", api_key)
    |> client.timeout(30_000)
    |> client.send()

  case result {
    Ok(body) -> parse_hex_response(package_name, body)
    Error(error_message) -> {
      case string.contains(error_message, "404") {
        True -> Error(NotFound("Package not found: " <> package_name))
        False ->
          case
            string.contains(error_message, "429")
            || string.contains(error_message, "rate")
            || string.contains(error_message, "Too Many")
          {
            True -> {
              // Rate limited - wait for the minute window to reset
              case attempt < max_retries {
                True -> {
                  let wait_seconds = rate_limit_wait_ms / 1000
                  io.println(
                    "    ⏳ Rate limited! Waiting "
                    <> int.to_string(wait_seconds)
                    <> "s for window reset (attempt "
                    <> int.to_string(attempt + 1)
                    <> "/"
                    <> int.to_string(max_retries)
                    <> ")...",
                  )
                  process.sleep(rate_limit_wait_ms)
                  fetch_versions_with_retry(package_name, api_key, attempt + 1)
                }
                False -> Error(RateLimited)
              }
            }
            False -> Error(RequestError("Request failed: " <> error_message))
          }
      }
    }
  }
}

/// A release from Hex API
type HexRelease {
  HexRelease(version: String, retired: Bool)
}

/// Parse the JSON response from Hex API, filtering out retired versions
fn parse_hex_response(
  package_name: String,
  body: String,
) -> Result(HexResult, HexError) {
  // Get releases as dynamic list, then extract fields manually
  let decoder = decode.at(["releases"], decode.list(decode.dynamic))

  case json.parse(body, decoder) {
    Ok(release_dynamics) -> {
      // Extract version and retired status from each release
      let releases = list.filter_map(release_dynamics, parse_single_release)

      // Filter out retired versions and count them
      let non_retired = filter_non_retired_releases(releases, [])
      let retired_count = list.length(releases) - list.length(non_retired)

      case retired_count > 0 {
        True ->
          io.println(
            "    (skipped "
            <> int.to_string(retired_count)
            <> " retired versions)",
          )
        False -> Nil
      }

      let versions =
        extract_versions_from_releases([], non_retired)
        |> version.sort_ascending

      Ok(HexResult(package_name: package_name, versions: versions))
    }
    Error(error) ->
      Error(ParseError(
        "Failed to parse Hex response: " <> string.inspect(error),
      ))
  }
}

/// Parse a single release from dynamic data
fn parse_single_release(dyn: dynamic.Dynamic) -> Result(HexRelease, Nil) {
  // Get the version string
  let version_decoder = decode.at(["version"], decode.string)
  let version_result = decode.run(dyn, version_decoder)

  // Check if retired field exists - the field is absent when not retired
  let retired_decoder = decode.at(["retired"], decode.dynamic)
  let retired_result = decode.run(dyn, retired_decoder)

  case version_result {
    Ok(version_string) -> {
      // If retired field exists (and parsed successfully), it's retired
      // If retired field is missing, it's not retired
      let is_retired = case retired_result {
        Ok(_) -> True
        // Field exists = retired
        Error(_) -> False
        // Field missing = not retired
      }
      Ok(HexRelease(version: version_string, retired: is_retired))
    }
    Error(_) -> Error(Nil)
  }
}

/// Filter releases to only non-retired ones
fn filter_non_retired_releases(
  remaining: List(HexRelease),
  accumulator: List(HexRelease),
) -> List(HexRelease) {
  case remaining {
    [] -> list.reverse(accumulator)
    [release, ..rest] -> {
      let updated_accumulator =
        case release.retired {
          True -> accumulator
          False -> [release, ..accumulator]
        }
      filter_non_retired_releases(rest, updated_accumulator)
    }
  }
}

/// Extract version objects from releases
fn extract_versions_from_releases(
  accumulator: List(Version),
  remaining: List(HexRelease),
) -> List(Version) {
  case remaining {
    [] -> list.reverse(accumulator)
    [release, ..rest] -> {
      let updated_accumulator =
        case version.parse(release.version) {
          Ok(parsed_version) -> [parsed_version, ..accumulator]
          Error(_) -> accumulator
        }
      extract_versions_from_releases(updated_accumulator, rest)
    }
  }
}

/// Fetch versions for multiple packages
pub fn fetch_all_versions(
  package_names: List(String),
) -> List(#(String, Result(HexResult, HexError))) {
  fetch_all_versions_loop(package_names, [])
}

/// Loop helper for fetching all versions
fn fetch_all_versions_loop(
  remaining: List(String),
  accumulator: List(#(String, Result(HexResult, HexError))),
) -> List(#(String, Result(HexResult, HexError))) {
  case remaining {
    [] -> list.reverse(accumulator)
    [name, ..rest] -> {
      io.println("Fetching versions for: " <> name)
      let result = #(name, fetch_versions(name))
      fetch_all_versions_loop(rest, [result, ..accumulator])
    }
  }
}

/// Helper to get just the version list from a HexResult
pub fn get_versions(result: HexResult) -> List(Version) {
  result.versions
}

/// A dependency requirement from a package release
pub type Requirement {
  Requirement(name: String, constraint: String)
}

/// Fetch the requirements (dependencies) for a specific package version (with retries)
pub fn fetch_requirements(
  package_name: String,
  package_version: Version,
) -> Result(List(Requirement), HexError) {
  case check_authentication() {
    Ok(api_key) ->
      fetch_requirements_authenticated(package_name, package_version, api_key)
    Error(error_message) -> Error(NotAuthenticated(error_message))
  }
}

/// Fetch requirements with authentication
fn fetch_requirements_authenticated(
  package_name: String,
  package_version: Version,
  api_key: String,
) -> Result(List(Requirement), HexError) {
  fetch_requirements_with_retry(package_name, package_version, api_key, 0)
}

/// Internal: fetch requirements with retry logic
fn fetch_requirements_with_retry(
  package_name: String,
  package_version: Version,
  api_key: String,
  attempt: Int,
) -> Result(List(Requirement), HexError) {
  let version_str = version.to_string(package_version)

  let result =
    client.new
    |> client.scheme(http.Https)
    |> client.host("hex.pm")
    |> client.path(
      "/api/packages/" <> package_name <> "/releases/" <> version_str,
    )
    |> client.method(http.Get)
    |> client.add_header("accept", "application/json")
    |> client.add_header("user-agent", "dream_rangefinder/0.1.0")
    |> client.add_header("authorization", api_key)
    |> client.timeout(30_000)
    |> client.send()

  case result {
    Ok(body) -> parse_requirements_response(body)
    Error(error_message) -> {
      case string.contains(error_message, "404") {
        True ->
          Error(NotFound(
            "Release not found: " <> package_name <> "@" <> version_str,
          ))
        False ->
          case
            string.contains(error_message, "429")
            || string.contains(error_message, "rate")
            || string.contains(error_message, "Too Many")
          {
            True -> {
              // Rate limited - wait for the minute window to reset
              case attempt < max_retries {
                True -> {
                  let wait_seconds = rate_limit_wait_ms / 1000
                  io.println(
                    "    ⏳ Rate limited! Waiting "
                    <> int.to_string(wait_seconds)
                    <> "s for window reset (attempt "
                    <> int.to_string(attempt + 1)
                    <> "/"
                    <> int.to_string(max_retries)
                    <> ")...",
                  )
                  process.sleep(rate_limit_wait_ms)
                  fetch_requirements_with_retry(
                    package_name,
                    package_version,
                    api_key,
                    attempt + 1,
                  )
                }
                False -> Error(RateLimited)
              }
            }
            False -> Error(RequestError("Request failed: " <> error_message))
          }
      }
    }
  }
}

/// Parse the requirements from a release response
fn parse_requirements_response(
  body: String,
) -> Result(List(Requirement), HexError) {
  // The requirements field is an object where keys are package names
  // and values have "requirement" field with the constraint
  let decoder =
    decode.at(
      ["requirements"],
      decode.dict(decode.string, decode.at(["requirement"], decode.string)),
    )

  case json.parse(body, decoder) {
    Ok(requirements_dict) -> {
      let entries = dict.to_list(requirements_dict)
      let requirements = convert_dict_entries_to_requirements(entries, [])
      Ok(requirements)
    }
    Error(error) ->
      Error(ParseError(
        "Failed to parse requirements: " <> string.inspect(error),
      ))
  }
}

/// Convert dict entries to Requirement types
fn convert_dict_entries_to_requirements(
  remaining: List(#(String, String)),
  accumulator: List(Requirement),
) -> List(Requirement) {
  case remaining {
    [] -> list.reverse(accumulator)
    [entry, ..rest] -> {
      let #(name, constraint) = entry
      let requirement = Requirement(name: name, constraint: constraint)
      convert_dict_entries_to_requirements(rest, [requirement, ..accumulator])
    }
  }
}

/// Extract the minimum version from a constraint string like ">= 1.0.0 and < 2.0.0"
pub fn extract_minimum_version(constraint: String) -> Result(Version, String) {
  // Look for patterns like ">= X.Y.Z" or "~> X.Y"
  let trimmed = string.trim(constraint)

  // Handle ">= X.Y.Z" format
  case string.split(trimmed, ">=") {
    [_, rest] -> {
      let version_part =
        rest
        |> string.trim
        |> string.split(" ")
        |> list.first
        |> result.unwrap("")
        |> string.trim

      version.parse(version_part)
    }
    _ ->
      // Handle "~> X.Y.Z" format (pessimistic constraint)
      case string.split(trimmed, "~>") {
        [_, rest] -> {
          let version_part = string.trim(rest)
          version.parse(version_part)
        }
        _ ->
          // Handle exact version "== X.Y.Z"
          case string.split(trimmed, "==") {
            [_, rest] -> {
              let version_part = string.trim(rest)
              version.parse(version_part)
            }
            _ -> Error("Could not extract minimum version from: " <> constraint)
          }
      }
  }
}
