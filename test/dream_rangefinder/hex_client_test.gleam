//// Tests for the hex_client module.
////
//// Uses dream_http_client recorder in playback mode with injectable
//// authentication to provide deterministic HTTP responses from fixtures.
////
//// To update recordings, set HEX_API_KEY and run:
//// ```bash
//// gleam run -m test/record_hex_fixtures
//// ```

import dream_rangefinder/deps
import dream_rangefinder/hex_client
import dream_rangefinder/version.{Version}
import dream_test/assertions/should.{
  be_error, be_ok, equal, or_fail_with, should,
}
import dream_test/unit.{describe, it}
import gleam/list

pub fn tests() {
  describe("hex_client", [
    describe("extract_minimum_version", [
      it("parses >= X.Y.Z format", fn() {
        let result = hex_client.extract_minimum_version(">= 1.0.0")

        result
        |> should()
        |> be_ok()
        |> equal(Version(1, 0, 0))
        |> or_fail_with("Should parse >= 1.0.0")
      }),
      it("parses >= X.Y.Z and < A.B.C format", fn() {
        let result = hex_client.extract_minimum_version(">= 0.34.0 and < 2.0.0")

        result
        |> should()
        |> be_ok()
        |> equal(Version(0, 34, 0))
        |> or_fail_with("Should extract 0.34.0 from range constraint")
      }),
      it("parses ~> X.Y.Z format", fn() {
        let result = hex_client.extract_minimum_version("~> 2.0.0")

        result
        |> should()
        |> be_ok()
        |> equal(Version(2, 0, 0))
        |> or_fail_with("Should parse pessimistic constraint")
      }),
      it("parses == X.Y.Z format", fn() {
        let result = hex_client.extract_minimum_version("== 1.5.0")

        result
        |> should()
        |> be_ok()
        |> equal(Version(1, 5, 0))
        |> or_fail_with("Should parse exact version constraint")
      }),
      it("parses ~> X.Y format (two-part pessimistic)", fn() {
        let result = hex_client.extract_minimum_version("~> 1.5")

        result
        |> should()
        |> be_ok()
        |> equal(Version(1, 5, 0))
        |> or_fail_with("Should parse two-part pessimistic constraint")
      }),
      it("returns error for unparseable constraint", fn() {
        let result = hex_client.extract_minimum_version("invalid constraint")

        result
        |> should()
        |> be_error()
        |> or_fail_with("Should return error for invalid input")
      }),
      it("returns error for less than constraint only", fn() {
        let result = hex_client.extract_minimum_version("< 2.0.0")

        result
        |> should()
        |> be_error()
        |> or_fail_with("Should return error for < constraint with no minimum")
      }),
    ]),
    describe("get_versions", [
      it("extracts version list from HexResult", fn() {
        let hex_result =
          hex_client.HexResult(package_name: "my_package", versions: [
            Version(1, 0, 0),
            Version(2, 0, 0),
          ])

        let versions = hex_client.get_versions(hex_result)

        list.length(versions)
        |> should()
        |> equal(2)
        |> or_fail_with("Should extract both versions")
      }),
      it("extracts empty list from HexResult with no versions", fn() {
        let hex_result =
          hex_client.HexResult(package_name: "empty_package", versions: [])

        let versions = hex_client.get_versions(hex_result)

        list.length(versions)
        |> should()
        |> equal(0)
        |> or_fail_with("Should extract empty list")
      }),
      it("preserves version order from HexResult", fn() {
        let hex_result =
          hex_client.HexResult(package_name: "ordered_package", versions: [
            Version(1, 0, 0),
            Version(3, 0, 0),
            Version(2, 0, 0),
          ])

        let versions = hex_client.get_versions(hex_result)

        case versions {
          [first, second, third] -> {
            first
            |> should()
            |> equal(Version(1, 0, 0))
            |> or_fail_with("First should be 1.0.0")

            second
            |> should()
            |> equal(Version(3, 0, 0))
            |> or_fail_with("Second should be 3.0.0")

            third
            |> should()
            |> equal(Version(2, 0, 0))
            |> or_fail_with("Third should be 2.0.0")
          }
          _ -> {
            0
            |> should()
            |> equal(3)
            |> or_fail_with("Should have 3 versions")
          }
        }
      }),
    ]),
    describe("HexResult constructor", [
      it("stores package name correctly", fn() {
        let result =
          hex_client.HexResult(package_name: "gleam_json", versions: [])

        result.package_name
        |> should()
        |> equal("gleam_json")
        |> or_fail_with("Should store package name")
      }),
      it("stores versions correctly", fn() {
        let versions = [Version(1, 0, 0), Version(2, 0, 0)]
        let result =
          hex_client.HexResult(package_name: "test_pkg", versions: versions)

        list.length(result.versions)
        |> should()
        |> equal(2)
        |> or_fail_with("Should store versions")
      }),
    ]),
    describe("Requirement constructor", [
      it("stores name correctly", fn() {
        let req =
          hex_client.Requirement(
            name: "gleam_stdlib",
            constraint: ">= 0.34.0 and < 2.0.0",
          )

        req.name
        |> should()
        |> equal("gleam_stdlib")
        |> or_fail_with("Should store dependency name")
      }),
      it("stores constraint correctly", fn() {
        let req =
          hex_client.Requirement(
            name: "gleam_stdlib",
            constraint: ">= 0.34.0 and < 2.0.0",
          )

        req.constraint
        |> should()
        |> equal(">= 0.34.0 and < 2.0.0")
        |> or_fail_with("Should store constraint string")
      }),
    ]),
    describe("HexError variants", [
      it("creates RequestError with message", fn() {
        let hex_client.RequestError(msg) =
          hex_client.RequestError("Connection refused")

        msg
        |> should()
        |> equal("Connection refused")
        |> or_fail_with("Should contain error message")
      }),
      it("creates ParseError with message", fn() {
        let hex_client.ParseError(msg) = hex_client.ParseError("Invalid JSON")

        msg
        |> should()
        |> equal("Invalid JSON")
        |> or_fail_with("Should contain error message")
      }),
      it("creates NotFound with message", fn() {
        let hex_client.NotFound(msg) =
          hex_client.NotFound("Package not found: foo")

        msg
        |> should()
        |> equal("Package not found: foo")
        |> or_fail_with("Should contain error message")
      }),
      it("creates NotAuthenticated with message", fn() {
        let hex_client.NotAuthenticated(msg) =
          hex_client.NotAuthenticated("Missing API key")

        msg
        |> should()
        |> equal("Missing API key")
        |> or_fail_with("Should contain error message")
      }),
    ]),
    describe("fetch_versions (with playback)", [
      it("returns package versions from recorded response", fn() {
        let assert Ok(dependencies) =
          deps.with_http_playback("test/fixtures/hex_recordings")

        let result = hex_client.fetch_versions("gleam_json", dependencies)

        case result {
          Ok(hex_result) -> {
            hex_result.package_name
            |> should()
            |> equal("gleam_json")
            |> or_fail_with("Package name should be gleam_json")
          }
          Error(error) -> {
            False
            |> should()
            |> equal(True)
            |> or_fail_with("Unexpected error: " <> error_to_string(error))
          }
        }
      }),
      it("returns versions sorted ascending", fn() {
        let assert Ok(dependencies) =
          deps.with_http_playback("test/fixtures/hex_recordings")

        let result = hex_client.fetch_versions("gleam_json", dependencies)

        case result {
          Ok(hex_result) -> {
            case hex_result.versions {
              [first, ..] -> {
                first
                |> should()
                |> equal(Version(0, 4, 0))
                |> or_fail_with("First version should be 0.4.0")
              }
              [] -> {
                False
                |> should()
                |> equal(True)
                |> or_fail_with("Versions should not be empty")
              }
            }
          }
          Error(error) -> {
            False
            |> should()
            |> equal(True)
            |> or_fail_with("Unexpected error: " <> error_to_string(error))
          }
        }
      }),
      it("filters retired versions", fn() {
        let assert Ok(dependencies) =
          deps.with_http_playback("test/fixtures/hex_recordings")

        let result =
          hex_client.fetch_versions("package_with_retired", dependencies)

        case result {
          Ok(hex_result) -> {
            list.length(hex_result.versions)
            |> should()
            |> equal(2)
            |> or_fail_with("Should filter out retired version")
          }
          Error(error) -> {
            False
            |> should()
            |> equal(True)
            |> or_fail_with("Unexpected error: " <> error_to_string(error))
          }
        }
      }),
    ]),
    describe("fetch_requirements (with playback)", [
      it("returns requirements for package version", fn() {
        let assert Ok(dependencies) =
          deps.with_http_playback("test/fixtures/hex_recordings")

        let result =
          hex_client.fetch_requirements(
            "gleam_json",
            Version(1, 0, 0),
            dependencies,
          )

        case result {
          Ok(requirements) -> {
            list.length(requirements)
            |> should()
            |> equal(1)
            |> or_fail_with("gleam_json 1.0.0 has 1 requirement")
          }
          Error(error) -> {
            False
            |> should()
            |> equal(True)
            |> or_fail_with("Unexpected error: " <> error_to_string(error))
          }
        }
      }),
    ]),
  ])
}

fn error_to_string(error: hex_client.HexError) -> String {
  case error {
    hex_client.RequestError(msg) -> "RequestError: " <> msg
    hex_client.ParseError(msg) -> "ParseError: " <> msg
    hex_client.NotFound(msg) -> "NotFound: " <> msg
    hex_client.RateLimited -> "RateLimited"
    hex_client.NotAuthenticated(msg) -> "NotAuthenticated: " <> msg
  }
}
