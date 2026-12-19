# Verification

## Status

Verification results were obtained on 2026-12-19 (UTC) on a native
x86-64 Linux host (RunPod cpu5c, AMD EPYC 9575F) with Rattle built
from source at upstream `3237c1496bb7566637d2bacf51c67d8c984d4e56`,
`checked=off`:

| Target | Result |
|---|---|
| `//pages:pages` | Library theorem checks; 8/8 tests |
| `//http:http` | Library theorem checks; 50/50 fixture tests |
| `//site:site` | Whole-program verdict passed (Bazel exit 0, no conditional-verdict message, no `site.verdict.axioms` file, no foreign code) |
| `bazel-bin/site/site` | SHA-256 `74fb76a6e08e22893f3a9ada7580769e194bdada98f6facf07bc0fc76a540676`, static-pie, no `INTERP`/`NEEDED` |
| `tests/curl.sh` | PASS: routes, 400/404/POST, 50 socket fixture cases, split delimiter, slow client closed after 5.00 s, recovery |
| Mutations | 16 deliberate bugs rejected (MUTATIONS.md) |

The site container image was built on 2026-12-19 with kaniko (no Docker
daemon) from the checked-in `Dockerfile`, `FROM` the toolchain image
pinned by digest, with `PROOFS=recheck`. The executable inside the image is
byte-identical to the native build above (SHA-256 `74fb76a6…0676`). See
"Site image" below and the release evidence table.

## Site image (2026-12-19; pushed privately as `ghcr.io/martinshane/rattle-web:v0.1`)

| Field | Value |
|---|---|
| Image manifest digest | `sha256:d81dc56386eab60b4f2ae0bbf804a2b0716757cb7af47494213324f7769a2f81` |
| Layers | 1 layer, 774,451 bytes compressed: `/site` + `/licenses/` (500 license/notice files) |
| Runtime config | `Entrypoint ["/site"]`, `User 65532:65532`, `PORT=8080`, exposes `8080/tcp` |
| Built from | rattle-web `8d71f55`, toolchain `sha256:31c9d8cc…e137` |
| Where it lives | OCI layout kept by the maintainer; not pushed to any registry yet |

One build-only difference: kaniko has no per-step network sandbox, so the
staged build context drops `--network=none` from the `RUN bash tests/curl.sh`
step (the socket tests only use loopback). The checked-in `Dockerfile` is
unchanged and keeps `--network=none` for BuildKit users.

Runtime smoke test (Docker 29.8 on OrbStack, `linux/amd64` via Rosetta,
`--read-only --cap-drop ALL`): `/` 200 (2,624 B), `/healthz` 200 `ok`,
`/style.css` 200 `text/css`, `/logo.svg` 200 `image/svg+xml`, unknown path
404, POST 400, a 9,000-byte header 400, a stalled half-sent request closed
after ~5.4 s, and `/echo?q=%3Cb%3Ehi%3C%2Fb%3E%26%22` rendered as
`&lt;b&gt;hi&lt;/b&gt;&amp;&quot;`.

Visual check (headless Chrome screenshot of the containerized site, reviewed
by eye): the stylesheet and SVG logo load, and
`/echo?q=%3Cscript%3Ealert%3C%2Fscript%3E%20%26%20Hello%20Rattle` shows the
literal text `<script>alert</script> & Hello Rattle` in the rendered-text
panel; nothing executes.

## Toolchain identity

| Component | Selected version |
|---|---|
| Rattle | `3237c1496bb7566637d2bacf51c67d8c984d4e56` |
| Bazel | `9.3.1` |
| Rust bootstrap | `nightly-2026-08-15` |
| Target | `x86_64-linux` |
| Toolchain image | `ghcr.io/martinshane/rattle-toolchain:3237c1496bb7566637d2bacf51c67d8c984d4e56` (public) |
| Toolchain image digest | `sha256:31c9d8ccd5b2340cdeeaab08a767a8aa426a063632bd0c123c2c7d358234e137` |
| Compiler executable SHA-256 | `f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0` |
| Checked proof archive SHA-256 | `5e7eba556b6e8ea40790132df99c77328b25a58ea0beb02f2bbf1f9613d0f785` |

## HTML escaping

### Implementation

- [`pages/src/html.rt`](../pages/src/html.rt)
- [`pages/specs/Lib.antt`](../pages/specs/Lib.antt)
- [`pages/proofs/Lib.antt`](../pages/proofs/Lib.antt)
- [`pages/proofs/Invariants.antt`](../pages/proofs/Invariants.antt)

### Exact encoding

For every input byte, the reference function emits one of five
specified entity encodings or the original byte.

The intended contract is:

```antt
result ≡ specs.escape s.now
```

This covers the complete output and preserves its order.

### Structural safety

The intended reusable lemma has type:

```antt
(xs : List ℕ) → SafeText (escape xs)
```

`SafeText` requires the following properties at every output position.

- The byte is neither `<`, `>`, `"`, nor `'`.
- An ampersand starts a complete entity from the approved set.
- The remaining suffix also satisfies `SafeText`.

The approved entities are `&amp;`, `&lt;`, `&gt;`, `&quot;` and
`&#39;`.

### Expansion bound

```antt
length result ≤ 6 * length s.now
```

This bounds the number of rendered bytes. It does not guarantee that
a particular allocation succeeds.

### Page construction

`Html` has private storage and a ghost invariant describing the
permitted rendered documents.

The echo example must produce exactly:

```antt
[ 60, 112, 62 ] ++ escape xs ++ [ 60, 47, 112, 62 ]
```

The dynamic text is inserted between `<p>` and `</p>`.

Every new template requires a corresponding review of the permitted
page model and the context in which dynamic input appears.

### Excluded contexts

The HTML text encoding contract does not cover:

- HTML attributes
- JavaScript
- CSS
- URLs
- Raw HTML supplied by users
- Browser parsing behavior
- Client-side changes to the document

## HTTP parsing

### Reference grammar

The draft grammar is in
[`http/specs/Lib.antt`](../http/specs/Lib.antt).

The intended parser theorem establishes agreement with `parse_head`,
including the selected route, decoded query bytes and rejection reason.

The grammar operates on exactly one complete request head.

### Limits

| Input | Maximum |
|---|---:|
| Complete head including final CRLF | 8,192 bytes |
| Request target | 2,048 bytes |
| Number of header fields | 32 |
| Decoded echo value | 512 bytes |

### Accepted requests

- The method is GET.
- The version is HTTP/1.1.
- The request target uses the restricted origin-form grammar.
- Every line ends with CRLF.
- Exactly one permitted Host field is present.
- Content-Length is absent or appears once with the value zero.
- Transfer-Encoding is absent.
- A query is permitted only for the echo route.

Hostnames use nonempty ASCII labels of at most 63 bytes, separated by
dots, with a maximum hostname length of 253 bytes.

An optional decimal port must be between 1 and 65535.

The initial grammar excludes IPv6 literals and trailing-dot hostnames.

### Query decoding

The echo route accepts a single `q` value.

The decoder converts `+` to a space and `%HH` to its byte value.
Decoded bytes are never decoded a second time.

Malformed escapes, invalid UTF-8, ASCII control characters and
oversized decoded values are rejected.

### Framing and connection handling

The planned transport reads through the first complete request head.
It passes exactly that prefix to the parser, serves at most one
request, and closes the connection.

Any already-buffered suffix is discarded.

The parser itself rejects input containing bytes after the terminating
empty line.

The application does not claim complete HTTP/1.1 compliance or
agreement with every intermediary's request parser.

### Test fixtures

The byte-oriented fixture catalog is in
[`tests/fixtures/heads.py`](../tests/fixtures/heads.py).

It covers accepted requests, malformed framing, duplicate headers,
invalid encoding and size boundaries.

## Response construction

Proven (`reply::answer` ≡ `specs.answer`, for every input byte string;
the specification is parameterized by the embedded asset strings):

- HTML responses contain only approved rendered pages.
- Content-Length equals the body byte count.
- Response headers have fixed, reviewed names and values.
- User-supplied text cannot introduce response headers.
- Static routes select embedded assets.
- Unknown valid paths select the 404 response.
- Responses request connection closure.

## Server verdict

The server entry point (verdict passed, see Status) is:

```rattle
#[unconfined]
#[never_panics]
fn main() -> u8
```

The server is intended to run indefinitely.

Its verification target is safety and absence of panics, subject to
the assumptions and resource exceptions in Rattle's threat model.

The server does not claim termination.

The current standard-library socket contracts provide bounds on
successful read and write counts. They do not establish a complete
correspondence between application buffers and bytes delivered to a
remote peer.

Socket behavior is covered by integration tests (`tests/curl.sh`).

## Static assets

Stylesheets and SVG images will be compiled into the application.

The initial design performs no runtime path resolution for static
assets. The HTTP route selects a fixed embedded asset.

A future syscall restriction may further constrain the application.

## Verification procedure

### Incremental development

```bash
bazel run //pages:pages.dev
```

Incremental checking is useful during proof development.
It does not issue a program verdict.

### Source verification

```bash
bazel --batch build --config=recheck //pages:pages
bazel --batch test --config=recheck //pages:pages_test
```

### Verification using the published proof pack

```bash
bazel --batch build --config=prechecked //pages:pages
bazel --batch test --config=prechecked //pages:pages_test
```

Use `--config=small` to serialize Bazel actions on smaller machines.

### Whole-program verification


```bash
bazel --batch build --config=recheck //site:site
```

A release requires a successful whole-program build and tests of the
resulting executable.

Always check the Bazel exit status. Outputs from an earlier successful
build may remain after a later failure.

### Negative verification tests

The verification process should reject deliberate implementation
changes that violate the published contracts.

Planned checks include:

- Return the input unchanged instead of escaping it.
- Omit the apostrophe encoding.
- Emit an incomplete ampersand entity.
- Alter the echo template's closing markup.
- Accept a duplicate Host field.
- Accept a nonzero Content-Length.
- Decode a percent escape twice.
- Return an incorrect response length.

These mutations belong in disposable verification tests.

## Trusted base

Verification relies on the assumptions documented by upstream,
including:

- The AnTT kernel, elaborator and trusted caches.
- Translation of Rattle source and contracts into MIR.
- The semantics and theorem statements used by the compiler.
- The compiler executable and its bootstrap.
- Bazel, its build rules and trusted build caches.
- The x86-64 and Linux machine models.
- The producer of prechecked proofs when using prechecked mode.

The release build must identify any additional axioms.

The current design does not require foreign application code.

## Operational limitations

Verification does not establish:

- Service availability or throughput.
- Freedom from resource exhaustion.
- A bound on stack usage.
- Deadlock freedom for a server performing IO.
- Successful delivery of network data.
- Correctness of external proxies or TLS configuration.
- Compatibility with every virtualized or emulated processor.
- Security against every browser or deployment configuration.

## Release evidence

Record the following for each release.

| Evidence | Result |
|---|---|
| Application commit | `8d71f55` |
| Upstream commit | `3237c1496bb7566637d2bacf51c67d8c984d4e56` |
| Compiler digest | `f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0` |
| Toolchain image digest | `sha256:31c9d8ccd5b2340cdeeaab08a767a8aa426a063632bd0c123c2c7d358234e137` |
| Verification build | Pass: `bazel build --config=recheck //site:site` inside the image build (verdict checked) |
| Standard-library recheck | Pass: `PROOFS=recheck` rechecked `@rattle//library/std` and dependencies in the image build |
| Application tests | Pass: `//pages:pages_test`, `//http:http_test` (2/2 targets) |
| Negative verification tests | 16 mutations rejected (MUTATIONS.md; run natively, not in the image build) |
| HTTP fixture tests | 50/50 (in `//http:http_test`) |
| Socket integration tests | `PASS: curl, 50 socket cases, split delimiter, deadline, recovery` (image build) |
| Runtime image smoke test | Pass (see Site image above) |
| Declared axioms | None: no `site.verdict.axioms`, no foreign code |
| Peak build memory | Not measured (builder had 64 GB) |
| Build duration | 3 min 57 s for the site image on 32 vCPU (toolchain image built separately) |
| License inventory | `/licenses/rattle-web/LICENSE` + `/licenses/upstream/` (upstream notices incl. patched `notices.sh` output) |

## References

- [Rattle guide](https://github.com/anthropics/rattle/blob/3237c149/rattle/docs/GUIDE.md)
- [Rattle reference](https://github.com/anthropics/rattle/blob/3237c149/rattle/docs/REFERENCE.md)
- [Threat model](https://github.com/anthropics/rattle/blob/3237c149/rattle/docs/THREAT_MODEL.md)
- [Detailed threat model](https://github.com/anthropics/rattle/blob/3237c149/rattle/docs/THREAT_MODEL_DETAILS.md)
- [HTTP/1.1 specification](https://www.rfc-editor.org/rfc/rfc9112.html)
- [OWASP output encoding guidance](https://cheatsheetseries.owasp.org/cheatsheets/Cross_Site_Scripting_Prevention_Cheat_Sheet.html)
