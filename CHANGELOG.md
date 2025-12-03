# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0] - 2024-12-03

### Added

- **Core Analysis Engine**
  - Constraint matrix analysis showing dependency requirements
  - Binary search for finding lowest/highest compatible versions
  - Optimized search using current version knowledge
  - Version cache to avoid redundant test runs

- **Smart Testing**
  - Theoretical minimum filtering from constraint matrix
  - Retired version filtering from Hex API
  - Combination testing of all minimums together

- **Hex API Integration**
  - Authenticated API requests via `HEX_API_KEY`
  - Smart rate limiting with exponential backoff
  - Retry logic for rate-limited requests

- **Report Generation**
  - Compatibility table with lowest/highest versions
  - Quick wins section showing easy improvements
  - Bottleneck analysis identifying constraining packages
  - What-if analysis for dev-dependencies
  - Copy-paste gleam.toml snippet with proper sections

- **CLI Options**
  - `--apply` flag to automatically update gleam.toml

### Documentation

- Comprehensive README with usage examples
- CONTRIBUTING guide for contributors
- STANDARDS document for code conventions

[Unreleased]: https://github.com/TrustBound/dream_rangefinder/compare/0.1.0...HEAD
[0.1.0]: https://github.com/TrustBound/dream_rangefinder/releases/tag/0.1.0

