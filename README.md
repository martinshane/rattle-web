# Rattle Web

A website starter for [Rattle](https://github.com/anthropics/rattle),
Anthropic's experimental verified systems programming language.

The goal is to make it possible to build a small website in Rattle
with formally verified HTTP request parsing and HTML text escaping.

> **Work in progress.** The HTML escaping renderer is proven (Rattle
> built from upstream rev `3237c149`): its output matches the reference
> encoding exactly, and user text in an HTML text node provably contains
> no raw `<`, `>`, `"` or `'` and no `&` outside the five entities.
> The HTTP request-head parser is proven too: `parse_head` returns exactly
> the decision (route, echo text or rejection reason) that the reference
> grammar in `http/specs/Lib.antt` specifies, for every input. The TCP
> server is not implemented yet, and the compiler image has not been
> published.

## What this project will demonstrate

- Parse a bounded HTTP request according to a published grammar.
- Route requests to a small set of handlers.
- Render user-supplied text through a verified HTML escaping function.
- Serve embedded CSS and images.
- Build a website using a prebuilt Rattle compiler.
- Deploy the resulting executable in a small container.

The example website will include a home page, an echo form, static
assets, a health check and a custom 404 page.

## Why Rattle?

Rattle lets programmers write contracts alongside their code and
prove those contracts using AnTT.

For example, the HTML renderer in this repository has the following
contract, which the build proves.

```rattle
#[total]
pub fn escape(s: &str) -> Vec<u8>
    ensures exact { result ≡ specs.escape s.now }
    ensures input { specs.IsUtf8 s.now }
    ensures bound { length result ≤ 6 * length s.now }
    ensures safe { specs.SafeText result }
```

The reference function specifies the output for each input byte.

| Input | Output |
|---|---|
| `&` | `&amp;` |
| `<` | `&lt;` |
| `>` | `&gt;` |
| `"` | `&quot;` |
| `'` | `&#39;` |

Every other input byte is preserved.

The proof establishes exact agreement with this encoding,
a sixfold upper bound on output length, and a separate property
describing permitted entity sequences (`SafeText`, proved by induction
in [`pages/proofs/Escape.antt`](pages/proofs/Escape.antt)).
[MUTATIONS.md](MUTATIONS.md) lists deliberate bugs the build rejects.

"Proven" means the library's theorem checks: the contracts hold for the
compiled intermediate representation (MIR). A whole-program verdict
comes with the server executable.

The renderer is designed for HTML text nodes. HTML attributes,
JavaScript, CSS and URL contexts are outside the escaping contract.

## Project status

| Component | Status |
|---|---|
| HTML escaping specification | Written, accepted by the checker |
| HTML renderer (`escape`, `Html::echo`) | Proven: exact output, 6x length bound, `SafeText` |
| HTML tests | 8 of 8 pass |
| Mutation tests | 9 deliberate bugs, each rejected by the build; see [MUTATIONS.md](MUTATIONS.md) |
| HTTP reference grammar | Written, accepted by the checker, used by proven code |
| HTTP parser (`parse_head`, incl. routing and query decoding) | Proven: `result ≡ specs.parse_head input.now` |
| HTTP tests | 50 of 50 pass (generated from `tests/fixtures/heads.py` by `tests/fixtures/generate.py`) |
| TCP server | Planned |
| Example website | Planned |
| Prebuilt compiler image | Proposed |
| Deployment guide | Planned |

## Development

The current development target is the HTML rendering crate.

Rattle supports x86-64 Linux. Upstream recommends AVX2, 16 GiB of
memory and approximately 10 GB of disk space for routine use.
Bootstrapping the compiler from source requires additional resources.

The upstream revision for this project is:

```
3237c1496bb7566637d2bacf51c67d8c984d4e56
```

Arrange the two repositories as siblings.

```
projects/
├── rattle/
│   ├── rattle/
│   ├── antt/
│   └── x86-model/
└── rattle-web/
```

Follow the upstream
[compiler build instructions](https://github.com/anthropics/rattle/blob/3237c149/rattle/README.md#building-from-source)
before running Bazel locally.

### Check the renderer

Once the compiler is available:

```bash
bazel run //pages:pages.dev
```

Incremental checking reports outstanding proof obligations.

The verification and test targets are:

```bash
bazel build //pages:pages
bazel test //pages:pages_test
```

These targets are under development and may report unresolved goals.

### Prebuilt compiler

The planned compiler image will contain a pinned Rattle checkout,
its compiler, Bazel and upstream's prechecked logic and library proofs.
Its build recipe and provenance live in a separate repo,
[`martinshane/rattle-toolchain`](https://github.com/martinshane/rattle-toolchain),
so the rest of the Rattle library series can share it.

The intended development command is:

```bash
docker run --rm \
  --platform linux/amd64 \
  -v "$PWD:/opt/site" \
  ghcr.io/martinshane/rattle-toolchain:3237c1496bb7566637d2bacf51c67d8c984d4e56 \
  bazel --batch test --config=prechecked --config=small //pages:pages_test
```

This image has not been released.

Prechecked builds trust the producer of the proof pack. The application
still has to satisfy its own contracts.

Use `--config=recheck` to check the upstream logic and library proofs
from source using the selected compiler.

## HTTP subset

The first version supports one GET request per connection. The parser
below is proven; the server that uses it is still planned.

| Limit | Value |
|---|---:|
| Complete request head | 8,192 bytes |
| Request target | 2,048 bytes |
| Header fields | 32 |
| Decoded echo input | 512 bytes |

The grammar requires CRLF line endings, exactly one accepted Host
field, and a request without a body.

It rejects Transfer-Encoding, duplicate Content-Length fields,
nonzero content lengths, malformed query encoding, and invalid UTF-8
in decoded echo input.

The example routes are:

| Request | Purpose |
|---|---|
| `/` | Home page |
| `/echo?q=hello` | Escaped text demonstration |
| `/style.css` | Embedded stylesheet |
| `/logo.svg` | Embedded image |
| `/healthz` | Health check |

Unknown valid paths produce a 404 response.

Persistent connections, POST requests, chunked bodies and runtime
filesystem serving are outside the first version.

The reference grammar is in
[`http/specs/Lib.antt`](http/specs/Lib.antt).

## Deployment

The planned server will listen on `0.0.0.0` using the `PORT`
environment variable, with a default of `8080`.

TLS termination belongs to the reverse proxy or hosting provider.
The application will communicate with that proxy over plain HTTP.

The intended deployment workflow builds the verified executable
locally or in CI, packages it in a runtime container, publishes the
image, and deploys that image to a hosting provider such as Railway.

## Verification and security

Rattle and AnTT are research previews with known limitations and
soundness issues. Upstream advises against production use.

A verified build depends on the correctness of the trusted components,
including AnTT, the Rattle frontend, the compiler bootstrap, the
machine model and the build environment.

The planned application proofs cover specific functions and their
contracts. They do not establish network delivery, browser behavior,
availability, resistance to resource exhaustion or the correctness of
an external TLS proxy.

Read [our verification notes](docs/verification.md) and
[Rattle's threat model](https://github.com/anthropics/rattle/blob/3237c149/rattle/docs/THREAT_MODEL.md)
before relying on a verification result.

## Related projects

- [Rattle](https://github.com/anthropics/rattle)
- [Rattle HTTPS and TLS](https://github.com/martinshane/rattle-https-tls)

## License

Copyright 2026 Shane Martin.

Licensed under the [Apache License, Version 2.0](LICENSE).

This is an independent project. It is not affiliated with or endorsed
by Anthropic.
