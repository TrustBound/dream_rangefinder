import dream_rangefinder/config_test
import dream_rangefinder/format_test
import dream_rangefinder/jobs_test
import dream_rangefinder/project_test
import dream_rangefinder/result_test
import dream_rangefinder/toml_parser_test
import dream_rangefinder/version_test
import dream_test/reporter/bdd.{report}
import dream_test/runner.{run_all}
import dream_test/unit.{describe, to_test_cases}
import gleam/io
import integration/integration_test

pub fn main() {
  let all_tests =
    describe("dream_rangefinder", [
      version_test.tests(),
      toml_parser_test.tests(),
      config_test.tests(),
      result_test.tests(),
      jobs_test.tests(),
      format_test.tests(),
      project_test.tests(),
      integration_test.integration_tests(),
    ])

  to_test_cases("dream_rangefinder", all_tests)
  |> run_all()
  |> report(io.print)
}
