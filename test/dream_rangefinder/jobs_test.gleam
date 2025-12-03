import dream_rangefinder/jobs
import dream_rangefinder/toml_parser.{
  GitDependency, HexDependency, PathDependency,
}
import dream_rangefinder/version.{Version}
import dream_test/assertions/should.{equal, or_fail_with, should}
import dream_test/unit.{describe, it}
import fixtures/jobs_fixtures
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/set

pub fn tests() {
  describe("jobs", [
    describe("prepare_test_jobs", [
      it("creates job for hex dependency with matching fetch result", fn() {
        // Arrange
        let dependencies = [HexDependency("gleam_json", ">= 1.0.0")]
        let fetch_results = [
          jobs_fixtures.fetch_result("gleam_json", [
            Version(1, 0, 0),
            Version(2, 0, 0),
          ]),
        ]
        let current_versions = dict.new()

        // Act
        let test_jobs =
          jobs.prepare_test_jobs(dependencies, fetch_results, current_versions)

        // Assert
        list.length(test_jobs)
        |> should()
        |> equal(1)
        |> or_fail_with("Should create one job")
      }),
      it("extracts package name into job", fn() {
        // Arrange
        let dependencies = [HexDependency("my_package", ">= 1.0.0")]
        let fetch_results = [
          jobs_fixtures.fetch_result("my_package", [Version(1, 0, 0)]),
        ]
        let current_versions = dict.new()

        // Act
        let test_jobs =
          jobs.prepare_test_jobs(dependencies, fetch_results, current_versions)
        let assert [job] = test_jobs

        // Assert
        job.package_name
        |> should()
        |> equal("my_package")
        |> or_fail_with("Should have correct package name")
      }),
      it("extracts constraint into job", fn() {
        // Arrange
        let dependencies = [HexDependency("pkg", ">= 2.5.0")]
        let fetch_results = [
          jobs_fixtures.fetch_result("pkg", [Version(1, 0, 0)]),
        ]
        let current_versions = dict.new()

        // Act
        let test_jobs =
          jobs.prepare_test_jobs(dependencies, fetch_results, current_versions)
        let assert [job] = test_jobs

        // Assert
        job.constraint
        |> should()
        |> equal(">= 2.5.0")
        |> or_fail_with("Should have correct constraint")
      }),
      it("extracts versions into job", fn() {
        // Arrange
        let dependencies = [HexDependency("pkg", ">= 1.0.0")]
        let versions = [Version(1, 0, 0), Version(1, 1, 0), Version(2, 0, 0)]
        let fetch_results = [jobs_fixtures.fetch_result("pkg", versions)]
        let current_versions = dict.new()

        // Act
        let test_jobs =
          jobs.prepare_test_jobs(dependencies, fetch_results, current_versions)
        let assert [job] = test_jobs

        // Assert
        list.length(job.versions)
        |> should()
        |> equal(3)
        |> or_fail_with("Should have 3 versions")
      }),
      it("includes current version when available", fn() {
        // Arrange
        let dependencies = [HexDependency("pkg", ">= 1.0.0")]
        let fetch_results = [
          jobs_fixtures.fetch_result("pkg", [Version(1, 0, 0)]),
        ]
        let current_versions = dict.from_list([#("pkg", Version(1, 5, 0))])

        // Act
        let test_jobs =
          jobs.prepare_test_jobs(dependencies, fetch_results, current_versions)
        let assert [job] = test_jobs

        // Assert
        job.current_version
        |> should()
        |> equal(Some(Version(1, 5, 0)))
        |> or_fail_with("Should have current version")
      }),
      it("sets None for current version when not available", fn() {
        // Arrange
        let dependencies = [HexDependency("pkg", ">= 1.0.0")]
        let fetch_results = [
          jobs_fixtures.fetch_result("pkg", [Version(1, 0, 0)]),
        ]
        let current_versions = dict.new()

        // Act
        let test_jobs =
          jobs.prepare_test_jobs(dependencies, fetch_results, current_versions)
        let assert [job] = test_jobs

        // Assert
        job.current_version
        |> should()
        |> equal(None)
        |> or_fail_with("Should have no current version")
      }),
      it("filters out git dependencies", fn() {
        // Arrange
        let dependencies = [
          GitDependency("git_pkg", "https://example.com"),
          HexDependency("hex_pkg", ">= 1.0.0"),
        ]
        let fetch_results = [
          jobs_fixtures.fetch_result("hex_pkg", [Version(1, 0, 0)]),
        ]
        let current_versions = dict.new()

        // Act
        let test_jobs =
          jobs.prepare_test_jobs(dependencies, fetch_results, current_versions)

        // Assert
        list.length(test_jobs)
        |> should()
        |> equal(1)
        |> or_fail_with("Should only create job for hex dependency")
      }),
      it("filters out path dependencies", fn() {
        // Arrange
        let dependencies = [
          PathDependency("path_pkg", "../local"),
          HexDependency("hex_pkg", ">= 1.0.0"),
        ]
        let fetch_results = [
          jobs_fixtures.fetch_result("hex_pkg", [Version(1, 0, 0)]),
        ]
        let current_versions = dict.new()

        // Act
        let test_jobs =
          jobs.prepare_test_jobs(dependencies, fetch_results, current_versions)

        // Assert
        list.length(test_jobs)
        |> should()
        |> equal(1)
        |> or_fail_with("Should only create job for hex dependency")
      }),
      it("skips dependency when fetch result not found", fn() {
        // Arrange
        let dependencies = [HexDependency("missing_pkg", ">= 1.0.0")]
        let fetch_results = []
        let current_versions = dict.new()

        // Act
        let test_jobs =
          jobs.prepare_test_jobs(dependencies, fetch_results, current_versions)

        // Assert
        list.length(test_jobs)
        |> should()
        |> equal(0)
        |> or_fail_with("Should create no jobs when fetch result missing")
      }),
      it("handles multiple hex dependencies", fn() {
        // Arrange
        let dependencies = [
          HexDependency("pkg_a", ">= 1.0.0"),
          HexDependency("pkg_b", ">= 2.0.0"),
        ]
        let fetch_results = [
          jobs_fixtures.fetch_result("pkg_a", [Version(1, 0, 0)]),
          jobs_fixtures.fetch_result("pkg_b", [Version(2, 0, 0)]),
        ]
        let current_versions = dict.new()

        // Act
        let test_jobs =
          jobs.prepare_test_jobs(dependencies, fetch_results, current_versions)

        // Assert
        list.length(test_jobs)
        |> should()
        |> equal(2)
        |> or_fail_with("Should create two jobs")
      }),
      it("returns empty list for empty dependencies", fn() {
        // Arrange
        let dependencies = []
        let fetch_results = []
        let current_versions = dict.new()

        // Act
        let test_jobs =
          jobs.prepare_test_jobs(dependencies, fetch_results, current_versions)

        // Assert
        list.length(test_jobs)
        |> should()
        |> equal(0)
        |> or_fail_with("Should return empty list")
      }),
    ]),
    describe("filter_excluded", [
      it("removes excluded packages", fn() {
        // Arrange
        let test_jobs = [
          jobs_fixtures.test_job("pkg_a", [Version(1, 0, 0)]),
          jobs_fixtures.test_job("pkg_b", [Version(1, 0, 0)]),
          jobs_fixtures.test_job("pkg_c", [Version(1, 0, 0)]),
        ]
        let excluded = ["pkg_b"]

        // Act
        let filtered = jobs.filter_excluded(test_jobs, excluded)

        // Assert
        list.length(filtered)
        |> should()
        |> equal(2)
        |> or_fail_with("Should have 2 jobs after filtering")
      }),
      it("removes multiple excluded packages", fn() {
        // Arrange
        let test_jobs = [
          jobs_fixtures.test_job("pkg_a", [Version(1, 0, 0)]),
          jobs_fixtures.test_job("pkg_b", [Version(1, 0, 0)]),
          jobs_fixtures.test_job("pkg_c", [Version(1, 0, 0)]),
        ]
        let excluded = ["pkg_a", "pkg_c"]

        // Act
        let filtered = jobs.filter_excluded(test_jobs, excluded)

        // Assert
        list.length(filtered)
        |> should()
        |> equal(1)
        |> or_fail_with("Should have 1 job after filtering")
      }),
      it("preserves all when exclude list is empty", fn() {
        // Arrange
        let test_jobs = [
          jobs_fixtures.test_job("pkg_a", [Version(1, 0, 0)]),
          jobs_fixtures.test_job("pkg_b", [Version(1, 0, 0)]),
        ]
        let excluded = []

        // Act
        let filtered = jobs.filter_excluded(test_jobs, excluded)

        // Assert
        list.length(filtered)
        |> should()
        |> equal(2)
        |> or_fail_with("Should preserve all jobs")
      }),
      it("handles empty jobs list", fn() {
        // Arrange
        let test_jobs = []
        let excluded = ["pkg_a"]

        // Act
        let filtered = jobs.filter_excluded(test_jobs, excluded)

        // Assert
        list.length(filtered)
        |> should()
        |> equal(0)
        |> or_fail_with("Should return empty list")
      }),
      it("keeps correct package after filtering", fn() {
        // Arrange
        let test_jobs = [
          jobs_fixtures.test_job("keep_me", [Version(1, 0, 0)]),
          jobs_fixtures.test_job("remove_me", [Version(1, 0, 0)]),
        ]
        let excluded = ["remove_me"]

        // Act
        let filtered = jobs.filter_excluded(test_jobs, excluded)
        let assert [job] = filtered

        // Assert
        job.package_name
        |> should()
        |> equal("keep_me")
        |> or_fail_with("Should keep correct package")
      }),
    ]),
    describe("filter_dev_only", [
      it("keeps only dev dependencies", fn() {
        // Arrange
        let test_jobs = [
          jobs_fixtures.test_job("prod_pkg", [Version(1, 0, 0)]),
          jobs_fixtures.test_job("dev_pkg", [Version(1, 0, 0)]),
        ]
        let dev_deps = set.from_list(["dev_pkg"])

        // Act
        let filtered = jobs.filter_dev_only(test_jobs, dev_deps)

        // Assert
        list.length(filtered)
        |> should()
        |> equal(1)
        |> or_fail_with("Should have 1 job")
      }),
      it("keeps correct dev package", fn() {
        // Arrange
        let test_jobs = [
          jobs_fixtures.test_job("prod_pkg", [Version(1, 0, 0)]),
          jobs_fixtures.test_job("dev_pkg", [Version(1, 0, 0)]),
        ]
        let dev_deps = set.from_list(["dev_pkg"])

        // Act
        let filtered = jobs.filter_dev_only(test_jobs, dev_deps)
        let assert [job] = filtered

        // Assert
        job.package_name
        |> should()
        |> equal("dev_pkg")
        |> or_fail_with("Should keep dev package")
      }),
      it("returns empty when no dev dependencies", fn() {
        // Arrange
        let test_jobs = [jobs_fixtures.test_job("prod_pkg", [Version(1, 0, 0)])]
        let dev_deps = set.new()

        // Act
        let filtered = jobs.filter_dev_only(test_jobs, dev_deps)

        // Assert
        list.length(filtered)
        |> should()
        |> equal(0)
        |> or_fail_with("Should return empty list")
      }),
      it("handles empty jobs list", fn() {
        // Arrange
        let test_jobs = []
        let dev_deps = set.from_list(["dev_pkg"])

        // Act
        let filtered = jobs.filter_dev_only(test_jobs, dev_deps)

        // Assert
        list.length(filtered)
        |> should()
        |> equal(0)
        |> or_fail_with("Should return empty list")
      }),
    ]),
    describe("filter_exclude_dev", [
      it("removes dev dependencies", fn() {
        // Arrange
        let test_jobs = [
          jobs_fixtures.test_job("prod_pkg", [Version(1, 0, 0)]),
          jobs_fixtures.test_job("dev_pkg", [Version(1, 0, 0)]),
        ]
        let dev_deps = set.from_list(["dev_pkg"])

        // Act
        let filtered = jobs.filter_exclude_dev(test_jobs, dev_deps)

        // Assert
        list.length(filtered)
        |> should()
        |> equal(1)
        |> or_fail_with("Should have 1 job")
      }),
      it("keeps only production packages", fn() {
        // Arrange
        let test_jobs = [
          jobs_fixtures.test_job("prod_pkg", [Version(1, 0, 0)]),
          jobs_fixtures.test_job("dev_pkg", [Version(1, 0, 0)]),
        ]
        let dev_deps = set.from_list(["dev_pkg"])

        // Act
        let filtered = jobs.filter_exclude_dev(test_jobs, dev_deps)
        let assert [job] = filtered

        // Assert
        job.package_name
        |> should()
        |> equal("prod_pkg")
        |> or_fail_with("Should keep prod package")
      }),
      it("keeps all when no dev dependencies", fn() {
        // Arrange
        let test_jobs = [
          jobs_fixtures.test_job("pkg_a", [Version(1, 0, 0)]),
          jobs_fixtures.test_job("pkg_b", [Version(1, 0, 0)]),
        ]
        let dev_deps = set.new()

        // Act
        let filtered = jobs.filter_exclude_dev(test_jobs, dev_deps)

        // Assert
        list.length(filtered)
        |> should()
        |> equal(2)
        |> or_fail_with("Should keep all packages")
      }),
      it("handles empty jobs list", fn() {
        // Arrange
        let test_jobs = []
        let dev_deps = set.from_list(["dev_pkg"])

        // Act
        let filtered = jobs.filter_exclude_dev(test_jobs, dev_deps)

        // Assert
        list.length(filtered)
        |> should()
        |> equal(0)
        |> or_fail_with("Should return empty list")
      }),
    ]),
    describe("count_total_versions", [
      it("counts versions across all jobs", fn() {
        // Arrange
        let test_jobs = [
          jobs_fixtures.test_job("pkg_a", [Version(1, 0, 0), Version(2, 0, 0)]),
          jobs_fixtures.test_job("pkg_b", [
            Version(1, 0, 0),
            Version(1, 1, 0),
            Version(1, 2, 0),
          ]),
        ]

        // Act
        let count = jobs.count_total_versions(test_jobs)

        // Assert
        count
        |> should()
        |> equal(5)
        |> or_fail_with("Should count 5 total versions")
      }),
      it("returns zero for empty jobs list", fn() {
        // Arrange
        let test_jobs = []

        // Act
        let count = jobs.count_total_versions(test_jobs)

        // Assert
        count
        |> should()
        |> equal(0)
        |> or_fail_with("Should return 0")
      }),
      it("handles job with no versions", fn() {
        // Arrange
        let test_jobs = [jobs_fixtures.test_job("pkg_a", [])]

        // Act
        let count = jobs.count_total_versions(test_jobs)

        // Assert
        count
        |> should()
        |> equal(0)
        |> or_fail_with("Should return 0 for empty versions")
      }),
      it("counts single job correctly", fn() {
        // Arrange
        let test_jobs = [
          jobs_fixtures.test_job("pkg", [
            Version(1, 0, 0),
            Version(2, 0, 0),
            Version(3, 0, 0),
          ]),
        ]

        // Act
        let count = jobs.count_total_versions(test_jobs)

        // Assert
        count
        |> should()
        |> equal(3)
        |> or_fail_with("Should count 3 versions")
      }),
    ]),
  ])
}
