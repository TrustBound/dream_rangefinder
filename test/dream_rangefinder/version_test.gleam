import dream_rangefinder/version.{Version}
import dream_test/assertions/should.{
  be_error, be_ok, equal, or_fail_with, should,
}
import dream_test/unit.{describe, it}
import gleam/order

pub fn tests() {
  describe("version", [
    describe("parse", [
      it("parses a standard three-part version", fn() {
        // Arrange
        let input = "1.2.3"

        // Act
        let result = version.parse(input)

        // Assert
        result
        |> should()
        |> be_ok()
        |> equal(Version(1, 2, 3))
        |> or_fail_with("Should parse 1.2.3 correctly")
      }),
      it("parses version with leading v prefix", fn() {
        // Arrange
        let input = "v1.2.3"

        // Act
        let result = version.parse(input)

        // Assert
        result
        |> should()
        |> be_ok()
        |> equal(Version(1, 2, 3))
        |> or_fail_with("Should strip v prefix and parse")
      }),
      it("parses version with whitespace", fn() {
        // Arrange
        let input = "  1.2.3  "

        // Act
        let result = version.parse(input)

        // Assert
        result
        |> should()
        |> be_ok()
        |> equal(Version(1, 2, 3))
        |> or_fail_with("Should trim whitespace and parse")
      }),
      it("parses two-part version with implicit patch zero", fn() {
        // Arrange
        let input = "1.2"

        // Act
        let result = version.parse(input)

        // Assert
        result
        |> should()
        |> be_ok()
        |> equal(Version(1, 2, 0))
        |> or_fail_with("Should default patch to 0 for two-part version")
      }),
      it("parses version with pre-release suffix", fn() {
        // Arrange
        let input = "1.2.3-rc1"

        // Act
        let result = version.parse(input)

        // Assert
        result
        |> should()
        |> be_ok()
        |> equal(Version(1, 2, 3))
        |> or_fail_with("Should strip pre-release suffix")
      }),
      it("rejects pre-release suffix with dots", fn() {
        // Arrange
        // "2.0.0-beta.1" splits into 4 parts on "." so it's invalid
        let input = "2.0.0-beta.1"

        // Act
        let result = version.parse(input)

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should reject pre-release suffix containing dots")
      }),
      it("parses zero version", fn() {
        // Arrange
        let input = "0.0.0"

        // Act
        let result = version.parse(input)

        // Assert
        result
        |> should()
        |> be_ok()
        |> equal(Version(0, 0, 0))
        |> or_fail_with("Should parse 0.0.0")
      }),
      it("parses large version numbers", fn() {
        // Arrange
        let input = "100.200.300"

        // Act
        let result = version.parse(input)

        // Assert
        result
        |> should()
        |> be_ok()
        |> equal(Version(100, 200, 300))
        |> or_fail_with("Should parse large version numbers")
      }),
      it("returns error for single number", fn() {
        // Arrange
        let input = "1"

        // Act
        let result = version.parse(input)

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should reject single number")
      }),
      it("returns error for empty string", fn() {
        // Arrange
        let input = ""

        // Act
        let result = version.parse(input)

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should reject empty string")
      }),
      it("returns error for invalid major version", fn() {
        // Arrange
        let input = "abc.2.3"

        // Act
        let result = version.parse(input)

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should reject non-numeric major version")
      }),
      it("returns error for invalid minor version", fn() {
        // Arrange
        let input = "1.xyz.3"

        // Act
        let result = version.parse(input)

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should reject non-numeric minor version")
      }),
      it("returns error for invalid patch version", fn() {
        // Arrange
        let input = "1.2.abc"

        // Act
        let result = version.parse(input)

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should reject non-numeric patch version")
      }),
      it("returns error for too many parts", fn() {
        // Arrange
        let input = "1.2.3.4"

        // Act
        let result = version.parse(input)

        // Assert
        result
        |> should()
        |> be_error()
        |> or_fail_with("Should reject version with four parts")
      }),
    ]),
    describe("to_string", [
      it("converts version to standard format", fn() {
        // Arrange
        let ver = Version(1, 2, 3)

        // Act
        let result = version.to_string(ver)

        // Assert
        result
        |> should()
        |> equal("1.2.3")
        |> or_fail_with("Should format as 1.2.3")
      }),
      it("converts zero version to string", fn() {
        // Arrange
        let ver = Version(0, 0, 0)

        // Act
        let result = version.to_string(ver)

        // Assert
        result
        |> should()
        |> equal("0.0.0")
        |> or_fail_with("Should format as 0.0.0")
      }),
      it("converts large version to string", fn() {
        // Arrange
        let ver = Version(100, 200, 300)

        // Act
        let result = version.to_string(ver)

        // Assert
        result
        |> should()
        |> equal("100.200.300")
        |> or_fail_with("Should format large numbers correctly")
      }),
      it("roundtrips through parse and to_string", fn() {
        // Arrange
        let original = "5.10.15"

        // Act
        let assert Ok(parsed) = version.parse(original)
        let result = version.to_string(parsed)

        // Assert
        result
        |> should()
        |> equal(original)
        |> or_fail_with("Should roundtrip correctly")
      }),
    ]),
    describe("compare", [
      it("returns Eq for equal versions", fn() {
        // Arrange
        let version_a = Version(1, 2, 3)
        let version_b = Version(1, 2, 3)

        // Act
        let result = version.compare(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(order.Eq)
        |> or_fail_with("Equal versions should compare as Eq")
      }),
      it("returns Lt when major is less", fn() {
        // Arrange
        let version_a = Version(1, 2, 3)
        let version_b = Version(2, 0, 0)

        // Act
        let result = version.compare(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(order.Lt)
        |> or_fail_with("1.2.3 should be less than 2.0.0")
      }),
      it("returns Gt when major is greater", fn() {
        // Arrange
        let version_a = Version(2, 0, 0)
        let version_b = Version(1, 9, 9)

        // Act
        let result = version.compare(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(order.Gt)
        |> or_fail_with("2.0.0 should be greater than 1.9.9")
      }),
      it("returns Lt when minor is less (same major)", fn() {
        // Arrange
        let version_a = Version(1, 2, 3)
        let version_b = Version(1, 3, 0)

        // Act
        let result = version.compare(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(order.Lt)
        |> or_fail_with("1.2.3 should be less than 1.3.0")
      }),
      it("returns Gt when minor is greater (same major)", fn() {
        // Arrange
        let version_a = Version(1, 5, 0)
        let version_b = Version(1, 2, 9)

        // Act
        let result = version.compare(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(order.Gt)
        |> or_fail_with("1.5.0 should be greater than 1.2.9")
      }),
      it("returns Lt when patch is less (same major and minor)", fn() {
        // Arrange
        let version_a = Version(1, 2, 3)
        let version_b = Version(1, 2, 4)

        // Act
        let result = version.compare(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(order.Lt)
        |> or_fail_with("1.2.3 should be less than 1.2.4")
      }),
      it("returns Gt when patch is greater (same major and minor)", fn() {
        // Arrange
        let version_a = Version(1, 2, 5)
        let version_b = Version(1, 2, 3)

        // Act
        let result = version.compare(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(order.Gt)
        |> or_fail_with("1.2.5 should be greater than 1.2.3")
      }),
    ]),
    describe("sort_ascending", [
      it("sorts versions in ascending order", fn() {
        // Arrange
        let versions = [
          Version(2, 0, 0),
          Version(1, 0, 0),
          Version(1, 5, 0),
          Version(1, 2, 3),
        ]

        // Act
        let result = version.sort_ascending(versions)

        // Assert
        result
        |> should()
        |> equal([
          Version(1, 0, 0),
          Version(1, 2, 3),
          Version(1, 5, 0),
          Version(2, 0, 0),
        ])
        |> or_fail_with("Should sort versions ascending")
      }),
      it("handles empty list", fn() {
        // Arrange
        let versions = []

        // Act
        let result = version.sort_ascending(versions)

        // Assert
        result
        |> should()
        |> equal([])
        |> or_fail_with("Should return empty list")
      }),
      it("handles single element list", fn() {
        // Arrange
        let versions = [Version(1, 0, 0)]

        // Act
        let result = version.sort_ascending(versions)

        // Assert
        result
        |> should()
        |> equal([Version(1, 0, 0)])
        |> or_fail_with("Should return single element list")
      }),
      it("handles already sorted list", fn() {
        // Arrange
        let versions = [Version(1, 0, 0), Version(2, 0, 0), Version(3, 0, 0)]

        // Act
        let result = version.sort_ascending(versions)

        // Assert
        result
        |> should()
        |> equal([Version(1, 0, 0), Version(2, 0, 0), Version(3, 0, 0)])
        |> or_fail_with("Should preserve already sorted list")
      }),
    ]),
    describe("sort_descending", [
      it("sorts versions in descending order", fn() {
        // Arrange
        let versions = [
          Version(1, 0, 0),
          Version(2, 0, 0),
          Version(1, 5, 0),
          Version(1, 2, 3),
        ]

        // Act
        let result = version.sort_descending(versions)

        // Assert
        result
        |> should()
        |> equal([
          Version(2, 0, 0),
          Version(1, 5, 0),
          Version(1, 2, 3),
          Version(1, 0, 0),
        ])
        |> or_fail_with("Should sort versions descending")
      }),
      it("handles empty list", fn() {
        // Arrange
        let versions = []

        // Act
        let result = version.sort_descending(versions)

        // Assert
        result
        |> should()
        |> equal([])
        |> or_fail_with("Should return empty list")
      }),
    ]),
    describe("is_less_than", [
      it("returns true when first version is less", fn() {
        // Arrange
        let version_a = Version(1, 0, 0)
        let version_b = Version(2, 0, 0)

        // Act
        let result = version.is_less_than(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(True)
        |> or_fail_with("1.0.0 should be less than 2.0.0")
      }),
      it("returns false when versions are equal", fn() {
        // Arrange
        let version_a = Version(1, 0, 0)
        let version_b = Version(1, 0, 0)

        // Act
        let result = version.is_less_than(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(False)
        |> or_fail_with("Equal versions should not be less than")
      }),
      it("returns false when first version is greater", fn() {
        // Arrange
        let version_a = Version(2, 0, 0)
        let version_b = Version(1, 0, 0)

        // Act
        let result = version.is_less_than(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(False)
        |> or_fail_with("2.0.0 should not be less than 1.0.0")
      }),
    ]),
    describe("is_greater_than", [
      it("returns true when first version is greater", fn() {
        // Arrange
        let version_a = Version(2, 0, 0)
        let version_b = Version(1, 0, 0)

        // Act
        let result = version.is_greater_than(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(True)
        |> or_fail_with("2.0.0 should be greater than 1.0.0")
      }),
      it("returns false when versions are equal", fn() {
        // Arrange
        let version_a = Version(1, 0, 0)
        let version_b = Version(1, 0, 0)

        // Act
        let result = version.is_greater_than(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(False)
        |> or_fail_with("Equal versions should not be greater than")
      }),
      it("returns false when first version is less", fn() {
        // Arrange
        let version_a = Version(1, 0, 0)
        let version_b = Version(2, 0, 0)

        // Act
        let result = version.is_greater_than(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(False)
        |> or_fail_with("1.0.0 should not be greater than 2.0.0")
      }),
    ]),
    describe("is_equal", [
      it("returns true for equal versions", fn() {
        // Arrange
        let version_a = Version(1, 2, 3)
        let version_b = Version(1, 2, 3)

        // Act
        let result = version.is_equal(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(True)
        |> or_fail_with("Same versions should be equal")
      }),
      it("returns false when major differs", fn() {
        // Arrange
        let version_a = Version(1, 2, 3)
        let version_b = Version(2, 2, 3)

        // Act
        let result = version.is_equal(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(False)
        |> or_fail_with("Different major versions should not be equal")
      }),
      it("returns false when minor differs", fn() {
        // Arrange
        let version_a = Version(1, 2, 3)
        let version_b = Version(1, 3, 3)

        // Act
        let result = version.is_equal(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(False)
        |> or_fail_with("Different minor versions should not be equal")
      }),
      it("returns false when patch differs", fn() {
        // Arrange
        let version_a = Version(1, 2, 3)
        let version_b = Version(1, 2, 4)

        // Act
        let result = version.is_equal(version_a, version_b)

        // Assert
        result
        |> should()
        |> equal(False)
        |> or_fail_with("Different patch versions should not be equal")
      }),
    ]),
  ])
}
