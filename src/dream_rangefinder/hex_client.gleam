//// HTTP client for fetching package information from the Hex.pm API.
////
//// This module provides functions to interact with hex.pm, the Erlang/Elixir
//// package repository, to fetch package versions and dependency requirements.
////
//// ## HTTP Client
////
//// All functions accept a pre-configured `client.ClientRequest` from
//// `dream_http_client`. The caller is responsible for:
////
//// - Setting the scheme (https)
//// - Setting the host (hex.pm)
//// - Adding authentication headers
//// - Optionally attaching a recorder for testing
////
//// This design allows full control over HTTP behavior, including recording
//// and playback for deterministic tests.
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
//// import dream_http_client/client
//// import dream_rangefinder/hex_client
//// import dream_rangefinder/types
//// import gleam/http
////
//// let http_client = client.new
////   |> client.scheme(http.Https)
////   |> client.host("hex.pm")
////   |> client.add_header("authorization", api_key)
////
//// let console = types.production_console()
////
//// case hex_client.fetch_versions("gleam_stdlib", http_client, console) {
////   Ok(result) -> console.println("Found versions!")
////   Error(hex_client.RateLimited) -> console.println("Rate limited!")
////   Error(_) -> console.println("Error")
//// }
//// ```

import dream_http_client/client.{type ClientRequest}
import dream_rangefinder/types.{type Console}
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
/// - `versions`: List of available versions, sorted ascending (oldest first)
///
/// ## Example
///
/// ```gleam
/// case hex_client.fetch_versions("gleam_stdlib", http_client, console) {
///   Ok(result) -> {
///     console.println("Package: " <> result.package_name)
///     // result.versions is sorted oldest to newest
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
pub type HexError {
  /// Network or HTTP error during the request.
  RequestError(String)
  /// Failed to parse the JSON response from Hex.
  ParseError(String)
  /// Package not found on Hex.pm.
  NotFound(String)
  /// Rate limit exceeded after all retry attempts.
  RateLimited
}

/// Fetch all available versions for a package from Hex.pm.
///
/// This function:
/// 1. Fetches the package info from Hex.pm API
/// 2. Filters out retired versions
/// 3. Returns versions sorted in ascending order
///
/// Automatically retries on rate limit errors (up to 3 times with 61s waits).
///
/// ## Arguments
///
/// - `package_name`: The name of the package on hex.pm
/// - `http_client`: Pre-configured HTTP client with auth headers
/// - `console`: Console for progress output
///
/// ## Returns
///
/// - `Ok(HexResult)`: Package info with list of available versions
/// - `Error(HexError)`: What went wrong
///
/// ## Example
///
/// ```gleam
/// import dream_http_client/client
/// import gleam/http
///
/// let http_client = client.new
///   |> client.scheme(http.Https)
///   |> client.host("hex.pm")
///   |> client.add_header("authorization", api_key)
///
/// case hex_client.fetch_versions("gleam_json", http_client, console) {
///   Ok(result) -> {
///     // result.versions is sorted ascending (oldest first)
///     let newest = list.last(result.versions)
///   }
///   Error(hex_client.NotFound(_)) -> {
///     console.println("Package not found!")
///   }
///   Error(_) -> {
///     console.println("Failed to fetch")
///   }
/// }
/// ```
pub fn fetch_versions(
  package_name: String,
  http_client: ClientRequest,
  console: Console,
) -> Result(HexResult, HexError) {
  fetch_versions_with_retry(package_name, http_client, console, 0)
}

fn fetch_versions_with_retry(
  package_name: String,
  http_client: ClientRequest,
  console: Console,
  attempt: Int,
) -> Result(HexResult, HexError) {
  let request_result =
    http_client
    |> client.method(http.Get)
    |> client.path("/api/packages/" <> package_name)
    |> client.add_header("accept", "application/json")
    |> client.add_header("user-agent", "dream_rangefinder/0.1.0")
    |> client.timeout(30_000)
    |> client.send()

  handle_versions_response(
    package_name,
    request_result,
    http_client,
    console,
    attempt,
  )
}

fn handle_versions_response(
  package_name: String,
  request_result: Result(String, String),
  http_client: ClientRequest,
  console: Console,
  attempt: Int,
) -> Result(HexResult, HexError) {
  case request_result {
    Ok(body) -> parse_hex_response(package_name, body, console)
    Error(error_message) ->
      handle_versions_error(
        package_name,
        error_message,
        http_client,
        console,
        attempt,
      )
  }
}

fn handle_versions_error(
  package_name: String,
  error_message: String,
  http_client: ClientRequest,
  console: Console,
  attempt: Int,
) -> Result(HexResult, HexError) {
  case string.contains(error_message, "404") {
    True -> Error(NotFound("Package not found: " <> package_name))
    False ->
      check_versions_rate_limit(
        package_name,
        error_message,
        http_client,
        console,
        attempt,
      )
  }
}

fn check_versions_rate_limit(
  package_name: String,
  error_message: String,
  http_client: ClientRequest,
  console: Console,
  attempt: Int,
) -> Result(HexResult, HexError) {
  case is_rate_limit_error(error_message) {
    True ->
      retry_versions_after_rate_limit(
        package_name,
        http_client,
        console,
        attempt,
      )
    False -> Error(RequestError("Request failed: " <> error_message))
  }
}

fn retry_versions_after_rate_limit(
  package_name: String,
  http_client: ClientRequest,
  console: Console,
  attempt: Int,
) -> Result(HexResult, HexError) {
  case attempt < max_retries {
    True -> {
      print_rate_limit_message(console, attempt)
      process.sleep(rate_limit_wait_ms)
      fetch_versions_with_retry(package_name, http_client, console, attempt + 1)
    }
    False -> Error(RateLimited)
  }
}

/// A release from Hex API.
type HexRelease {
  HexRelease(version: String, retired: Bool)
}

fn parse_hex_response(
  package_name: String,
  body: String,
  console: Console,
) -> Result(HexResult, HexError) {
  let decoder = decode.at(["releases"], decode.list(decode.dynamic))

  case json.parse(body, decoder) {
    Ok(release_dynamics) ->
      build_hex_result(package_name, release_dynamics, console)
    Error(error) ->
      Error(ParseError(
        "Failed to parse Hex response: " <> string.inspect(error),
      ))
  }
}

fn build_hex_result(
  package_name: String,
  release_dynamics: List(dynamic.Dynamic),
  console: Console,
) -> Result(HexResult, HexError) {
  let releases = list.filter_map(release_dynamics, parse_single_release)
  let non_retired = filter_non_retired_releases(releases, [])
  let retired_count = list.length(releases) - list.length(non_retired)

  print_retired_count_if_any(console, retired_count)

  let versions =
    extract_versions_from_releases([], non_retired)
    |> version.sort_ascending

  Ok(HexResult(package_name: package_name, versions: versions))
}

fn print_retired_count_if_any(console: Console, retired_count: Int) -> Nil {
  case retired_count > 0 {
    True ->
      console.println(
        "    (skipped " <> int.to_string(retired_count) <> " retired versions)",
      )
    False -> Nil
  }
}

fn parse_single_release(dyn: dynamic.Dynamic) -> Result(HexRelease, Nil) {
  let version_decoder = decode.at(["version"], decode.string)
  let version_result = decode.run(dyn, version_decoder)

  let retired_decoder = decode.at(["retired"], decode.dynamic)
  let retired_result = decode.run(dyn, retired_decoder)

  build_release_from_decoded(version_result, retired_result)
}

fn build_release_from_decoded(
  version_result: Result(String, List(decode.DecodeError)),
  retired_result: Result(dynamic.Dynamic, List(decode.DecodeError)),
) -> Result(HexRelease, Nil) {
  case version_result {
    Ok(version_string) -> {
      let is_retired = result.is_ok(retired_result)
      Ok(HexRelease(version: version_string, retired: is_retired))
    }
    Error(_) -> Error(Nil)
  }
}

fn filter_non_retired_releases(
  remaining: List(HexRelease),
  accumulator: List(HexRelease),
) -> List(HexRelease) {
  case remaining {
    [] -> list.reverse(accumulator)
    [release, ..rest] -> {
      let updated_accumulator = add_if_not_retired(release, accumulator)
      filter_non_retired_releases(rest, updated_accumulator)
    }
  }
}

fn add_if_not_retired(
  release: HexRelease,
  accumulator: List(HexRelease),
) -> List(HexRelease) {
  case release.retired {
    True -> accumulator
    False -> [release, ..accumulator]
  }
}

fn extract_versions_from_releases(
  accumulator: List(Version),
  remaining: List(HexRelease),
) -> List(Version) {
  case remaining {
    [] -> list.reverse(accumulator)
    [release, ..rest] -> {
      let updated_accumulator = add_parsed_version(release, accumulator)
      extract_versions_from_releases(updated_accumulator, rest)
    }
  }
}

fn add_parsed_version(
  release: HexRelease,
  accumulator: List(Version),
) -> List(Version) {
  case version.parse(release.version) {
    Ok(parsed_version) -> [parsed_version, ..accumulator]
    Error(_) -> accumulator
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
/// - `http_client`: Pre-configured HTTP client with auth headers
/// - `console`: Console for progress output
///
/// ## Returns
///
/// A list of tuples containing the package name and its fetch result.
///
/// ## Example
///
/// ```gleam
/// let results = hex_client.fetch_all_versions(
///   ["gleam_stdlib", "gleam_json"],
///   http_client,
///   console,
/// )
/// list.each(results, fn(result) {
///   let #(name, fetch_result) = result
///   case fetch_result {
///     Ok(hex_result) -> console.println(name <> ": ok")
///     Error(_) -> console.println(name <> ": failed")
///   }
/// })
/// ```
pub fn fetch_all_versions(
  package_names: List(String),
  http_client: ClientRequest,
  console: Console,
) -> List(#(String, Result(HexResult, HexError))) {
  fetch_all_versions_loop(package_names, [], http_client, console)
}

fn fetch_all_versions_loop(
  remaining: List(String),
  accumulator: List(#(String, Result(HexResult, HexError))),
  http_client: ClientRequest,
  console: Console,
) -> List(#(String, Result(HexResult, HexError))) {
  case remaining {
    [] -> list.reverse(accumulator)
    [name, ..rest] -> {
      console.println("Fetching versions for: " <> name)
      let fetch_result = fetch_versions(name, http_client, console)
      let result = #(name, fetch_result)
      fetch_all_versions_loop(
        rest,
        [result, ..accumulator],
        http_client,
        console,
      )
    }
  }
}

/// Helper to get just the version list from a HexResult.
///
/// ## Arguments
///
/// - `hex_result`: The HexResult to extract versions from
///
/// ## Returns
///
/// The list of versions.
///
/// ## Example
///
/// ```gleam
/// case hex_client.fetch_versions("gleam_stdlib", http_client, console) {
///   Ok(hex_result) -> {
///     let versions = hex_client.get_versions(hex_result)
///     // Use versions...
///   }
///   Error(_) -> []
/// }
/// ```
pub fn get_versions(hex_result: HexResult) -> List(Version) {
  hex_result.versions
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
/// - `http_client`: Pre-configured HTTP client with auth headers
/// - `console`: Console for progress output
///
/// ## Returns
///
/// - `Ok(requirements)`: List of dependencies this version requires
/// - `Error(HexError)`: What went wrong
///
/// ## Example
///
/// ```gleam
/// case hex_client.fetch_requirements("gleam_json", version, http_client, console) {
///   Ok(requirements) -> {
///     list.each(requirements, fn(requirement) {
///       console.println(requirement.name <> ": " <> requirement.constraint)
///     })
///   }
///   Error(_) -> console.println("Failed to fetch requirements")
/// }
/// ```
pub fn fetch_requirements(
  package_name: String,
  package_version: Version,
  http_client: ClientRequest,
  console: Console,
) -> Result(List(Requirement), HexError) {
  fetch_requirements_with_retry(
    package_name,
    package_version,
    http_client,
    console,
    0,
  )
}

fn fetch_requirements_with_retry(
  package_name: String,
  package_version: Version,
  http_client: ClientRequest,
  console: Console,
  attempt: Int,
) -> Result(List(Requirement), HexError) {
  let version_string = version.to_string(package_version)
  let path = "/api/packages/" <> package_name <> "/releases/" <> version_string

  let request_result =
    http_client
    |> client.method(http.Get)
    |> client.path(path)
    |> client.add_header("accept", "application/json")
    |> client.add_header("user-agent", "dream_rangefinder/0.1.0")
    |> client.timeout(30_000)
    |> client.send()

  handle_requirements_response(
    package_name,
    package_version,
    request_result,
    http_client,
    console,
    attempt,
  )
}

fn handle_requirements_response(
  package_name: String,
  package_version: Version,
  request_result: Result(String, String),
  http_client: ClientRequest,
  console: Console,
  attempt: Int,
) -> Result(List(Requirement), HexError) {
  case request_result {
    Ok(body) -> parse_requirements_response(body)
    Error(error_message) ->
      handle_requirements_error(
        package_name,
        package_version,
        error_message,
        http_client,
        console,
        attempt,
      )
  }
}

fn handle_requirements_error(
  package_name: String,
  package_version: Version,
  error_message: String,
  http_client: ClientRequest,
  console: Console,
  attempt: Int,
) -> Result(List(Requirement), HexError) {
  let version_string = version.to_string(package_version)
  case string.contains(error_message, "404") {
    True ->
      Error(NotFound(
        "Release not found: " <> package_name <> "@" <> version_string,
      ))
    False ->
      check_requirements_rate_limit(
        package_name,
        package_version,
        error_message,
        http_client,
        console,
        attempt,
      )
  }
}

fn check_requirements_rate_limit(
  package_name: String,
  package_version: Version,
  error_message: String,
  http_client: ClientRequest,
  console: Console,
  attempt: Int,
) -> Result(List(Requirement), HexError) {
  case is_rate_limit_error(error_message) {
    True ->
      retry_requirements_after_rate_limit(
        package_name,
        package_version,
        http_client,
        console,
        attempt,
      )
    False -> Error(RequestError("Request failed: " <> error_message))
  }
}

fn retry_requirements_after_rate_limit(
  package_name: String,
  package_version: Version,
  http_client: ClientRequest,
  console: Console,
  attempt: Int,
) -> Result(List(Requirement), HexError) {
  case attempt < max_retries {
    True -> {
      print_rate_limit_message(console, attempt)
      process.sleep(rate_limit_wait_ms)
      fetch_requirements_with_retry(
        package_name,
        package_version,
        http_client,
        console,
        attempt + 1,
      )
    }
    False -> Error(RateLimited)
  }
}

fn parse_requirements_response(
  body: String,
) -> Result(List(Requirement), HexError) {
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

// Shared helpers

fn is_rate_limit_error(error_message: String) -> Bool {
  string.contains(error_message, "429")
  || string.contains(error_message, "rate")
  || string.contains(error_message, "Too Many")
}

fn print_rate_limit_message(console: Console, attempt: Int) -> Nil {
  let wait_seconds = rate_limit_wait_ms / 1000
  console.println(
    "    ⏳ Rate limited! Waiting "
    <> int.to_string(wait_seconds)
    <> "s for window reset (attempt "
    <> int.to_string(attempt + 1)
    <> "/"
    <> int.to_string(max_retries)
    <> ")...",
  )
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
  let trimmed = string.trim(constraint)
  try_parse_gte_constraint(trimmed)
}

fn try_parse_gte_constraint(trimmed: String) -> Result(Version, String) {
  case string.split(trimmed, ">=") {
    [_, rest] -> parse_version_from_rest(rest)
    _ -> try_parse_pessimistic_constraint(trimmed)
  }
}

fn try_parse_pessimistic_constraint(trimmed: String) -> Result(Version, String) {
  case string.split(trimmed, "~>") {
    [_, rest] -> {
      let version_part = string.trim(rest)
      version.parse(version_part)
    }
    _ -> try_parse_exact_constraint(trimmed)
  }
}

fn try_parse_exact_constraint(trimmed: String) -> Result(Version, String) {
  case string.split(trimmed, "==") {
    [_, rest] -> {
      let version_part = string.trim(rest)
      version.parse(version_part)
    }
    _ -> Error("Could not extract minimum version from: " <> trimmed)
  }
}

fn parse_version_from_rest(rest: String) -> Result(Version, String) {
  let version_part =
    rest
    |> string.trim
    |> string.split(" ")
    |> list.first
    |> result.unwrap("")
    |> string.trim

  version.parse(version_part)
}
