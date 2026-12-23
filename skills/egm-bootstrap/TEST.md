# Verification and Evaluation Commands for `egm-bootstrap`

Frontmatter and link checks run in `pytest tests/unit` (see [TESTING.md](../../TESTING.md)).

## Manual Verification Scenarios

1. **Small Tree Execution (Sequential)**:
   - Target a directory with 2-5 subdirectories.
   - Verify that the agent executes sequentially without spawning subagents.
   - Verify generated `README.md` files contain Interface, Invariants, Side Effects, and relative links.
2. **Safety Gate Threshold (>15 Subdirectories)**:
   - Target a directory with 16+ subdirectories.
   - Verify that discovery pauses upon reaching >15 directories and requests user confirmation in chat before proceeding.
   - Verify that the question states the cost: up to 5 parallel workers and at least one scout per code directory.
3. **Subagent Halting Gate**:
   - Run in an environment without task delegation tools.
   - Verify that the prominent halting banner is displayed and execution stops immediately.
4. **Scout Coverage**:
   - Make one scout chunk fail or under-report its `files_read`.
   - Verify that the worker retries it once, keeps the covered results, adds the `(Documentation incomplete: ...)` marker to each section, and that the final report names the directory, the uncovered range, the reason, and the rerun command.
5. **Rust and Flutter Verification Commands**:
   - Target a Cargo workspace with a Flutter client.
   - Verify that each crate README records `cargo test -p <package>` with the package name from its `Cargo.toml`, the client README records `flutter test`, and none of them is executed.
