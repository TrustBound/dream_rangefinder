# Contributing to Dream Rangefinder

Thank you for your interest in contributing! This guide covers everything you need to get started.

---

## Quick Reference

| Need to know...      | Read...                                   |
| -------------------- | ----------------------------------------- |
| API reference        | [Hexdocs](https://hexdocs.pm/dream_rangefinder/) |
| Quick start          | [README.md](README.md)                    |
| Coding conventions   | [STANDARDS.md](STANDARDS.md)              |
| Community guidelines | [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)  |
| Security policy      | [SECURITY.md](SECURITY.md)                |
| Version history      | [CHANGELOG.md](CHANGELOG.md)              |
| Project funding      | [FUNDING.md](FUNDING.md)                  |

---

## Code of Conduct

This project follows the [Contributor Covenant](CODE_OF_CONDUCT.md). By participating, you agree to uphold a welcoming, harassment-free environment for everyone.

**TL;DR:** Be respectful. Be inclusive. Focus on what's best for the project.

---

## First-Time Contributors

New to Dream Rangefinder or open source? Welcome! Here's how to get started:

1. **Look for `good first issue`** labels on [GitHub Issues](https://github.com/TrustBound/dream_rangefinder/issues?q=is%3Aissue+is%3Aopen+label%3A%22good+first+issue%22)
2. **Start small** — documentation fixes, typo corrections, and test additions are great first PRs
3. **Ask questions** — open an issue if you're unsure about anything; we don't bite

All contributions are valued, no matter how small.

---

## Getting Started

### Prerequisites

- [Gleam](https://gleam.run/) v1.0.0+
- Erlang/OTP 26+
- Git
- Make (optional but recommended)
- Hex.pm API key (for running the tool)

### Setup

```bash
# Clone your fork
git clone https://github.com/YOUR_USERNAME/dream_rangefinder.git
cd dream_rangefinder

# Add upstream remote
git remote add upstream https://github.com/TrustBound/dream_rangefinder.git

# Build and test
make all
```

If everything passes, you're ready to contribute.

---

## Development Workflow

### 1. Create a branch

```bash
git checkout main
git pull upstream main
git checkout -b feature/your-feature-name
```

Use `feature/` for new features, `fix/` for bug fixes.

### 2. Make changes

- Write clear, focused commits
- Follow [STANDARDS.md](STANDARDS.md) conventions
- Add tests for new functionality
- Update docs if the public API changes

### 3. Test

```bash
make all          # Full format check + build + test
make test         # Tests only
make build        # Compile only
make format       # Format code
make check        # Check formatting
```

### 4. Commit

We follow [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/).

**Format:**

```
<type>[optional scope]: <description>

## Why This Change Was Made
- Explain the reasoning so future engineers understand the context

## What Was Changed
- Technical explanation of the changes

## Note to Future Engineer
- Gotchas, non-obvious details, or anything that might trip someone up
- A bit of humor is welcome here
```

**Types:**

| Type       | When to use                                             |
| ---------- | ------------------------------------------------------- |
| `feat`     | New feature                                             |
| `fix`      | Bug fix                                                 |
| `docs`     | Documentation only                                      |
| `style`    | Formatting, whitespace (no code change)                 |
| `refactor` | Code change that neither fixes a bug nor adds a feature |
| `perf`     | Performance improvement                                 |
| `test`     | Adding or updating tests                                |
| `build`    | Build system or dependencies                            |
| `ci`       | CI configuration                                        |
| `chore`    | Other changes that don't modify src or test             |

**Scope:** If your branch has an issue number (e.g., `feature/SVC-123`), use it as the scope:

```
feat(SVC-123): add caching support for faster re-runs
```

**Breaking changes:** Add `!` after type:

```
feat!: change report format
```

### 5. Push and open PR

```bash
git push origin feature/your-feature-name
```

Then open a pull request on GitHub.

---

## Writing Tests

All new functionality must include tests.

### Test location

Add tests in the `test/` directory.

### What to test

- Success cases
- Failure cases
- Edge cases
- Error messages (when relevant)

---

## Pull Request Process

### Before submitting

- [ ] Tests pass (`make all`)
- [ ] Code follows [STANDARDS.md](STANDARDS.md)
- [ ] New code has tests
- [ ] Docs updated if needed
- [ ] Commits are clear and atomic

### Review process

1. Maintainer reviews your PR
2. Address feedback
3. PR gets approved and merged
4. 🎉

---

## What We're Looking For

### High priority

- **Bug fixes** with test cases demonstrating the issue
- **Documentation** improvements
- **Performance** optimizations (with benchmarks)
- **New report formats** (JSON, etc.)

### Welcome additions

- Better error messages
- Real-world examples
- Integration guides

### Discuss first

Open an issue before starting work on:

- Architecture changes
- Breaking API changes
- New dependencies
- Large features

---

## Versioning

We follow [Semantic Versioning](https://semver.org/) strictly.

| Change type                       | Version bump | Example         |
| --------------------------------- | ------------ | --------------- |
| Breaking API change               | **Major**    | `0.1.0 → 1.0.0` |
| New feature (backward-compatible) | **Minor**    | `0.1.0 → 0.2.0` |
| Bug fix (backward-compatible)     | **Patch**    | `0.1.0 → 0.1.1` |

---

## Questions & Support

| Type                     | Where                                                                                   |
| ------------------------ | --------------------------------------------------------------------------------------- |
| General questions        | [GitHub Issues](https://github.com/TrustBound/dream_rangefinder/issues)                        |
| Bug reports              | [GitHub Issues](https://github.com/TrustBound/dream_rangefinder/issues) (use bug template)     |
| Feature requests         | [GitHub Issues](https://github.com/TrustBound/dream_rangefinder/issues) (use feature template) |
| Security vulnerabilities | [SECURITY.md](SECURITY.md) — **do not use public issues**                               |

---

## License

By contributing to Dream Rangefinder, you agree that your contributions will be licensed under the [MIT License](LICENSE.md).

---

<div align="center">
  <sub>Thank you for contributing! 💚</sub>
</div>

