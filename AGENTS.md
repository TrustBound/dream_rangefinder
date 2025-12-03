# AGENTS notes for Dream Rangefinder

This file is a reminder of things the AI agent (and future maintainers) tends to get wrong or forget, especially around Gleam and this codebase.

It is **not** user-facing documentation. It exists to reduce repeated mistakes.

## 1. Gleam Functions & Named Arguments

- Gleam **does** support labeled/named arguments, but **only** when the function is defined with labeled parameters.
- If a function is defined with positional parameters, you cannot add labels at the call site.
- For complex, multi-parameter APIs in this project, we prefer **config records** with named fields rather than long positional argument lists.

## 2. Imports & Namespaces

- In Gleam, importing specific names from a module using `{...}` **also** brings the module name into scope.
  - `import dream_rangefinder/version.{parse, to_string}` imports `version` and the unqualified values `parse` and `to_string`.
- Only use `as` when you genuinely need to distinguish between two different modules with the **same** final name.

## 3. Type Imports

- To import a **type** unqualified, use the `type` syntax:
  - `import dream_rangefinder/version.{type Version}`
  - Then use `Version` directly.
- Importing a constructor or value without `type` does **not** make it available as a type.

## 4. Reserved Words & Module Names

- `assert` is a **reserved word** in Gleam.
  - Do **not** use it as a directory or module name.

## 5. Pattern Matching & Blocks

- In `case` expressions, each branch must return an expression. If multiple expressions are needed, wrap them in `{ ... }`.

## 6. List Helpers

- `gleam/list` does **not** have `concat` the way some other languages do.
  - Use `list.append(left, right)` to append one list to another.

## 7. Never Filter Debug Output

- When debugging (especially test failures, compilation errors, or runtime issues), NEVER use grep, tail, head, or any other filtering tools on the output.
- Always run commands with full unfiltered output (e.g., `gleam test` not `gleam test | grep something`).
- Filtering hides critical error messages, stack traces, and context that are essential for understanding what's wrong.

## 8. gleam/io Module

- The `gleam/io` module does NOT have a `debug` function.
- Available functions are: `print`, `println`, `print_error`, and `println_error`.
- To debug values, use `string.inspect(value)` and print the result.

## 9. Check STANDARDS.md Before Designing APIs

- Before introducing new modules, types, or APIs, re-read `STANDARDS.md`.

## 10. When Unsure About Gleam Semantics

- Do **not** guess about core language or standard library behavior.
- Consult the Gleam tour or official docs.

This file should grow over time as more recurring pitfalls are discovered.

