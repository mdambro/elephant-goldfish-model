# Rust Standard

This standard defines the quality bar for designs and implementation plans
that target Rust. In this distribution of EGM, Rust is the default language,
Clean Architecture (Section 5) is the default layout, and Section 6 lists the
default stack.

## Core Principle

A document passes if a competent Rust engineer, unfamiliar with the codebase,
can implement it idiomatically without guessing how data is owned, how errors
flow, how components are made polymorphic, or how work runs concurrently, and
if every design pattern it uses solves a problem the document states.

Patterns are tools, not goals. A design fails this standard both when it leaves
a Rust decision open and when it adds an abstraction that no stated
requirement needs.

## 0. Applicability (Language Default)

*   **Rust by Default**: A document targets Rust unless its `Language` header
    field or its Technical Plan names another language.
*   **Other Languages**: If the document names another language, this standard
    does not apply. The reviewer returns one line stating that and no findings.
*   **Missing Language Field**: Treat the document as Rust and report the
    missing `Language` field once as a Nit.
*   **Mixed Systems**: If only some components are Rust, apply this standard to
    those components and to their boundaries (FFI, wire formats, process
    boundaries).

## 1. Feature-Level Decisions (Architecture)

The feature specification must make these decisions explicitly when they apply.
They are architecture, so they belong above the implementation plan.

*   **Crate and Module Boundaries**: Which crates exist and which depend on
    which. Use a Cargo workspace when layers must not depend on each other (for
    example, a domain crate that cannot reach infrastructure). Cargo enforces
    that direction and rejects cycles. Do not split into crates without a
    boundary or build-time reason; a single crate with modules is acceptable.
*   **Domain Model**: Make invalid states unrepresentable.
    *   Use `enum` for closed sets of alternatives and for entity states loaded
        at runtime (from storage, the network, or user input).
    *   Use newtypes with private fields and fallible constructors for
        validated values and identifiers ("parse, don't validate").
    *   Use typestate (one type per state) only for fixed, in-process flows
        such as builders, protocols, and multi-step operations.
    *   Reject structs whose fields are valid only in some states (boolean
        flags plus optional fields that stand for a missing enum).
*   **Error Strategy**: Each layer exposes its own error type, normally an
    `enum` whose variants callers can match. Library and domain crates return
    typed errors (`thiserror` is the common choice). Only the outermost binary
    may collapse errors into an opaque type (`anyhow` or `Box<dyn Error>`).
    State where errors are mapped to external codes (HTTP status, exit codes).
    Expected failures never `panic!`.
*   **Polymorphism**: Use an `enum` when the set of variants is closed and
    owned by this codebase. Use a `trait` when other code must add
    implementations (repositories, gateways, plugins). Prefer generics (static
    dispatch); use `dyn Trait` only for runtime selection, heterogeneous
    collections, or dependency injection at the composition root. State the
    choice and the reason.
*   **Ownership and Sharing**: State who owns each long-lived value. Shared
    state uses `Arc` (with `Mutex` or `RwLock` when mutated) or message passing;
    name which. Model relationships between entities with identifiers, not
    graphs of references.
*   **Concurrency and Async**: State whether the feature needs `async`. If it
    does, name the runtime (for example `tokio`). Traits shared across tasks
    require `Send + Sync`. Blocking work (file I/O, CPU-bound work, blocking
    clients) is isolated from async executors.
*   **Unsafe Code**: None by default; crates that do not need it declare
    `#![forbid(unsafe_code)]`. If `unsafe` is required, isolate it in a small
    module with a safe API and document the invariants each `unsafe` block
    relies on.
*   **Dependencies**: Prefer the standard library and established crates over
    custom code. Justify each new crate by need, maintenance activity, and
    license. Do not add a crate for a few lines of code.
*   **Single Responsibility (Author Preference)**: Each module, type, and
    function has one reason to change. A use case is a struct that holds its
    dependencies (ports, configuration) and has one public `execute` method.
    A business rule is a function (Section 6); it becomes a type only when it
    holds configuration or a dependency. One repository trait serves one
    aggregate. Adapters (HTTP handlers, gRPC services, Tauri commands, Dioxus
    server functions) only translate between the transport and a use case. A
    use case that grows a second responsibility is split, and the two are
    composed by a third use case or by the caller.
*   **Encapsulation at the Module**: A module groups what changes together and
    keeps the rest private: a use case module holds its command, its error, its
    own rules, and the use case; code shared by several use cases lives in its
    own module (for example `ports`, `rules`). Files follow modules, not types:
    do not create one file per type, a `mod.rs` that only re-exports one file,
    or a type or function for a step used once. State the modules of each
    crate and what each one makes public.
*   **Validation**: Format invariants of a single value (an email, a code, a
    range) belong to a domain newtype with a fallible constructor
    (`TryFrom`, `FromStr`, or `parse`) and the domain error type. Business
    rules that combine fields, depend on state, or need I/O belong to the
    application layer as `validations_rs` rules (Section 6), run at the start
    of the use case. State which rule protects each invariant and its code.
*   **Identity and Edge**: For a service that a client outside the private
    network calls, state the route each call takes through the gateway
    (Section 5, Edge Security), the roles or ownership each RPC requires, the
    use case rule that checks them, and every exception to the gateway rule
    with its reason.

## 2. Implementation-Level Decisions (Zero-Decision Rust)

The implementation plan must leave no Rust decision to the implementer. In
addition to the Implementation Readiness Standard, it must specify, where
applicable:

*   **Cargo Changes**: Exact crate names, version requirements, enabled
    features, and whether each dependency belongs to the workspace or a single
    crate. State the edition and `rust-version` (MSRV) for new crates.
*   **Public API Signatures**: Rust signatures for every new public function,
    method, and trait, including visibility (`pub`, `pub(crate)`), parameter
    types, return types, and trait bounds. Parameters that only read take
    borrowed types: `&str` over `&String`, `&[T]` over `&Vec<T>`, `&T` over
    `&Box<T>`. Lifetimes appear only where a type stores a reference.
*   **Error Types**: Every new error `enum` with its variants, the `From`
    conversions that enable `?` across layers, and the mapping to external
    codes.
*   **Traits**: Methods, `Send + Sync` bounds, and whether the trait is used as
    `dyn` (then it must be dyn-compatible). For async methods behind `dyn`,
    state the mechanism (for example `async-trait` or boxed futures), because
    native `async fn` in traits is not dyn-compatible.
*   **Derives and Trait Implementations**: Which of `Debug`, `Clone`, `Copy`,
    `PartialEq`, `Eq`, `Hash`, `Default`, `Serialize`, and `Deserialize` each
    new type implements. Secrets implement `Debug` and `Display` by hand so
    they do not leak into logs.
*   **Resource Cleanup**: Locks, transactions, and handles are released by RAII
    guards. The plan does not rely on `Drop` for effects that must happen (for
    example, flushing data that cannot be lost).
*   **Tests**: Unit tests in `#[cfg(test)] mod tests` next to the code,
    integration tests in `tests/`, doc tests for public APIs, and test doubles
    as trait implementations. Name the specific cases, including error paths.
*   **Verification Commands**: At minimum `cargo fmt --check`,
    `cargo clippy --all-targets --all-features -- -D warnings`, and
    `cargo test --all-features`. Add `cargo doc --no-deps` when public APIs
    change. Warnings are denied by the command or CI configuration, never by
    `#![deny(warnings)]` in source.
*   **Naming**: Follow the Rust API Guidelines: `snake_case` for functions and
    modules, `UpperCamelCase` for types, and the `as_` (cheap borrow), `to_`
    (expensive conversion), and `into_` (consumes `self`) prefixes.

*   **Layering**: State which crate (Section 5) each new type belongs to, and
    show that no dependency points outward.

## 3. Pattern Selection

Use a pattern when its problem appears in the document. Flag a pattern that is
used without its problem as well as a problem left without a pattern.

| Problem in the document | Pattern | Do not use when |
| --- | --- | --- |
| A primitive carries meaning or validation (IDs, emails, money, units). | Newtype with private field and fallible constructor. | The value has no invariant and no risk of being confused with another. |
| A type has many optional settings; Rust has no default or named arguments. | Builder (by value, or `&mut self` for conditional steps); `build()` returns `Result` when combinations can be invalid. | Two or three fields; use a constructor or `Default` with struct update syntax. |
| An algorithm must vary, or a layer must not depend on a concrete implementation. | Strategy: a trait (generic or `dyn`) or a closure bound such as `F: Fn(..)`. | Only one implementation exists and no test double is needed. |
| Actions must be stored, queued, retried, logged, or undone. | Command: a trait object, a function pointer, or a boxed closure. | The action runs once, immediately; a function call is enough. |
| A resource must be released on every exit path, including `?` and panics. | RAII guard with `Drop`; consuming methods (`commit(self)`) end its use. | The effect must happen even if the process aborts. |
| An operation is valid only in some states of a fixed flow. | Typestate: one type per state, transitions take `self`. | The state is only known at runtime; use an `enum`. |
| A `&mut self` method blocks borrowing other fields. | Split the struct into smaller structs and borrow fields independently. | Splitting creates types with no meaning of their own. |
| An enum variant must change while only `&mut` is available. | `mem::take` or `mem::replace`. | The method can take `self` by value and return the new state. |
| A fallible function consumes an argument the caller may need to retry with. | Return the consumed argument inside the error. | The argument is cheap to recreate. |
| A trait bound is repeated and hard to read (often closures returning `Result`). | A named trait with a blanket implementation. | The bound appears once. |
| Layers must not depend on each other. | Separate crates in a workspace. | The project is small and modules make the boundary clear. |

## 4. Anti-Patterns

Report these as findings:

*   **Clone to Satisfy the Borrow Checker**: `.clone()` used to silence a borrow
    error instead of borrowing, restructuring, or `mem::take`. `Arc::clone` and
    `Rc::clone` are not findings; clones that create an intended independent
    copy are not findings.
*   **Deref Polymorphism**: Implementing `Deref` to emulate inheritance or base
    classes. Use traits with default methods or explicit delegation.
*   **`#![deny(warnings)]` in Source**: Breaks builds on compiler upgrades. Deny
    warnings in CI or name specific lints in `[lints]` or `[workspace.lints]`.
*   **`#[non_exhaustive]` Inside One Workspace**: Forces wildcard arms and
    removes the compile error that points to unhandled new variants. Reserve
    it for types published to external users.
*   **Panics on Expected Paths**: `unwrap`, `expect`, indexing, or `panic!` in
    non-test code where the failure is possible, unless the document states the
    invariant that makes it impossible.
*   **Stringly-Typed Design**: `String` or `bool` used for identifiers, states,
    or units that have a fixed set of values or an invariant.
*   **Borrowed Owned Types in Parameters**: `&String`, `&Vec<T>`, or `&Box<T>`
    parameters.
*   **Global Mutable State**: Static singletons for configuration or services.
    Pass configuration as a value (often `Arc<Config>`) from the composition
    root.
*   **Speculative Abstraction**: Traits with one implementation and no test
    double, generic parameters only ever used with one type, typestate for
    runtime state, or crates split with no boundary reason. This overlaps the
    Zoom-Out Standard; report it here only for Rust-specific forms.
*   **Blocking Inside Async**: Blocking calls on an async executor thread.
*   **Multi-Responsibility Types**: A use case, service, or "manager" with
    several public operations, or a rule that checks unrelated conditions.
*   **Atomized Code**: One responsibility scattered across many small units:
    a struct or file per trivial rule or helper, `mod.rs` files that only
    re-export, wrapper types or functions that only forward a call, or a trait
    for a one-line operation. It adds indirection without a boundary. Keep a
    single-use step inline or as a private function of the module that uses
    it, and give a rule a type only when it holds state.
*   **Logic in Adapters**: Business rules or validation inside axum handlers,
    tonic services, Tauri commands, Dioxus components, or server functions.
*   **Leaking Transport or Storage Types**: `prost` messages, axum extractors,
    `tokio_postgres::Row`, Tauri or Dioxus types used in `domain` or
    `application`. Map them to domain types in the adapter, with `TryFrom`
    where the conversion can fail.
*   **Gateway Bypass**: A service listener, port, or DNS name that a client
    outside the private network can reach without passing through the
    gateway, other than the peer-to-peer exception in Section 5.
*   **Trusted Identity Headers**: A service that takes the user, roles, or
    tenant from request metadata (`x-user-id`, `x-roles`, consumer headers)
    instead of from a JWT it validates itself.
*   **Weak Client Flows**: The Implicit flow, the password grant (direct
    access grants), a confidential client secret inside a mobile or desktop
    app, login in an embedded WebView, or tokens in plain storage
    (`SharedPreferences`, `UserDefaults`, files, logs).

## 5. Default Architecture

A service is a Cargo workspace with these crates. Use fewer only when the
document justifies it (Zoom-Out Standard, YAGNI).

| Crate | Contains | May depend on |
| --- | --- | --- |
| `domain` | Entities, value objects (newtypes), domain enums and states, domain error enums. Pure logic, no I/O. | `std`, small pure crates (for example `thiserror`, `uuid`) |
| `application` | One module per use case with its command, result, error, own rules, and a use case struct with an `execute` method; ports (repository and gateway traits with `Send + Sync`); shared business rules (`validations_rs`); business-rule configuration as a struct injected with `Arc`. | `domain`, `validations_rs`, `thiserror`; no transport, storage, or UI crates |
| `proto` | Only when gRPC is chosen. The `.proto` files, a `build.rs` that runs `tonic-prost-build`, and the generated code, re-exported. No hand-written logic. | `tonic`, `prost`, `tonic-prost`; build dependency `tonic-prost-build` |
| `infrastructure` | Adapters and the composition root: axum routers and handlers or tonic service implementations, `tokio-postgres` repositories, mapping between transport or storage types and domain types, error mapping to HTTP or gRPC status, configuration loading, `main`. | `application`, `domain`, `proto` (when present), the stack crates |

Rules:

*   **Dependencies point inward**: `infrastructure` → `application` →
    `domain`. `proto` is used only by `infrastructure` and by client crates.
    Generated `prost` types never appear in `application` or `domain`.
*   **REST or gRPC**: The document states the transport. REST uses axum
    handlers. gRPC adds the `proto` crate and tonic services. Both may be
    served from one process; the document states whether they share a port
    (tonic `Routes::into_axum_router`) or use separate listeners.
*   **Contracts**: For gRPC, the `.proto` files are the public contract.
    Changes follow protobuf compatibility rules: never reuse or renumber a
    field; mark removed fields `reserved`.
*   **Frontends**: A Tauri or Dioxus app is its own crate in the workspace. It
    is a delivery adapter, like `infrastructure`: Tauri commands and Dioxus
    server functions call use cases and contain no business rules. A frontend
    that runs on another machine calls the API (REST or gRPC) through a
    client and does not depend on `application`. Dioxus web (WASM) clients
    need gRPC-Web for gRPC.

### Edge Security (Identity and Gateway)

These rules apply to every service that a client outside the private network
calls (the Flutter mobile app, a Tauri or Dioxus app on a user's machine).
Keycloak is the identity provider and Kong Gateway OSS is the only entry
point. [Edge Security Architecture](https://github.com/mdambro/elephant-goldfish-model/blob/main/docs/edge_security/README.md) has
the flow, the settings, and example files.

*   **Single entry point**: All client-to-backend traffic, gRPC included, goes
    through Kong over TLS: `grpcs` on an HTTP/2 listener (`http2 ssl`). Kong
    routes gRPC by full method path with `strip_path: false`. Services have no
    public listener, port, or DNS name. Only Kong's network reaches them, and
    Kong calls them over mutual TLS (`grpcs`, `tls_verify`, a client
    certificate). The Kong Admin API and the Keycloak admin console are not
    reachable from the internet.
*   **Peer-to-peer exception**: Only the peer-to-peer media or data path
    (WebRTC) bypasses Kong. The signaling server is a backend service behind
    Kong like any other (gRPC stream or WebSocket, with the same JWT check).
    TURN credentials are short-lived and issued by an authenticated call.
*   **Client login**: Each app is a public Keycloak client using the
    Authorization Code flow with PKCE (`S256`, enforced on the client). The
    Implicit flow, direct access grants (password), and the device flow are
    off. Login runs in the system browser (AppAuth), redirects to a
    private-use URI scheme or a verified app link, and logout calls the
    Keycloak end-session endpoint.
*   **Tokens**: Access tokens live 5 minutes or less. Refresh tokens rotate on
    every use (Revoke Refresh Token on, maximum reuse 0). An audience mapper
    puts the API audience in `aud`, and a role mapper puts the user's roles in
    a flat `roles` claim of the access token. Apps keep tokens only in the
    Keychain or Keystore (`flutter_secure_storage`) and never log them.
*   **Gateway check**: Kong validates every call with its bundled `jwt` plugin:
    one consumer per realm, one `jwt_secrets` entry (RS256 public key) per
    Keycloak signing key, `key_claim_name: kid`, `claims_to_verify: [exp]`, a
    `maximum_expiration`, and no query-string or cookie tokens. Kong runs
    DB-less: `kong.yml` is versioned, reviewed, and loaded through `POST
    /config`, which takes effect without a restart. A Keycloak key rotation
    adds the new key to `kong.yml` before Keycloak signs with it and removes
    the old key only after the last token it signed has expired. Third-party
    Kong plugins need a stated reason and a maintained release for the
    running Kong version; `kong-plugin-jwt-keycloak` does not have one (its
    tests stop at Kong 1.4).
*   **Service check**: Kong forwards the `authorization` metadata unchanged
    and injects no identity headers. Each service validates the JWT again in
    `infrastructure` (tonic interceptor or tower layer): signature against the
    realm JWKS (cached, refreshed in the background and on an unknown `kid`),
    `iss`, `aud`, and `exp`. Kong's `jwt` plugin does not check `iss` or
    `aud`, so this check is required, not optional. The adapter turns the
    claims into a domain caller type (user ID newtype and roles enum) and
    passes it in the command; authorization (role and ownership) is a use case
    rule. A missing or invalid token maps to `Unauthenticated` and a denied
    rule to `PermissionDenied`.
*   **Abuse and revocation**: Kong limits requests per user (`sub` of the
    validated token) and the Keycloak endpoints per IP; Keycloak brute force
    detection is on. Logout revokes the refresh token. An access token stays
    valid until it expires; a design that needs instant revocation states
    which calls use token introspection instead.

## 6. Default Stack

Versions as of December 2026; the document states the exact version
requirements it uses. A different crate for one of these roles is an
architecture decision for the author.

*   **Async runtime: `tokio` 1.x.** Binaries enable `rt-multi-thread` and
    `macros` (or `full`); libraries enable only the features they use.
    Blocking calls go to `spawn_blocking`; CPU-bound work goes to a dedicated
    pool (for example `rayon`). Prefer `std::sync::Mutex` for shared state;
    use `tokio::sync::Mutex` only when a guard is held across `.await`.
*   **HTTP: `axum` 0.8** with `tower-http` middleware (tracing, timeouts,
    CORS). Share state with the `State` extractor (type-checked at compile
    time), not `Extension` (fails at runtime with 500); wrap shared state in
    `Arc`; give handlers sub-states with `FromRef`. Handlers return
    `Result<T, ApiError>` where `ApiError` implements `IntoResponse` and maps
    every application error variant to a status code. Body extractors (`Json`)
    come last. Path parameters use `/{id}`.
*   **gRPC: `tonic` 0.14 with `prost` 0.14.** Code generation runs in the
    `proto` crate's `build.rs` with `tonic-prost-build`, which needs `protoc`
    on the build machine (state how it is installed in CI). Service
    implementations live in `infrastructure` and map application errors to
    `tonic::Status` codes (for example `InvalidArgument`,
    `FailedPrecondition`, `NotFound`, `Internal`).
*   **Identity provider: Keycloak 26.x** (26.8 in December 2026), behind Kong
    with `proxy-headers=xforwarded` and a fixed `hostname`. One realm per
    environment; the realm is exported to version control.
*   **API gateway: Kong Gateway OSS 3.9.x** (`kong:3.9.5`), DB-less. Kong
    publishes no open source images after 3.9, so the document states the
    patch version in use; moving to Kong Enterprise or to another gateway is
    an architecture decision.
*   **JWT validation in services: `jsonwebtoken` 12** with exactly one
    crypto backend feature (`rust_crypto` or `aws_lc_rs`). Build the
    `DecodingKey` from the JWKS with `DecodingKey::from_jwk`, and set
    `Validation::new(Algorithm::RS256)` with `set_issuer` and `set_audience`.
    tonic interceptors are synchronous: they read keys that a background task
    keeps fresh and never fetch the JWKS themselves.
*   **Flutter client: `flutter_appauth` 13, `flutter_secure_storage` 11,
    `grpc` 5.** A `ClientInterceptor` adds the token through a
    `MetadataProvider` and refreshes it first when it is about to expire. A
    call that fails with `UNAUTHENTICATED` (16) is retried once after a forced
    refresh, and concurrent refreshes share one request, because a rotated
    refresh token works only once.
*   **PostgreSQL: `tokio-postgres` 0.7.** `connect` returns a `Client` and a
    `Connection`; the `Connection` must be spawned. `tokio-postgres` has no
    pool: use `deadpool-postgres` (or state another pool). Queries use `$1`
    parameters, never string formatting. Enable only the type features in
    use (`with-uuid-1`, `with-chrono-0_4`, `with-serde_json-1`,
    `with-time-0_3`). TLS uses `postgres-native-tls` or `postgres-openssl`, or
    the document states why `NoTls` is safe. `Transaction` rolls back on drop
    unless `commit` is called, and it borrows the `Client` mutably: the
    document states how a use case that writes through several repositories
    shares one transaction (for example a unit-of-work port), and which tool
    runs schema migrations.
*   **Desktop and mobile: Tauri 2.** Commands live in a `commands` module
    (`pub` there; commands in `lib.rs` cannot be `pub`) and are all registered
    in one `generate_handler!` call. Async commands with borrowed arguments
    (`&str`, `State<'_, T>`) return `Result`. Command errors are a `thiserror`
    enum with a `Serialize` implementation. Managed state is registered with
    `manage` and needs no `Arc`; use a type alias, because a wrong `State<T>`
    type compiles and fails at runtime. Capabilities grant each window only
    the permissions it needs; custom commands are open to every window unless
    restricted in `build.rs`.
*   **Rust UI: Dioxus 0.7.** Fullstack apps declare `web`, `desktop`,
    `mobile`, and `server` features; server-only dependencies (`tokio`,
    database clients, `application`) are optional and enabled by `server`,
    and their code is behind `#[cfg(feature = "server")]`. Server functions
    are axum endpoints: they call use cases and return errors the client can
    match (`ServerFnError` or a custom serializable error). Server-side
    services reach them through `State<T>` with `FromRef<FullstackContext>`,
    registered in `dioxus::serve`, not through global statics. Larger apps split
    the UI and a shared API crate. Follow the Dioxus anti-pattern guide:
    stable list keys, signals instead of interior mutability in props, no
    state writes during render (use `use_effect` or `use_memo`), small pieces
    of state, non-deterministic code in hooks, and derived `PartialEq` for
    props.
*   **Errors: `thiserror`** in `domain`, `application`, and adapters;
    `anyhow` only in `main` and other top-level binaries.
*   **Business-rule validation: `validations_rs` 0.3.** A rule is a function
    `fn(&T) -> Result<(), Violation>` written with `ensure`, with its own
    `RuleCode` constant; it is a type implementing `Rule<T>` only when it holds
    configuration, and `AsyncRule<T>` when it needs I/O. Field checks use the
    `rules` catalog with `RuleExt` (`NotBlank.on("name", |c: &Cmd| &c.name)`,
    `Min(18).with_code(UNDERAGE)`). The use case runs synchronous rules first
    with `validate(&command, &[..])`, which stops at the first violation, then
    asynchronous rules with `validate_async`, so cheap rules fail before I/O.
    Inputs whose caller must see every problem at once (forms, multi-field
    requests) use `validate_all`, which returns `Violations`. An asynchronous
    rule returns `AsyncError::Violation` when the data breaks the rule and
    `AsyncError::CheckFailed` (with the cause) when the rule could not be
    checked; the application error keeps them in separate variants. Adapters
    map `Violation::code()` and `field()` to the transport (HTTP 422, gRPC
    `FailedPrecondition`, a serialized Tauri or Dioxus error, or the `serde`
    feature) and a failed check to a transient error (HTTP 503, gRPC
    `Unavailable`), and never parse a message. Date rules take `with_clock` in
    tests.

## 7. Severity Guide

*   **🔴 Blocker**: A missing feature-level decision from Section 1 that changes
    the architecture (error strategy, async model, ownership of shared state,
    crate boundaries); `unsafe` without documented invariants; a domain model
    that can represent invalid states the requirements forbid; a Gateway
    Bypass, Trusted Identity Headers, or Weak Client Flow (Section 4); a
    service that skips its own JWT check (Section 5, Edge Security).
*   **🟡 Major**: An anti-pattern in a proposed API; a missing Section 2 item
    (Cargo details, signatures, error variants, `Send + Sync`); a pattern used
    without its problem; a type with more than one responsibility, or one
    responsibility atomized across many units; a dependency that points
    outward (Section 5); a Section 6 practice ignored without a stated reason.
*   **🟢 Nit**: Derives, naming conventions, a missing `Language` field, or
    documentation of public items.

## References

*   [Rust API Guidelines](https://rust-lang.github.io/api-guidelines/)
*   [Rust Design Patterns](https://rust-unofficial.github.io/patterns/)
*   [The Rust Programming Language](https://doc.rust-lang.org/book/)
*   [axum](https://docs.rs/axum/latest/axum/),
    [tokio](https://docs.rs/tokio/latest/tokio/),
    [tokio-postgres](https://docs.rs/tokio-postgres/latest/tokio_postgres/),
    [tonic](https://github.com/hyperium/tonic),
    [Tauri 2](https://v2.tauri.app/start/),
    [Dioxus 0.7](https://dioxuslabs.com/learn/0.7/),
    [validations_rs](https://github.com/mdambro/validations_rs)
*   [Keycloak server administration](https://www.keycloak.org/docs/latest/server_admin/),
    [Kong JWT plugin](https://developer.konghq.com/plugins/jwt/),
    [Kong DB-less mode](https://developer.konghq.com/gateway/db-less-mode/),
    [OAuth 2.0 for Native Apps (RFC 8252)](https://www.rfc-editor.org/rfc/rfc8252),
    [jsonwebtoken](https://docs.rs/jsonwebtoken/latest/jsonwebtoken/)
