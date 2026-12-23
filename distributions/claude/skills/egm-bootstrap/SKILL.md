---
name: egm-bootstrap
license: Apache-2.0
disable-model-invocation: true
description: Bootstrap directory README.md files across a repository subtree.
---

# EGM Peanuts and Hay Bootstrap (`egm-bootstrap`)

When running in Codex or ChatGPT Work, first read [Codex integration](../../docs/codex.md).
In Claude Code or Cowork, read `${CLAUDE_PLUGIN_ROOT}/docs/claude.md` first.

## Overview

This skill automates the creation, correction, formatting, and correctness
verification of Elephant-and-Goldfish Model (EGM) compliant `README.md` files
across a directory tree. It establishes clear architectural contracts
(interfaces, invariants, and side effects) for both human developers and AI
assistants.

*   **Peanuts**: Leaf-level Component Package READMEs containing specific file
    contracts.
*   **Hay**: Parent-level Repository Blueprints that roll up child interface
    contracts into high-altitude indexes.

## Delegation

A Goldfish runs in a fresh context with no conversation history. Spawn each
subagent with your harness's subagent tool (Antigravity: `invoke_subagent`; Claude Code: `Agent`; Codex: `spawn_agent`). Each subagent is defined in `agents/<file>.md`, and its
frontmatter `name` (for example `egm-zoom-out`) is the subagent type to request
where your harness registers named subagents. Otherwise spawn a general-purpose
subagent and tell it to read that persona file first. Pass the prompt verbatim
and wait for the report. If your harness cannot nest subagents,
use direct dispatch instead of the synthesizer. See `docs/harnesses.md`.
If your harness has no subagent tool, run the scout steps inline.

## Inputs

*   **`path`**: The target root directory path to bootstrap (Required).
*   **`is_worker`**: Internal parameter. `true` if executing as a worker
    Sub-Orchestrator (Optional, default: `false`).
*   **`sub_tree_root`**: Internal parameter. The root path of the assigned
    subtree partition (Optional).
*   **`target_filename`**: Target contract filename to generate or update
    (Optional, default: `"README.md"`). Supports alternate blueprint filenames
    such as `"EGM.md"` when pre-existing human-maintained READMEs must not be
    modified.

## Execution Constraints (CRITICAL)

1.  **No Code Generation**: You are strictly limited to documentation. Do not
    write or refactor any functional source code.
2.  **VCS Isolation**: Do not perform any version control commits (`git commit`,
    `git add`). All filesystem changes must be written locally using standard
    file-writing tools. Tracking
    and submitting is deferred to the human user.
3.  **Temporary File Isolation**: Each worker keeps its status, checkpoint,
    and log files in its own directory outside the workspace (host scratch or
    `mktemp -d`), never a fixed, shared path. If neither exists, skip them.
4.  **Tool Usage (CRITICAL)**: Use your shell, file-reading, file-writing, and file-editing tools for directory discovery and contract/README
    generation. Write clean Markdown directly during generation (standard
    headers, tables, and fenced code blocks). Do not execute
    repository-provided code, including formatters, plugins, scripts, build
    scripts (`build.rs`), or executable configuration. Record verification
    commands for the reader without running them.
5.  **Subagent Delegation**: Spawn sub-orchestrator workers in parallel,
    never more than 5.
6.  **Mandatory Safety Gate (CRITICAL)**: If you discover more than 15
    subdirectories, you MUST immediately request user approval (using a structured question tool, if your harness has one, or plain chat) before proceeding with full-tree execution
    or spawning workers.

---

## Workflow

### Step 0: Ecosystem & Verification Discovery

1.  Inspect the repository root, and its first level of directories, for
    package manifests:
    *   Rust: `Cargo.toml` -> `cargo test --workspace` when it declares a
        `[workspace]`, otherwise `cargo test`
    *   Dart / Flutter: `pubspec.yaml` -> `flutter test` when it depends on the
        `flutter` SDK, otherwise `dart test`
    *   None found: `<test-command>`
2.  Record each as `VerificationCommand` with the directory of its manifest,
    to populate generated README contracts. A repository with a Rust backend
    and a Flutter client has one command per manifest root.

---

### Step 1: Startup Branching Control

1.  Check the `is_worker` input parameter.
2.  If `is_worker` is `true`, jump directly to **Step 4: Sub-Orchestrator Worker
    Flow** to process the assigned `sub_tree_root`.
3.  If `is_worker` is `false` or unset, proceed as the Root Orchestrator to
    **Step 2: Incremental Scoping & Safety Gate**.

---

### Step 2: Incremental Scoping & Safety Gate (Root Orchestrator)

1.  **Incremental BFS Discovery**: Map the target `path` tree level-by-level
    (BFS) using a directory queue, listing one directory level at a time. (CRITICAL: never run a recursive search such as `find` or `ls -R`.)

    *   Preserve intermediate folder nodes.
    *   Ignore symbolic links to prevent infinite recursion.
    *   Ignore hidden, system, and build-output directories (`.git`,
        `.antigravity`, `.claude/worktrees`, `target`, `.dart_tool`,
        `.pub-cache`, `build`, `third_party`).
    *   Read `.gitignore` and `.egmignore` (if present) and ignore matching glob patterns.
    *   Preserve package manifests (`Cargo.toml`, `pubspec.yaml`, and
        `buf.yaml` for Protobuf modules) in the discovery map to extract
        verification targets later.

2.  **Safety Gate & Spawning Approval (CRITICAL)**: During the BFS
    loop, if the total running count of discovered directories exceeds **15**,
    immediately pause discovery and request user approval (using a structured question tool, if your harness has one, or plain chat) to warn the user and request approval
    for full-tree execution:

    *   `question`: "The target directory tree contains more than 15
        subdirectories. This is a large execution scope: up to 5 parallel
        workers, and at least one scout per code directory (one per ~1,500
        lines of source). Do you want to proceed with full-tree
        bootstrapping?"
    *   `options`: `["Yes, proceed with full tree bootstrapping",
        "No, abort execution"]`
    *   (CRITICAL: After requesting approval, you MUST wait for the user's
        response before continuing or spawning any workers).
    *   If the user selects abort, terminate execution immediately.

3.  **Bottom-up Post-Pruning Pass**: Once mapping is complete (and approved),
    walk the mapped tree bottom-up (leaves to root). Filter out non-code and
    test-only directories:

    *   *Source Code Files*: Files matching recognized source code, schema, and
        contract extensions:
        - Rust: `.rs`
        - Dart / Flutter: `.dart`
        - gRPC & PostgreSQL schemas: `.proto`, `.sql` (DDL and migrations)
        - Scripts: `.sh`, `.bash`
        - Gateway & identity configuration: Kong declarative configuration
          (`kong.yml`, `kong.yaml`) and Keycloak realm exports (`realm-*.json`,
          `*-realm.json`), matched by name
        (Excludes manifests, lockfiles, test fixtures, documentation, and
        generated code: `*.g.dart`, `*.freezed.dart`, `*.mocks.dart`,
        `*.pb.dart`, `*.pbenum.dart`, `*.pbjson.dart`, `*.pbgrpc.dart`, and
        Rust code generated into `OUT_DIR`. Document the `.proto` source
        instead of the code generated from it.)
    *   *Test Directory Exclusion*: Exclude directories containing exclusively
        test code (e.g. named `tests`, `test`, `integration_test`,
        `test_driver`, `benches`, or containing only files matching
        `*_test.*`).
    *   *Non-Code Filtering*: Exclude any directory that contains no source code
        files AND contains no subdirectories with code. Retain empty
        intermediate folders only if they have child directories that contain
        code.

4.  Calculate the total count of pruned directories and maximum depth. Proceed
    to **Step 3: Execution Strategy Selection**.

---

### Step 3: Execution Strategy Selection (Root Orchestrator)

1.  **Direct Execution Strategy (Directory Count <= 5)**:

    *   If the total count of pruned directories is 5 or fewer, execute the bottom-up
        documentation directly in the current thread.
    *   Jump to **Step 4: Sub-Orchestrator Worker Flow** (treating the Root
        Orchestrator as the worker for the entire `path`), and then proceed to
        **Step 5: Root Compilation & Termination**.

2.  **Parallel Subagent Swarm Strategy (Directory Count > 5)**:

    *   (CRITICAL: If Directory Count > 15, you MUST verify that you have
        received explicit user approval before proceeding. If not yet approved,
        request approval immediately and wait for the user's response before
        spawning workers).
    *   Partition the discovery map into independent subtree branches using the
        **Adaptive Depth Partitioning Algorithm**:
        1.  Set `depth = 1`.
        2.  Extract directory nodes from the discovery map located at the
            current `depth`.
        3.  If the count of nodes at `depth` is between 3 and 5: select these
            nodes as subtree partition roots.
        4.  If the count of nodes at `depth` < 3: increment `depth` (up to a max
            of 3) and repeat step 2.
        5.  If the count of nodes at `depth` > 5: group the largest branches (by
            total nested folder count) into 3-4 separate partitions, combine the
            remaining small branches into a single fallback partition subtree,
            and select these as partition roots.
        6.  Fallback: If `depth` reaches 3 and count is still < 3, select the
            immediate children of the root (or fall back to sequential
            execution).
    *   **Spawn Sub-Orchestrators**: For each partition subtree root,
        use your harness's subagent tool to spawn a parallel worker:
        *   Subagent: `egm-bootstrap-orchestrator` (`agents/bootstrap_orchestrator.md`) (or a general-purpose subagent)
        *   `Prompt`: "Run egm-bootstrap with path=`[path]`,
            is_worker=true, sub_tree_root=`[partition_root]`,
            target_filename=`[target_filename]`."
    *   **Worker Cap**: Spawn the Sub-Orchestrators in parallel, never more
        than 5.
    *   Go idle and wait for all worker subagents to return their JSON subtree
        index payloads. Jump to **Step 5: Root Compilation & Termination**.

---

### Step 4: Sub-Orchestrator Worker Flow

1.  **Scout Registration**: Use a read-only `goldfish-explorer` scout. Where your harness supports defining subagents at runtime, register it with:

    *   `name`: `goldfish-explorer`
    *   `description`: `Read-only codebase explorer scout.`
    *   `system_prompt`: >- You are a read-only codebase explorer. Your task is
        to analyze the source files in the target directory and return a
        concise, factual summary. Do not write or modify any files. Do not
        execute repository-provided code or verification commands. Return a
        JSON object containing the directory's public symbols (interface),
        invariants, side effects, and every read as `path:start-end`, matching
        schema: {"interface": [], "invariants": [], "side_effects": [],
        "files_read": []}. Never infer RPC methods,
        routes, status enums, or invariants from file or directory names
        alone; cite the exact `[file:symbol_or_flag]` for every entry, and
        output `["None"]` if no explicit invariants or side effects exist in
        code.
    *   `enable_write_tools`: `false`
    *   `enable_subagent_tools`: `false`

2.  **Post-Order Traversal**: Walk the assigned `sub_tree_root` (or `path`) in
    post-order (deepest leaves first). For each directory `D`:

    *   **Correction & Modification Policy**: Always scan `D`'s code with
        `goldfish-explorer`. If `target_filename` (default: `README.md`)
        already exists in `D`, read it (never blindly overwrite), extract its
        public symbols, invariants, and side effects as JSON
        (`{"interface": string[], "invariants": string[], "side_effects":
        string[]}`), merge them with the code-verified scout output, and edit
        the file to be EGM compliant while preserving developer notes.

    *   **Scout Spawning & Constraints**: Spawn `goldfish-explorer` for `D`.

        *   *Scout Constraints*: No per-directory or per-file byte cap; every
            non-test file in `D` is read in full. Bound each scout call to
            about **1,500 lines** of source instead: list top-level definitions
            (class/func/def/route/flag lines) with your search tool, cut the
            directory's files into chunks at those boundaries (never mid-body;
            small files share a chunk), spawn one `goldfish-explorer` per
            chunk in parallel, at most 5 at a time (queue the rest), and merge
            their JSON. Give each chunk the file's `use` / `import` lines and
            top-level definition list so it can judge visibility (`pub`,
            `pub(crate)`, or a Dart name without a leading `_`). Scouts cannot
            list directories: give each chunk explicit paths and line ranges,
            and before merging check that each scout's `files_read` covers its
            assignment. Check `Cargo.toml` / `pubspec.yaml` dependencies and
            `use` / `import` statements before attributing an RPC service,
            schema, or message type to a local file (for example, types that
            `tonic-build` generates belong to the crate that compiles the
            `.proto`). Read non-test files in this order:
            1.  Contracts, schemas, and manifests (`.proto`, `.sql` DDL and
                migrations, `Cargo.toml`, `pubspec.yaml`, Kong and Keycloak
                configuration, Rust `pub trait` ports, Dart `abstract`
                classes); extract exact service and RPC names, DDL table
                names, Kong routes, Keycloak roles, and crate or package names.
            2.  Module entry points (`main.rs`, `lib.rs`, `mod.rs`, `build.rs`,
                `lib/main.dart`, or files matching the directory name), then
                production source/query files alphabetically.
            3.  Other configuration: up to 200 lines each (800 in config-only
                directories).
            4.  Tests (`*_test.*`, files under `tests/` or `test/`, and Rust
                `#[cfg(test)]` modules): ignore entirely, including in hybrid
                directories.
        *   *Scout Fault Tolerance*: Re-run once any scout that fails, times
            out, or under-reports coverage. If the re-run also fails, times
            out, or under-reports, keep every result backed by `files_read`,
            add `(Documentation incomplete: scout failed: <uncovered
            path:start-end>)` to each of `D`'s three sections, record `D` with
            the uncovered ranges and the reason, and continue. On a later run,
            remove a marker once its range is covered.

    *   **Parent Context Propagation**: Pass the merged interface summaries of
        `P`'s immediate children (from this run, or the Correction Policy
        merge) into the prompt of `P`'s scout.

    *   **Verification Command Target Lookup**: Record a command in the
        Verification section from the discovered `VerificationCommand` or the
        manifest in `D` or its nearest ancestor. Do not run it.
        *   Rust: inside a workspace member, record `cargo test -p
            <package>`, where `<package>` is the `[package] name` in the
            member's `Cargo.toml` (not the directory name). At a workspace root,
            record `cargo test --workspace`.
        *   Dart / Flutter: record `flutter test` (or `dart test` for a package
            without the `flutter` SDK) to run from the directory of the
            nearest `pubspec.yaml`.
        *   If no verification command is identified, omit or use a placeholder.

    *   **Directory Classification & Template Generation**: Generate or correct
        `target_filename` using your file-writing tool or your file-editing tool based on
        `D`'s classification.

        *   **Component Package (Peanut)**: `D` contains direct source code
            files. Use the **Component Package README Template**. (If it also
            has child subdirectories, include relative links to their contracts
            in the Interface section).
        *   **Repository Blueprint (Hay)**: `D` contains no direct source code
            files, but contains subdirectories with code contracts. Use the
            **Intermediate Blueprint README Template**.
        *   **Link Formatting Policy (CRITICAL)**:
            1.  **Relative Links to Existing Files Only**: Use relative links
                (`./child/${target_filename}`, `../sibling/${target_filename}`)
                only for directories in the pruned `subtree_index` that contain
                a real `${target_filename}`. Link `./child/SKILL.md` for skill
                directories, or use an unlinked bullet. Never link a contract
                file that does not exist.
            2.  **Absolute Links**: Use standard URLs or repository paths
                for referencing files outside the package subsystem (e.g.,
                cross-package dependencies).

    *   **Markdown Formatting**: Immediately after writing or correcting
        `target_filename` in `D`, check its markdown formatting (valid headers,
        tables, and code fences) yourself. Do not run a repository formatter.

3.  **Worker Reporting**: Once the assigned subtree is fully traversed, compile
    the `subtree_index` array containing the `path`, `summary`, `interface`,
    `invariants`, and `side_effects` for every processed directory, plus an
    `incomplete` array (`path`, `ranges`, `reason`) for directories recorded
    as incomplete.

4.  If `is_worker` is `true`, read the [Worker Return Interface Schema](references/worker-return.schema.json)
    relative to this skill directory, then return a matching JSON payload to
    the Root Orchestrator and terminate. If
    `is_worker` is `false` (sequential mode), proceed directly to **Step 5: Root
    Compilation & Termination**.

---

### Step 5: Root Compilation & Termination (Root Orchestrator)

1.  **Receive Worker Payloads**: Collect the JSON `subtree_index` payloads
    returned by all parallel Sub-Orchestrators, and merge their `incomplete`
    arrays into the root's list for Step 5.6.

    *   **Root Fault Tolerance**: If a parallel worker fails or times out, log a
        warning, insert a placeholder warning link (`[Subtree Root]
        (Documentation failed / Subagent execution timeout)`) in the root
        Blueprint's subdirectory index, and complete the remaining compilation.
        (Worker failures leaving partial files are handled as an incremental
        progress feature; the Correction Policy allows resuming on subsequent
        runs).

2.  **Intermediate Directory Documentation**: Identify any intermediate
    directories sitting between the root `path` and the partitioned subtree
    roots.

    *   Process these intermediate directories sequentially bottom-up.
    *   Generate Intermediate Blueprint contract files using the compiled summaries
        returned by the workers.
    *   Ensure clean formatting and valid relative links for each Intermediate
        Blueprint contract file.

3.  **Root Directory Documentation**: The target root `path` of the execution is
    *always* classified as the **Repository Root (Blueprint / Hay)**.

    *   Check if `target_filename` already exists in `path`. If present, apply the
        **Correction & Modification Policy** to read and retain the existing
        title, metadata, and architectural overview at the top of the root
        contract file.
    *   Check if `path` itself contains any direct source files. If present,
        spawn a `goldfish-explorer` scout for `path` to extract local symbols
        and invariants, appending them under the optional `## Local Interface &
        Invariants` section.
    *   Compile the final root `target_filename` using the **Repository Root Blueprint
        Template**, rolling up all top-level subdirectory boundaries. Ensure any
        root architecture or sequence diagrams strictly match the synchronous /
        asynchronous boundaries, operation names, and storage backends in the
        child `subtree_index` payloads without inventing unverified nodes.
    *   Write the root `target_filename` using your file-writing tool.

4.  **Final Correctness Verification (CRITICAL)**: You MUST perform a final
    verification pass across ALL created and modified contract files in the
    `subtree_index` (including all child package contracts like `pkg1/${target_filename}`
    and `pkg2/${target_filename}`) as a correctness check before concluding work. You
    MUST explicitly read every single created or modified contract file
    to verify its content. Do not skip any child contract files. Verify:

    *   **EGM Compliance & Code Grounding**: Ensure `Interface`, `Invariants`,
        and `Side Effects` sections exist, cite real code symbols/flags/tables
        from the scout extraction, and contain zero speculative or unverified
        claims.
    *   **Markdown Syntax**: Ensure clean headers, valid tables, and proper code block fences.
    *   **Valid & Resolvable Links (CRITICAL)**: Ensure all subdirectory and
        sibling links use valid relative paths (`./subdir/${target_filename}` or
        `./subdir/SKILL.md`), and explicitly verify that every referenced target
        file actually exists on the filesystem. Remove or correct any broken
        relative references.
    *   **Valid Targets**: Verify each recorded command matches the project:
        every `cargo test -p <package>` names a package that exists in the
        workspace, and every `flutter test` / `dart test` runs from a
        directory with a `pubspec.yaml`.

5.  **Optional Drift Review (CRITICAL)**: After verification, ask the user (using
    a structured question tool, if your harness has one, or plain chat) to offer running a drift report
    on the generated documentation updates:

    *   `question`: "Do you want to run the EGM Drift Report on the generated
        contract updates to check for consistency with the codebase?"
    *   `options`: `["(Recommended) Yes, run drift report on modified contracts",
        "No, skip drift review"]`
    *   If the user selects "Yes", run the `egm-drift-report` skill targeting
        the modified contracts to verify both missing code coverage and
        doc-to-code hallucinations (verifying every documented method, route,
        enum, database table, and invariant against local source files and
        recording discrepancies in the drift report for human triage). (Note:
        While `egm-drift-report` is often used for design documents, it can be
        applied to EGM-compliant contracts as a variant).

6.  **Incomplete Report**: For each incomplete directory, print its path
    relative to `path`, the uncovered `path:start-end` ranges, the reason, and
    the rerun command `egm-bootstrap path=<path>` (plus `target_filename` if
    set); then stop. If none is incomplete, terminate execution successfully.

---

## Templates

Before writing any contract file, read the
[README templates](references/templates.md) relative to this skill directory.
It defines the **Component Package (Peanuts)**, **Repository Root (Blueprint /
Hay)**, and **Intermediate Blueprint** README templates referenced above.
