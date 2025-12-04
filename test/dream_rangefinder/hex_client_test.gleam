//// Tests for the hex_client module.
////
//// These tests focus on the parsing and error handling logic.
//// HTTP-level integration tests require recorded fixtures.

import dream_rangefinder/hex_client
import dream_rangefinder/version.{Version}
import dream_test/assertions/should.{
  be_error, be_ok, equal, or_fail_with, should,
}
import dream_test/unit.{describe, it}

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
        let result = hex_client.extract_minimum_version("== 1.2.3")

        result
        |> should()
        |> be_ok()
        |> equal(Version(1, 2, 3))
        |> or_fail_with("Should parse exact version constraint")
      }),
      it("parses bare version X.Y.Z format", fn() {
        let result = hex_client.extract_minimum_version("3.0.0")

        result
        |> should()
        |> be_ok()
        |> equal(Version(3, 0, 0))
        |> or_fail_with("Should parse bare version")
      }),
      it("returns error for empty constraint", fn() {
        let result = hex_client.extract_minimum_version("")

        result
        |> should()
        |> be_error()
        |> or_fail_with("Should error on empty constraint")
      }),
      it("returns error for invalid constraint", fn() {
        let result = hex_client.extract_minimum_version("not a version")

        result
        |> should()
        |> be_error()
        |> or_fail_with("Should error on invalid constraint")
      }),
      it("parses ~> X.Y format (minor)", fn() {
        let result = hex_client.extract_minimum_version("~> 1.0")

        result
        |> should()
        |> be_ok()
        |> equal(Version(1, 0, 0))
        |> or_fail_with("Should parse pessimistic minor constraint")
      }),
      it("parses complex constraint >= and <", fn() {
        let result = hex_client.extract_minimum_version(">= 1.2.0 and < 1.5.0")

        result
        |> should()
        |> be_ok()
        |> equal(Version(1, 2, 0))
        |> or_fail_with("Should extract minimum from complex constraint")
      }),
    ]),
    describe("HexError variants", [
      it("creates RateLimited", fn() {
        // RateLimited is a simple constructor with no fields
        let _error = hex_client.RateLimited

        True
        |> should()
        |> equal(True)
        |> or_fail_with("Should be able to construct RateLimited")
      }),
      it("creates NotFound with package name", fn() {
        let hex_client.NotFound(name) = hex_client.NotFound("gleam_json")

        name
        |> should()
        |> equal("gleam_json")
        |> or_fail_with("Should contain package name")
      }),
      it("creates RequestError with message", fn() {
        let hex_client.RequestError(msg) =
          hex_client.RequestError("Connection failed")

        msg
        |> should()
        |> equal("Connection failed")
        |> or_fail_with("Should contain error message")
      }),
      it("creates ParseError with message", fn() {
        let hex_client.ParseError(msg) = hex_client.ParseError("Invalid JSON")

        msg
        |> should()
        |> equal("Invalid JSON")
        |> or_fail_with("Should contain error message")
      }),
    ]),
    describe("get_versions", [
      it("returns versions from HexResult", fn() {
        let result =
          hex_client.HexResult(package_name: "test", versions: [
            Version(1, 0, 0),
            Version(2, 0, 0),
          ])

        hex_client.get_versions(result)
        |> should()
        |> equal([Version(1, 0, 0), Version(2, 0, 0)])
        |> or_fail_with("Should return versions list")
      }),
      it("returns empty list for empty HexResult", fn() {
        let result = hex_client.HexResult(package_name: "test", versions: [])

        hex_client.get_versions(result)
        |> should()
        |> equal([])
        |> or_fail_with("Should return empty list")
      }),
    ]),
  ])
}
