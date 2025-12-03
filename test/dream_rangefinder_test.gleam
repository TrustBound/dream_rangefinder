import dream_rangefinder/version
import gleeunit
import gleeunit/should

pub fn main() {
  gleeunit.main()
}

pub fn version_parse_test() {
  version.parse("1.2.3")
  |> should.be_ok
  |> should.equal(version.Version(1, 2, 3))

  version.parse("0.44.0")
  |> should.be_ok
  |> should.equal(version.Version(0, 44, 0))
}

pub fn version_to_string_test() {
  version.Version(1, 2, 3)
  |> version.to_string
  |> should.equal("1.2.3")
}

pub fn version_compare_test() {
  let v1 = version.Version(1, 0, 0)
  let v2 = version.Version(2, 0, 0)
  let v3 = version.Version(1, 1, 0)

  version.compare(v1, v2)
  |> should.equal(order.Lt)

  version.compare(v2, v1)
  |> should.equal(order.Gt)

  version.compare(v1, v3)
  |> should.equal(order.Lt)

  version.compare(v1, v1)
  |> should.equal(order.Eq)
}

import gleam/order

