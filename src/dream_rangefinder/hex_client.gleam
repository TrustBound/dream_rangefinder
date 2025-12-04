//// HTTP client for fetching package information from the Hex.pm API.
////
//// This module provides functions to interact with hex.pm, the Erlang/Elixir
//// package repository, to fetch package versions and dependency requirements.
////
//// ## Authentication
////
//// The Hex API requires authentication for reasonable rate limits:
////
//// - **Unauthenticated**: 100 requests/minute (too slow for analysis)
//// - **Authenticated**: 500 requests/minute (5x faster)
////
//// Authentication is provided via the `HEX_API_KEY` environment variable:
////
//// ```sh
//// export HEX_API_KEY="your-api-key-here"
//// gleam run -m dream_rangefinder
//// ```
////
//// To get an API key:
//// 1. Go to https://hex.pm/settings
//// 2. Under "API keys", create a new key with `api:read` permission
////
//// ## Rate Limiting
////
//// When rate limited (HTTP 429), the client automatically:
//// 1. Waits 61 seconds for the rate limit window to reset
//// 2. Retries the request (up to 3 attempts)
//// 3. Returns `RateLimited` error if all retries fail
////
//// ## Example
////
//// ```gleam
//// import dream_rangefinder/hex_client
//// import dream_rangefinder/deps
////
//// let dependencies = deps.production()
//// case hex_client.fetch_versions("gleam_stdlib", dependencies) {
////   Ok(result) -> {
////     dependencies.console.println("Found " <> int.to_string(list.length(result.versions)) <> " versions")
////   }
////   Error(hex_client.RateLimited) -> {
////     dependencies.console.println("Rate limited by Hex!")
////   }
////   Error(error) -> {
////     // Handle other errors
////   }
//// }
//// ```

import dream_rangefinder/deps.{
  type Console, type Dependencies, HttpRequest,
}
import dream_rangefinder/version.{type Version}
import gleam/dict
import gleam/dynamic
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/http
import gleam/int
import gleam/json
import gleam/list
import gleam/result
import gleam/string

/// Maximum number of retries for rate-limited requests.
const max_retries = 3

/// Rate limit window is 60 seconds - when we hit rate limit, wait for reset.
const rate_limit_wait_ms = 61_000

/// Result of fetching versions from Hex.
///
/// Contains the package name and all available (non-retired) versions.
///
/// ## Fields
///
/// - `package_name`: The name of the package
/// - `versions`: List of available versions, sorted ascending
///
/// ## Example
///
/// ```gleam
/// case hex_client.fetch_versions("gleam_stdlib") {
///   Ok(result) -> {
///     io.println("Package: " <> result.package_name)
///     list.each(result.versions, fn(version) {
///       io.println("  " <> version.to_string(version))
///     })
///   }
///   Error(_) -> Nil
/// }
/// ```
pub type HexResult {
  HexResult(package_name: String, versions: List(Version))
}

/// Errors that can occur when interacting with the Hex API.
///
/// ## Variants
///
/// - `RequestError`: Network or HTTP error
/// - `ParseError`: Failed to parse API response JSON
/// - `NotFound`: Package doesn't exist on Hex
/// - `RateLimited`: Hit rate limit and all retries exhausted
/// - `NotAuthenticated`: Missing HEX_API_KEY environment variable
pub type HexError {
  /// Network or HTTP error during the request.
  RequestError(String)
  /// Failed to parse the JSON response from Hex.
  ParseError(String)
  /// Package not found on Hex.pm.
  NotFound(String)
  /// Rate limit exceeded after all retry attempts.
  RateLimited
  /// HEX_API_KEY environment variable not set.
  NotAuthenticated(String)
}

/// Check for Hex API authentication.
///
/// Uses the injected authenticator to get the API key. In production this
/// reads from the HEX_API_KEY environment variable. In tests with playback,
/// a dummy key is used since no real requests are made.
///
/// ## Arguments
///
/// - `dependencies`: Dependencies including authenticator and console
///
/// ## Returns
///
/// - `Ok(api_key)`: The API key to use for authentication
/// - `Error(message)`: Detailed instructions on how to set up authentication
///
/// ## Example
///
/// ```gleam
/// let dependencies = deps.production()
/// case hex_client.check_authentication(dependencies) {
///   Ok(key) -> dependencies.console.println("Authenticated!")
///   Error(message) -> dependencies.console.println(message)
/// }
/// ```
pub fn check_authentication(dependencies: Dependencies) -> Result(String, String) {
  case dependencies.auth.get_hex_api_key() {
    Ok(key) -> {
      dependencies.console.println("✓ Using HEX_API_KEY")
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

/// Fetch all available versions for a package from Hex.pm.
///
/// This function:
/// 1. Verifies HEX_API_KEY authentication
/// 2. Fetches the package info from Hex.pm API
/// 3. Filters out retired versions
/// 4. Returns versions sorted in ascending order
///
/// Automatically retries on rate limit errors (up to 3 times with 61s waits).
///
/// ## Arguments
///
/// - `package_name`: The name of the package on hex.pm
/// - `deps`: Dependencies for HTTP requests and console output
///
/// ## Returns
///
/// - `Ok(HexResult)`: Package info with list of available versions
/// - `Error(HexError)`: What went wrong
///
/// ## Example
///
/// ```gleam
/// let deps = deps.production()
/// case hex_client.fetch_versions("gleam_json", dependencies) {
///   Ok(result) -> {
///     // result.versions is sorted ascending (oldest first)
///     let newest = list.last(result.versions)
///   }
///   Error(hex_client.NotFound(_)) -> {
///     dependencies.console.println("Package not found!")
///   }
///   Error(_) -> {
///     dependencies.console.println("Failed to fetch")
///   }
/// }
/// ```
pub fn fetch_versions(
  package_name: String,
  dependencies: Dependencies,
) -> Result(HexResult, HexError) {
  case check_authentication(dependencies) {
    Ok(api_key) -> fetch_versions_authenticated(package_name, api_key, dependencies)
    Error(error_message) -> Error(NotAuthenticated(error_message))
  }
}

/// Fetch versions with authentication.
fn fetch_versions_authenticated(
  package_name: String,
  api_key: String,
  dependencies: Dependencies,
) -> Result(HexResult, HexError) {
  fetch_versions_with_retry(package_name, api_key, 0, dependencies)
}

/// Internal: fetch with retry logic.
fn fetch_versions_with_retry(
  package_name: String,
  api_key: String,
  attempt: Int,
  dependencies: Dependencies,
) -> Result(HexResult, HexError) {
  let request =
    HttpRequest(
      method: http.Get,
      scheme: http.Https,
      host: "hex.pm",
      path: "/api/packages/" <> package_name,
      headers: [
        #("accept", "application/json"),
        #("user-agent", "dream_rangefinder/0.1.0"),
        #("authorization", api_key),
      ],
      body: "",
      timeout_ms: 30_000,
    )

  case dependencies.http.send(request) {
    Ok(body) -> parse_hex_response(package_name, body, dependencies.console)
    Error(error_message) ->
      handle_fetch_error(package_name, error_message, api_key, attempt, dependencies)
  }
}

/// Handle errors from fetch_versions HTTP requests.
fn handle_fetch_error(
  package_name: String,
  error_message: String,
  api_key: String,
  attempt: Int,
  dependencies: Dependencies,
) -> Result(HexResult, HexError) {
  case string.contains(error_message, "404") {
    True -> Error(NotFound("Package not found: " <> package_name))
    False -> handle_possible_rate_limit(package_name, error_message, api_key, attempt, dependencies)
  }
}

/// Handle possible rate limit error.
fn handle_possible_rate_limit(
  package_name: String,
  error_message: String,
  api_key: String,
  attempt: Int,
  dependencies: Dependencies,
) -> Result(HexResult, HexError) {
  let is_rate_limited =
    string.contains(error_message, "429")
    || string.contains(error_message, "rate")
    || string.contains(error_message, "Too Many")
  case is_rate_limited {
    True -> handle_rate_limit(package_name, api_key, attempt, dependencies)
    False -> Error(RequestError("Request failed: " <> error_message))
  }
}

/// Handle rate limit by waiting and retrying.
fn handle_rate_limit(
  package_name: String,
  api_key: String,
  attempt: Int,
  dependencies: Dependencies,
) -> Result(HexResult, HexError) {
  case attempt < max_retries {
    True -> {
      let wait_seconds = rate_limit_wait_ms / 1000
      dependencies.console.println(
        "    ⏳ Rate limited! Waiting "
        <> int.to_string(wait_seconds)
        <> "s for window reset (attempt "
        <> int.to_string(attempt + 1)
        <> "/"
        <> int.to_string(max_retries)
        <> ")...",
      )
      process.sleep(rate_limit_wait_ms)
      fetch_versions_with_retry(package_name, api_key, attempt + 1, dependencies)
    }
    False -> Error(RateLimited)
  }
}

/// A release from Hex API.
type HexRelease {
  HexRelease(version: String, retired: Bool)
}

/// Parse the JSON response from Hex API, filtering out retired versions.
fn parse_hex_response(
  package_name: String,
  body: String,
  console: Console,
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
          console.println(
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

/// Parse a single release from dynamic data.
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

/// Filter releases to only non-retired ones.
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

/// Extract version objects from releases.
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

/// Fetch versions for multiple packages.
///
/// Fetches versions for each package in sequence. Suitable for batch operations
/// but note that it doesn't add delays between requests (use `jobs.fetch_versions`
/// for rate-limited batch fetching).
///
/// ## Arguments
///
/// - `package_names`: List of package names to fetch
///
/// ## Returns
///
/// A list of tuples containing the package name and its fetch result.
///
/// ## Example
///
/// ```gleam
/// let deps = deps.production()
/// let results = hex_client.fetch_all_versions(["gleam_stdlib", "gleam_json"], dependencies)
/// list.each(results, fn(result) {
///   let #(name, fetch_result) = result
///   case fetch_result {
///     Ok(hex_result) -> dependencies.console.println(name <> ": " <> int.to_string(list.length(hex_result.versions)))
///     Error(_) -> dependencies.console.println(name <> ": failed")
///   }
/// })
/// ```
pub fn fetch_all_versions(
  package_names: List(String),
  dependencies: Dependencies,
) -> List(#(String, Result(HexResult, HexError))) {
  fetch_all_versions_loop(package_names, [], dependencies)
}

/// Loop helper for fetching all versions.
fn fetch_all_versions_loop(
  remaining: List(String),
  accumulator: List(#(String, Result(HexResult, HexError))),
  dependencies: Dependencies,
) -> List(#(String, Result(HexResult, HexError))) {
  case remaining {
    [] -> list.reverse(accumulator)
    [name, ..rest] -> {
      dependencies.console.println("Fetching versions for: " <> name)
      let result = #(name, fetch_versions(name, dependencies))
      fetch_all_versions_loop(rest, [result, ..accumulator], dependencies)
    }
  }
}

/// Helper to get just the version list from a HexResult.
///
/// ## Arguments
///
/// - `result`: The HexResult to extract versions from
///
/// ## Returns
///
/// The list of versions.
///
/// ## Example
///
/// ```gleam
/// case hex_client.fetch_versions("gleam_stdlib") {
///   Ok(result) -> {
///     let versions = hex_client.get_versions(result)
///     // Use versions...
///   }
///   Error(_) -> []
/// }
/// ```
pub fn get_versions(result: HexResult) -> List(Version) {
  result.versions
}

/// A dependency requirement from a package release.
///
/// Represents what version constraint one package places on another.
///
/// ## Fields
///
/// - `name`: The name of the required dependency
/// - `constraint`: The version constraint (e.g., ">= 0.34.0 and < 2.0.0")
///
/// ## Example
///
/// ```gleam
/// // If gleam_json 1.0.0 requires gleam_stdlib >= 0.34.0
/// Requirement(name: "gleam_stdlib", constraint: ">= 0.34.0 and < 2.0.0")
/// ```
pub type Requirement {
  Requirement(name: String, constraint: String)
}

/// Fetch the requirements (dependencies) for a specific package version.
///
/// This is used to build the constraint matrix - understanding what each
/// package requires of its dependencies.
///
/// ## Arguments
///
/// - `package_name`: The package to fetch requirements for
/// - `package_version`: The specific version to check
/// - `deps`: Dependencies for HTTP requests and console output
///
/// ## Returns
///
/// - `Ok(requirements)`: List of dependencies this version requires
/// - `Error(HexError)`: What went wrong
///
/// ## Example
///
/// ```gleam
/// let deps = deps.production()
/// case hex_client.fetch_requirements("gleam_json", Version(1, 0, 0), dependencies) {
///   Ok(requirements) -> {
///     list.each(requirements, fn(requirement) {
///       dependencies.console.println(requirement.name <> ": " <> requirement.constraint)
///     })
///   }
///   Error(_) -> dependencies.console.println("Failed to fetch requirements")
/// }
/// ```
pub fn fetch_requirements(
  package_name: String,
  package_version: Version,
  dependencies: Dependencies,
) -> Result(List(Requirement), HexError) {
  case check_authentication(dependencies) {
    Ok(api_key) ->
      fetch_requirements_authenticated(package_name, package_version, api_key, dependencies)
    Error(error_message) -> Error(NotAuthenticated(error_message))
  }
}

/// Fetch requirements with authentication.
fn fetch_requirements_authenticated(
  package_name: String,
  package_version: Version,
  api_key: String,
  dependencies: Dependencies,
) -> Result(List(Requirement), HexError) {
  fetch_requirements_with_retry(package_name, package_version, api_key, 0, dependencies)
}

/// Internal: fetch requirements with retry logic.
fn fetch_requirements_with_retry(
  package_name: String,
  package_version: Version,
  api_key: String,
  attempt: Int,
  dependencies: Dependencies,
) -> Result(List(Requirement), HexError) {
  let version_str = version.to_string(package_version)

  let request =
    HttpRequest(
      method: http.Get,
      scheme: http.Https,
      host: "hex.pm",
      path: "/api/packages/" <> package_name <> "/releases/" <> version_str,
      headers: [
        #("accept", "application/json"),
        #("user-agent", "dream_rangefinder/0.1.0"),
        #("authorization", api_key),
      ],
      body: "",
      timeout_ms: 30_000,
    )

  case dependencies.http.send(request) {
    Ok(body) -> parse_requirements_response(body)
    Error(error_message) ->
      handle_requirements_error(
        package_name,
        package_version,
        error_message,
        api_key,
        attempt,
        dependencies,
      )
  }
}

/// Handle errors from fetch_requirements HTTP requests.
fn handle_requirements_error(
  package_name: String,
  package_version: Version,
  error_message: String,
  api_key: String,
  attempt: Int,
  dependencies: Dependencies,
) -> Result(List(Requirement), HexError) {
  let version_str = version.to_string(package_version)
  case string.contains(error_message, "404") {
    True ->
      Error(NotFound(
        "Release not found: " <> package_name <> "@" <> version_str,
      ))
    False ->
      handle_requirements_rate_limit(
        package_name,
        package_version,
        error_message,
        api_key,
        attempt,
        dependencies,
      )
  }
}

/// Handle possible rate limit error for requirements fetch.
fn handle_requirements_rate_limit(
  package_name: String,
  package_version: Version,
  error_message: String,
  api_key: String,
  attempt: Int,
  dependencies: Dependencies,
) -> Result(List(Requirement), HexError) {
  let is_rate_limited =
    string.contains(error_message, "429")
    || string.contains(error_message, "rate")
    || string.contains(error_message, "Too Many")
  case is_rate_limited {
    True ->
      retry_requirements_after_rate_limit(
        package_name,
        package_version,
        api_key,
        attempt,
        dependencies,
      )
    False -> Error(RequestError("Request failed: " <> error_message))
  }
}

/// Retry requirements fetch after rate limit wait.
fn retry_requirements_after_rate_limit(
  package_name: String,
  package_version: Version,
  api_key: String,
  attempt: Int,
  dependencies: Dependencies,
) -> Result(List(Requirement), HexError) {
  case attempt < max_retries {
    True -> {
      let wait_seconds = rate_limit_wait_ms / 1000
      dependencies.console.println(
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
        dependencies,
      )
    }
    False -> Error(RateLimited)
  }
}

/// Parse the requirements from a release response.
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

/// Convert dict entries to Requirement types.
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

/// Extract the minimum version from a constraint string.
///
/// Parses common constraint formats to extract the minimum required version:
///
/// - `">= 1.0.0"` → `Ok(Version(1, 0, 0))`
/// - `">= 1.0.0 and < 2.0.0"` → `Ok(Version(1, 0, 0))`
/// - `"~> 1.0"` → `Ok(Version(1, 0, 0))`
/// - `"== 1.0.0"` → `Ok(Version(1, 0, 0))`
///
/// ## Arguments
///
/// - `constraint`: The version constraint string from a package
///
/// ## Returns
///
/// - `Ok(Version)`: The extracted minimum version
/// - `Error(String)`: Could not parse the constraint format
///
/// ## Example
///
/// ```gleam
/// hex_client.extract_minimum_version(">= 0.34.0 and < 1.0.0")
/// // -> Ok(Version(0, 34, 0))
///
/// hex_client.extract_minimum_version("~> 2.0")
/// // -> Ok(Version(2, 0, 0))
/// ```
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
