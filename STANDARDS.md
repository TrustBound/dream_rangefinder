# Coding Standards

This document defines the coding conventions for Dream Rangefinder. These are **project-specific rules**, not general Gleam guidelines—they may be stricter than typical Gleam style.

**Goals**: clarity, explicitness, debuggability.

---

## Quick Reference

| Rule                                                                | Summary                                          |
| ------------------------------------------------------------------- | ------------------------------------------------ |
| [No nested `case`](#1-no-nested-case-expressions)                   | One `case` per function; extract helpers         |
| [No closures](#2-no-closures)                                       | All functions defined at module level            |
| [No anonymous functions](#3-no-anonymous-functions-in-library-code) | Every function gets a name                       |
| [No abbreviations](#4-no-abbreviated-identifiers)                   | `context` not `ctx`, `version` not `ver`         |
| [Pipes over builders](#5-pipes-over-fluent-builders)                | Return values, not functions                     |
| [Import style](#6-import-style)                                     | Unqualified preferred; alias conflicting modules |
| [Config records](#7-config-records-for-multi-parameter-functions)   | Named fields over long parameter lists           |

---

## 1. No Nested `case` Expressions

**Rule**: Do not nest `case` expressions. Extract inner logic into named helper functions.

**Why**: Nested pattern matches are hard to read, test, and debug. Named helpers make control flow explicit and improve stack traces.

❌ **Don't**

```gleam
case value1 {
  Some(x) ->
    case value2 {
      Ok(y) -> do_something(x, y)
      Error(e) -> handle_error(e)
    }
  None -> handle_none()
}
```

✅ **Do**

```gleam
pub fn handle(value1, value2) {
  case value1 {
    Some(x) -> handle_with_value(x, value2)
    None -> handle_none()
  }
}

fn handle_with_value(x, value2) {
  case value2 {
    Ok(y) -> do_something(x, y)
    Error(e) -> handle_error(e)
  }
}
```

---

## 2. No Closures

**Rule**: Do not use closures (functions capturing outer scope variables) in library code. Define all functions at the module level with explicit parameters.

**Why**: Closures hide dependencies. Explicit parameters make data flow obvious and simplify testing.

❌ **Don't**

```gleam
fn make_checker(limit) {
  fn(value) { value < limit }
}
```

✅ **Do**

```gleam
pub fn is_less_than(limit, value) {
  value < limit
}
```

---

## 3. No Anonymous Functions in Library Code

**Rule**: Every function must have a name and be defined at the top level. No inline `fn(...) { ... }` in library modules.

**Why**: Named functions appear in stack traces, are searchable, and encourage reuse.

---

## 4. No Abbreviated Identifiers

**Rule**: Use full, descriptive names for important identifiers.

**Why**: Descriptive names reduce cognitive load.

| ❌ Don't | ✅ Do       |
| -------- | ----------- |
| `ver`    | `version`   |
| `pkg`    | `package`   |
| `dep`    | `dependency`|
| `cfg`    | `config`    |
| `msg`    | `message`   |
| `val`    | `value`     |

---

## 5. Pipes Over Fluent Builders

**Rule**: Functions should take concrete arguments and return values—not return other functions for chaining.

**Why**: Pipe-first code is idiomatic Gleam.

---

## 6. Import Style

**Rule**: Use unqualified imports for frequently-used helpers. Use qualified references when the namespace adds clarity.

```gleam
// ✅ Good: Unqualified for common helpers
import dream_rangefinder/version.{type Version, parse, to_string}

// ✅ Good: Qualified when module name adds context
version.compare(a, b)
```

---

## 7. Config Records for Multi-Parameter Functions

**Rule**: When a function has many parameters (especially of similar types), use a config record with named fields.

**Why**: Named fields are self-documenting and prevent argument reordering mistakes.

---

## Summary

These standards exist to make Dream Rangefinder predictable and debuggable. When in doubt:

1. **Be explicit** — pass data, don't capture it
2. **Be flat** — extract helpers, don't nest
3. **Be descriptive** — name things clearly
4. **Be consistent** — follow existing patterns

Standards evolve. If you think a rule should change, open an issue to discuss.

