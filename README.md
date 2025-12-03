<div align="center">
  <img src="https://raw.githubusercontent.com/TrustBound/dream/main/ricky_and_lucy.png" alt="Dream Logo" width="180">
  <h1>Dream Rangefinder</h1>
  <p><strong>Automatically discover the widest compatible version ranges for your Gleam dependencies.</strong></p>

  <a href="https://hex.pm/packages/dream_rangefinder">
    <img src="https://img.shields.io/hexpm/v/dream_rangefinder?color=8e4bff&label=hex" alt="Hex.pm">
  </a>
  <a href="https://hexdocs.pm/dream_rangefinder/">
    <img src="https://img.shields.io/badge/docs-hexdocs-8e4bff" alt="Documentation">
  </a>
  <a href="https://github.com/TrustBound/dream_rangefinder/blob/main/LICENSE.md">
    <img src="https://img.shields.io/badge/license-MIT-blue" alt="License">
  </a>
</div>

<br>

```sh
$ gleam run -m dream_rangefinder

✓ Using HEX_API_KEY environment variable

=== Dream Rangefinder ===
Fetching versions for 8 packages...

# 📊 Compatibility Analysis

| Package | Current | Lowest | Highest | Status |
|---------|---------|--------|---------|--------|
| gleam_stdlib | >= 0.44.0 | 0.34.0 | 0.67.0 | ✅ Full Range |
| gleam_json | >= 2.2.0 | 1.0.0 | 2.5.0 | ✅ Full Range |
| mist | >= 5.0.3 | 5.0.1 | 5.0.3 | ✅ Full Range |

## 🎯 Quick Wins

| Package | Current Min | Can Lower To | Versions Gained |
|---------|-------------|--------------|-----------------|
| gleam_stdlib | 0.44.0 | **0.34.0** | +23 versions |
| mist | 5.0.3 | **5.0.1** | +2 versions |

✅ Wrote COMPATIBILITY.md
✅ Wrote COMPATIBILITY_REPORT.md
✅ Wrote CONSTRAINT_ANALYSIS.md
```

---

## Who Is This For?

Any Gleam engineer who wants to:

### 🎯 Maximize Compatibility

**Automatically determine the widest range of compatible versions** for all your dependencies. Stop guessing—the tool tests every version and tells you exactly what works.

### 📋 Generate Documentation

**Automatically generate a compatibility matrix** for your `README.md` or `COMPATIBILITY.md`—especially useful for open source libraries where users want to know if your package works with their existing dependencies before installing.

### 🔄 Automate Upgrades

**Create automated workflows that check new dependency versions**, automatically upgrade when compatible, and update your compatibility documentation—all without manual intervention.

```yaml
# Example: Auto-upgrade workflow
- name: Check new versions
  run: gleam run -m dream_rangefinder -- --strict

- name: Update docs if compatible
  run: |
    git add COMPATIBILITY.md
    git commit -m "chore: update compatibility docs"
```

### 🚨 Catch Breaking Changes

**Detect when new dependency versions are incompatible** and alert you that manual intervention is required. Critical for staying on top of security updates that might require code changes.

```yaml
# Example: Incompatibility alert
- name: Check compatibility
  run: gleam run -m dream_rangefinder -- --strict
  continue-on-error: true # Still shows ❌ in GitHub UI, but allows next steps to run
  id: compat

- name: Alert on failure
  if: steps.compat.outcome == 'failure'
  run: |
    echo "⚠️ New dependency versions are incompatible!"
    echo "Manual review required for security updates."
    # Send Slack notification, create issue, etc.
```

> **Note:** `continue-on-error: true` lets subsequent steps run even when `--strict` fails, but the step still displays as failed (❌) in the GitHub Actions UI. This gives you visibility into the failure while allowing your workflow to take custom actions like sending notifications.

---

## Why Dream Rangefinder?

**Overly restrictive version constraints hurt the ecosystem.** When you specify `gleam_stdlib = ">= 0.44.0"` but your code actually works with `0.34.0`, you're forcing users to upgrade unnecessarily.

Dream Rangefinder automatically tests your package against every version of each dependency to find the **actual** compatibility range—not just what you guessed when writing `gleam.toml`.

### What You Get

| Feature                 | Description                                                        |
| ----------------------- | ------------------------------------------------------------------ |
| **Lowest Compatible**   | The oldest version of each dependency that still passes your tests |
| **Highest Compatible**  | The newest version that works (catch breaking changes!)            |
| **Quick Wins**          | Packages where you can safely widen ranges with zero effort        |
| **Bottleneck Analysis** | Which dependencies force you to require newer versions             |
| **What-If Analysis**    | "If you loosen dev-dep X, you could lower Y to version Z"          |

---

## Installation

```sh
gleam add --dev dream_rangefinder
```

---

## Quick Start

### 1. Set up Hex API authentication

```sh
export HEX_API_KEY="your-hex-api-key"
```

Get your API key from [hex.pm/settings/keys](https://hex.pm/keys) (requires `api:read` permission).

> **Why?** Authenticated requests get 500 req/min vs 100 unauthenticated. Dream Rangefinder makes many API calls, so authentication is required.

### 2. Run the analyzer

```sh
gleam run -m dream_rangefinder
```

That's it! The tool will:

1. Analyze your dependency constraints
2. Test each dependency at multiple versions
3. Generate three markdown reports

---

## CLI Reference

```
gleam run -m dream_rangefinder [COMMAND] [OPTIONS]

Commands:
  (default)            Run analysis and generate reports
  init                 Generate a compatibility.toml config template

Output Options:
  --compatibility-file <path>   Path for COMPATIBILITY.md (user-facing)
  --report-file <path>          Path for COMPATIBILITY_REPORT.md (maintainer)
  --matrix-file <path>          Path for CONSTRAINT_ANALYSIS.md (analysis)

Testing Options:
  --include-dev-deps            Include dev-dependencies in analysis
  --exclude <package>           Exclude a package (repeatable)
  --test-command <cmd>          Custom test command (repeatable, default: "gleam test")
  --resolve-only                Only verify resolution, skip running tests

API Options:
  --rate-limit-delay <ms>       Delay between API calls (default: 650)
  --retry-delay <ms>            Wait time on rate limit (default: 61000)
  --max-retries <n>             Max retries on rate limit (default: 3)

CI Options:
  --strict                      Exit non-zero if issues found
  --config <path>               Path to compatibility.toml
  --project <path>              Project directory (default: .)

Help:
  --help, -h                    Show help
  --version, -v                 Show version
```

### Examples

```sh
# Basic analysis
gleam run -m dream_rangefinder

# Include dev dependencies
gleam run -m dream_rangefinder -- --include-dev-deps

# Custom test command
gleam run -m dream_rangefinder -- --test-command "gleam test" --test-command "gleam check"

# CI mode (fails if ranges could be widened)
gleam run -m dream_rangefinder -- --strict

# Exclude problematic packages
gleam run -m dream_rangefinder -- --exclude some_package --exclude another_one

# Resolution only (fast mode, no test runs)
gleam run -m dream_rangefinder -- --resolve-only

# Generate config file
gleam run -m dream_rangefinder init
```

---

## Configuration File

For repeatable builds, create `compatibility.toml`:

```sh
gleam run -m dream_rangefinder init
```

This generates:

```toml
# compatibility.toml
# Configuration for dream_rangefinder

[output]
compatibility_file = "COMPATIBILITY.md"
report_file = "COMPATIBILITY_REPORT.md"
matrix_file = "CONSTRAINT_ANALYSIS.md"

[testing]
include_dev_deps = false
exclude = []
test_commands = ["gleam test"]
resolve_only = false

# Override minimum versions to test (skip versions below these)
[testing.minimum_versions]
# gleam_stdlib = "0.34.0"

# Override maximum versions to test (skip versions above these)
[testing.maximum_versions]
# gleam_json = "2.5.0"

[api]
rate_limit_delay_ms = 650
retry_delay_ms = 61000
max_retries = 3

[ci]
strict = false
```

---

## Output Reports

Dream Rangefinder generates three markdown files:

### `COMPATIBILITY.md` — User Documentation

A clean, simple table for your library's users:

```markdown
# Compatibility

This package has been tested with the following dependency versions:

| Package      | Minimum | Maximum | Status    |
| ------------ | ------- | ------- | --------- |
| gleam_stdlib | 0.34.0  | 0.67.0  | ✅ Tested |
| gleam_json   | 1.0.0   | 2.5.0   | ✅ Tested |
| gleam_otp    | 1.2.0   | 1.2.0   | ✅ Tested |

All versions tested with: `gleam test`

Last tested: 2025-12-03
```

### `COMPATIBILITY_REPORT.md` — Maintainer Report

Comprehensive details for package maintainers:

- **Summary statistics** — packages analyzed, versions tested, time taken
- **Quick wins** — packages where you can lower the minimum with no changes
- **Combination test results** — do all minimums work together?
- **Recommended `gleam.toml`** — copy-paste ready constraints
- **Bottleneck analysis** — which packages force high minimums
- **Resolved dependencies at boundaries** — what resolved when pinned at min/max
- **Errors encountered** — any test failures with details

### `CONSTRAINT_ANALYSIS.md` — Dependency Analysis

Shows what each package requires of shared dependencies:

```markdown
# Constraint Matrix Analysis

| Package (version) | gleam_stdlib | gleam_otp |
| ----------------- | ------------ | --------- |
| mist (5.0.3)      | >= 0.50.0    | >= 1.0.0  |
| glisten (0.12.0)  | >= 0.34.0    | >= 0.9.0  |

## Bottleneck Analysis

- **gleam_stdlib**: Minimum >= 0.50.0 (forced by: mist)
- **gleam_otp**: Minimum >= 1.0.0 (forced by: mist)

## What-If Analysis

- **gleam_stdlib**: Could be lowered to >= 0.34.0 if you loosen dev-deps: gleeunit
```

> **Tip:** `CONSTRAINT_ANALYSIS.md` is primarily for maintainer analysis. If you don't want to check it into your repo, add it to `.gitignore`.

---

## Programmatic API

Use Dream Rangefinder as a library:

```gleam
import dream_rangefinder
import dream_rangefinder/config
import dream_rangefinder/result.{type PackageResult}
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}

pub fn main() {
  let app_config = config.default()

  let assert Ok(analysis) = dream_rangefinder.analyze(".", app_config, None)

  // Generate reports
  let compatibility = dream_rangefinder.format_compatibility(analysis)
  let report = dream_rangefinder.format_report(analysis, app_config)
  let matrix = dream_rangefinder.format_matrix(analysis)

  // Access structured data
  list.each(analysis.packages, print_package_compatibility)
}

fn print_package_compatibility(package: PackageResult) -> Nil {
  let message = format_compatibility_message(package.name, package.lowest_compatible)
  io.println(message)
}

fn format_compatibility_message(name: String, lowest: Option(result.CompatibleVersion)) -> String {
  case lowest {
    Some(compatible) -> name <> " works from " <> version.to_string(compatible.version)
    None -> name <> " — no compatible version found"
  }
}
```

### Progress Callbacks

```gleam
import dream_rangefinder
import dream_rangefinder/analyze.{type ProgressEvent}
import dream_rangefinder/config
import gleam/int
import gleam/io
import gleam/option.Some

fn with_progress() {
  dream_rangefinder.analyze(".", config.default(), Some(handle_progress))
}

fn handle_progress(event: ProgressEvent) -> Nil {
  case event {
    analyze.FetchingVersions(name, index, total) ->
      print_fetching(name, index, total)
    analyze.FetchedVersions(_, count) ->
      io.println("  Found " <> int.to_string(count) <> " versions")
    analyze.BuildingMatrix(count) ->
      io.println("Building matrix for " <> int.to_string(count) <> " packages")
    analyze.TestingPackage(name, count) ->
      print_testing(name, count)
    analyze.TestingCombination(count) ->
      io.println("Testing combination of " <> int.to_string(count) <> " minimums")
    analyze.AnalysisComplete(duration_ms) ->
      io.println("Done in " <> int.to_string(duration_ms) <> "ms")
  }
}

fn print_fetching(name: String, index: Int, total: Int) -> Nil {
  io.println("Fetching " <> name <> " (" <> int.to_string(index) <> "/" <> int.to_string(total) <> ")")
}

fn print_testing(name: String, count: Int) -> Nil {
  io.println("Testing " <> name <> " (" <> int.to_string(count) <> " versions)")
}
```

---

## How It Works

### Phase 1: Constraint Matrix Analysis

Fetches requirements for each package from Hex.pm to build a matrix of who requires what:

```
mist 5.0.3 requires:
  - gleam_stdlib >= 0.50.0
  - gleam_otp >= 1.0.0

glisten 0.12.0 requires:
  - gleam_stdlib >= 0.34.0
  - gleam_otp >= 0.9.0
```

This reveals **theoretical minimums** — you can't go lower than `gleam_stdlib 0.50.0` because `mist` requires it.

### Phase 2: Smart Compatibility Testing

For each dependency:

1. **Skip impossible versions** — versions below the theoretical minimum
2. **Test current version** — establish a known-good baseline
3. **Binary search for lowest** — efficiently find oldest compatible
4. **Binary search for highest** — find newest compatible

Each test:

- Pins the target package to exact version (`== X.Y.Z`)
- Opens all other deps to `>= 0.0.0`
- Runs `gleam deps download` to verify resolution
- Runs your test command(s) to verify compatibility

### Phase 3: Combination Testing

Tests all discovered minimums together to ensure they work as a set. A version might work in isolation but fail when combined with other minimums.

---

## CI Integration

Use `--strict` mode for CI pipelines:

```yaml
# .github/workflows/compatibility.yml
name: Compatibility Check

on:
  push:
    branches: [main]
  pull_request:

jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: erlef/setup-beam@v1
        with:
          otp-version: "27"
          gleam-version: "1.6"

      - name: Check compatibility ranges
        env:
          HEX_API_KEY: ${{ secrets.HEX_API_KEY }}
        run: gleam run -m dream_rangefinder -- --strict
```

Exit codes:

- `0` — Success, no issues
- `1` — Error (parse error, API failure, etc.)
- `2` — Strict mode failure (ranges could be widened)

---

## Safety Features

### Backup & Restore

Dream Rangefinder modifies `gleam.toml` and deletes `manifest.toml` during testing. To protect against interruption:

- **Before analysis**: Backs up both files
- **After each test**: Restores original files
- **On completion**: Cleans up backup files
- **On interrupt (Ctrl+C)**: Restores from backup before exiting

Your project files are safe even if you kill the process mid-run.

### Rate Limiting

The tool respects Hex.pm rate limits:

- Adds 650ms delay between API requests
- Waits 61 seconds when rate limited (to reset the minute window)
- Retries up to 3 times on rate limit errors
- Requires authentication for the higher 500 req/min limit

---

## Limitations

| Limitation                    | Reason                             |
| ----------------------------- | ---------------------------------- |
| **Git dependencies skipped**  | Can only test Hex packages         |
| **Path dependencies skipped** | Local paths aren't versioned       |
| **Sequential testing**        | Must modify `gleam.toml` per test  |
| **Retired versions filtered** | Hex marks some versions as retired |

---

## Documentation

| Resource                                             | Description        |
| ---------------------------------------------------- | ------------------ |
| [**Hexdocs**](https://hexdocs.pm/dream_rangefinder/) | Full API reference |
| [**CONTRIBUTING.md**](CONTRIBUTING.md)               | How to contribute  |
| [**STANDARDS.md**](STANDARDS.md)                     | Coding conventions |
| [**CHANGELOG.md**](CHANGELOG.md)                     | Version history    |

---

## Roadmap

| Feature                    | Status     |
| -------------------------- | ---------- |
| Constraint matrix analysis | ✅ Stable  |
| Binary search optimization | ✅ Stable  |
| Combination testing        | ✅ Stable  |
| Quick wins report          | ✅ Stable  |
| What-if analysis           | ✅ Stable  |
| Backup/restore safety      | ✅ Stable  |
| Programmatic API           | ✅ Stable  |
| CI strict mode             | ✅ Stable  |
| `init` command             | ✅ Stable  |
| Caching across runs        | 🔮 Planned |

---

## Contributing

```sh
git clone https://github.com/TrustBound/dream_rangefinder
cd dream_rangefinder
gleam test
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines.

---

## License

MIT — see [LICENSE.md](LICENSE.md)

---

<div align="center">
  <sub>Built with ❤️ in Gleam on the BEAM by the <a href="https://github.com/trustbound/dream">Dream Team</a></sub>
</div>
