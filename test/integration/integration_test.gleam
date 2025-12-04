//// Integration tests for Dream Rangefinder.
////
//// These tests exercise the full system end-to-end with recorded HTTP fixtures
//// and mocked filesystem/shell. They verify that all components work together.
////
//// ## Running Tests
////
//// Normal mode (uses recorded fixtures):
//// ```bash
//// gleam test
//// ```
////
//// Record mode (updates fixtures with real Hex.pm responses):
//// ```bash
//// RECORD_MODE=true HEX_API_KEY=your_key gleam test
//// ```

import dream_test/unit.{describe}
import integration/analysis_test
import integration/builder_test
import integration/report_test

/// All integration test suites.
pub fn integration_tests() {
  describe("integration", [
    analysis_test.analysis_tests(),
    report_test.report_tests(),
    builder_test.builder_tests(),
  ])
}
