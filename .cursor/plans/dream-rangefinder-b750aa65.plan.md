<!-- b750aa65-239a-488c-92c6-9df1c3d6f52f 64fd8946-fd61-4624-ba1e-c81fdae1256c -->
# Simple HTTP + Dependency Injection Refactor

## Design Decisions

1. **No global Dependencies bundle** - pass individual deps, more explicit
2. **Delete deps.gleam entirely** - types live where they're used
3. **Builder API for top-level** - optional http_client override
4. **Module-specific contexts** - tester uses TestContext for its 3+ deps

## Type Locations

| Type | Location | Used By |
|------|----------|---------|
| `Console` | `types.gleam` | hex_client, tester, constraint_matrix, jobs |
| `FileSystem` | `types.gleam` | project, config, toml_parser, tester |
| `ShellRunner` | `types.gleam` | tester only |
| `TestContext` | `tester.gleam` | tester (bundles fs + shell + console) |

## Execution Order

### Phase 1: Create types.gleam

Create [src/dream_rangefinder/types.gleam](src/dream_rangefinder/types.gleam):

```gleam
pub type Console { Console(println: fn(String) -> Nil) }
pub type FileSystem { FileSystem(read: ..., write: ..., delete: ..., is_file: ...) }
pub type ShellRunner { ShellRunner(run: ..., run_with_output: ...) }

pub fn production_console() -> Console
pub fn production_filesystem() -> FileSystem
pub fn production_shell() -> ShellRunner
pub fn silent_console() -> Console
```

Run `gleam build`

### Phase 2: Update hex_client.gleam

- Accept `http_client: client.ClientRequest` + `console: Console`
- Remove all auth logic (header is on client)
- Update tests
- Run `gleam test`

### Phase 3: Update jobs.gleam

- Accept `http_client` + `console`
- Thread to hex_client
- Run `gleam test`

### Phase 4: Update constraint_matrix.gleam

- Accept `http_client` + `console`
- Thread to hex_client
- Run `gleam test`

### Phase 5: Update project.gleam, config.gleam, toml_parser.gleam

- Accept `filesystem: FileSystem`
- Run `gleam test`

### Phase 6: Update tester.gleam

- Update `TestContext` to hold `filesystem`, `shell`, `console`
- Use context instead of individual params internally
- Run `gleam test`

### Phase 7: Update analyze.gleam

- Accept `http_client` + `filesystem` + `console`
- Thread to sub-modules appropriately
- Direct FFI calls for timestamps (no Clock)
- Run `gleam test`

### Phase 8: Add Builder API to dream_rangefinder.gleam

### To-dos

- [ ] Add hexdocs to version.gleam
- [ ] Add hexdocs to toml_parser.gleam
- [ ] Add hexdocs to hex_client.gleam
- [ ] Add hexdocs to constraint_matrix.gleam
- [ ] Add hexdocs to jobs.gleam
- [ ] Add hexdocs to tester.gleam
- [ ] Add hexdocs to analyze.gleam
- [ ] Add hexdocs to cli.gleam
- [ ] Add hexdocs to format.gleam, result.gleam, project.gleam, config.gleam
- [ ] Add hexdocs to dream_rangefinder.gleam (main entry)