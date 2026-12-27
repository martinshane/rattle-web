# Rattle Web

[![rattle.run](https://rattle.run/badge/martinshane/rattle-web.svg)](https://rattle.run/martinshane/rattle-web)

A website starter for [Rattle](https://github.com/anthropics/rattle),
with formally verified HTTP request parsing and HTML text escaping.

The example site includes a GET form, an escaped message preview,
embedded CSS and SVG, a health check and a custom 404 page.

> **Research preview.** Rattle and AnTT are experimental and have
> known limitations and soundness issues. Do not use this starter
> for production services.

## How this was built

Shane Martin chose to build a website starter and asked for a prebuilt
compiler so people could try it without bootstrapping Rattle. The Docker
build pulls the compiler from a separate, reusable
[toolchain image](https://github.com/martinshane/rattle-toolchain).
Claude and Codex contributed code, proofs and test automation.

**What if the code and the reference make the same mistake?** In
[mutation 3](MUTATIONS.md), both the renderer and the reference encoding
were changed to leave apostrophes unescaped. They still agreed, but the
separate [proof of the `SafeText` rule](pages/proofs/Escape.antt) no longer
type-checked. Restoring the original files brought the build back to green.
This checks a rule for HTML text nodes, not every way a browser can
interpret input.

## What is verified?

The parser returns exactly the decision specified by the
[HTTP reference grammar](http/specs/Lib.antt).

```rattle
#[total]
pub fn parse_head(input: &[u8]) -> Decision
    ensures { result ≡ specs.parse_head input.now }
```

The HTML renderer produces the specified encoding for every input.

```rattle
#[total]
pub fn escape(s: &str) -> Vec<u8>
    ensures exact { result ≡ specs.escape s.now }
    ensures input { specs.IsUtf8 s.now }
    ensures bound { length result ≤ 6 * length s.now }
    ensures safe { specs.SafeText result }
```

| Input | Output |
|---|---|
| `&` | `&amp;` |
| `<` | `&lt;` |
| `>` | `&gt;` |
| `"` | `&quot;` |
| `'` | `&#39;` |

Every other input byte is preserved.

The separate [structural proof](pages/proofs/Escape.antt) establishes
that escaped text contains no raw angle brackets or quotes, and that
every ampersand begins one of the five permitted entities.

The escaping guarantee covers HTML text nodes. Attributes,
JavaScript, CSS and URL contexts require their own encodings.

The server's pure response builder specifies the selected response
for each parser decision, including the body, decimal Content-Length,
Content-Type and Connection header.

## Project status

| Component | Status |
|---|---|
| HTML escaping | Proven: exact output, 6x length bound, `SafeText` |
| HTML tests | 8 of 8 pass |
| Request parsing and routing | Proven: `parse_head` ≡ reference grammar |
| HTTP fixtures | 50 of 50 pass |
| Response builder (`reply::answer`) | Proven: request bytes → exact response bytes (status, headers, decimal Content-Length, body), per `site/specs/Lib.antt` |
| Transport (`transport`) | Proven parts: incremental head framing (`feed` ≡ spec), a returned head is at most 8,192 bytes, 5-second budget arithmetic. Socket I/O itself is covered by the verdict only (no panics), not by an output contract |
| Server executable (`//site:site`) | Whole-program verdict passed: `#[unconfined] #[never_panics] main`, no axioms, no foreign code; static-pie binary |
| Socket integration tests | Pass on native x86-64 Linux (`tests/curl.sh`): every route, 400/404, POST, all 50 fixtures over a real socket incl. oversized heads, split delimiter, slow-client deadline (closed after 5.0 s), recovery |
| Negative verification tests | 16 mutations rejected; see [MUTATIONS.md](MUTATIONS.md) |
| Container images | Built 2026-12-19 with kaniko from this Dockerfile, FROM the toolchain image pinned by digest; in-image proof recheck, tests and socket tests pass; runtime smoke test passes. The toolchain image is public on ghcr.io; the site image is pushed privately (`ghcr.io/martinshane/rattle-web:v0.1`) |

All results were obtained with upstream `3237c149` built from source,
with prechecked proofs disabled (`checked=off`).

See [MUTATIONS.md](MUTATIONS.md) and
[the verification notes](docs/verification.md) for evidence and limits.

## Run the website

The build target is x86-64 Linux.

The container build uses a prebuilt Rattle compiler from the companion
[rattle-toolchain](https://github.com/martinshane/rattle-toolchain)
project. Its image is published on ghcr.io, so `docker build` below pulls
it automatically (about 1.2 GB). To build the compiler image yourself
instead, from a parent folder containing both repositories:

```bash
cd rattle-toolchain
bash scripts/build.sh --load
cd ../rattle-web
```

Build the website image:

```bash
docker build \
  --platform linux/amd64 \
  -t rattle-web:local .
```

Run it locally:

```bash
docker run --rm \
  --platform linux/amd64 \
  -p 127.0.0.1:8080:8080 \
  rattle-web:local
```

Open <http://localhost:8080>.

```bash
curl http://localhost:8080/healthz

curl 'http://localhost:8080/echo?q=%3Cb%3EHello%3C%2Fb%3E'
```

The executable listens on `0.0.0.0:$PORT`, defaulting to 8080.
The runtime image contains the executable and license files.

## Make it yours

| File | Customize |
|---|---|
| `site/src/assets/before.html` | Header, form and opening page layout |
| `site/src/assets/after.html` | Content following the rendered message |
| `site/src/assets/style.css` | Typography, colors and layout |
| `site/src/assets/logo.svg` | Logo and favicon |
| `site/src/assets/404.html` | Missing-page response |
| `site/src/reply.rt` | Response construction |
| `site/specs/Lib.antt` | Response specification |
| `http/specs/Lib.antt` | Request grammar and route definitions |

Assets are embedded at compile time. Rebuild after editing them.

Keep the dynamic fragment between the two HTML files in an ordinary
HTML text context. Moving that fragment into a script, attribute or
style block invalidates the intended escaping guarantee.

## Routes

| Request | Response |
|---|---|
| `/` | Echo demonstration |
| `/echo?q=hello` | HTML page containing the escaped message |
| `/style.css` | Embedded stylesheet |
| `/logo.svg` | Embedded SVG |
| `/healthz` | `200 OK` with the body `ok` |
| Unknown valid path | `404 Not Found` |
| Rejected request head | `400 Bad Request` |

## HTTP subset

The server accepts one restricted HTTP/1.1 GET request per connection.

| Limit | Value |
|---|---:|
| Complete request head | 8,192 bytes |
| Request target | 2,048 bytes |
| Header fields | 32 |
| Decoded echo input | 512 bytes |
| Request read budget | 5 seconds |
| Response write budget | 5 seconds |

The grammar requires CRLF line endings, one valid Host field and
an absent or exactly zero Content-Length.

It rejects Transfer-Encoding, duplicate Content-Length fields,
malformed percent encoding, invalid UTF-8, ASCII control characters
in decoded messages and unsupported request forms.

The transport consumes the first complete head, ignores any buffered
suffix, sends at most one response and closes the connection.

Incomplete requests that reach the read deadline are closed without
a response. The deadline is an operational safeguard subject to OS
behavior and scheduling.

There is no persistent connection support, request body processing,
runtime filesystem serving or built-in TLS.

## Develop with a local compiler

The pinned upstream revision is:

```
3237c1496bb7566637d2bacf51c67d8c984d4e56
```

Arrange the repositories as siblings.

```
projects/
├── rattle/
│   ├── rattle/
│   ├── antt/
│   └── x86-model/
└── rattle-web/
```

Follow the upstream
[compiler instructions](https://github.com/anthropics/rattle/blob/3237c149/rattle/README.md)
to bootstrap the toolchain.

Incrementally check the application:

```bash
bazel run //site:site.dev
```

Build the executable and run the test suites:

```bash
bazel build --config=recheck //site:site
bazel test --config=recheck //pages:pages_test //http:http_test
bash tests/curl.sh
```

The smoke script starts the executable on an available port, checks
the responses, exercises the fixture catalog, tests a fragmented
delimiter and a slow client, then stops the executable.

To test an already running instance:

```bash
bash tests/curl.sh --external 8080
```

A successful incremental check does not issue a program verdict.
Always check the exit status of the full Bazel build.

## Proof modes

The default Docker build checks the upstream logic and library proofs
from source with the selected compiler.

A build can also use the toolchain's prechecked proof pack:

```bash
docker build \
  --platform linux/amd64 \
  --build-arg PROOFS=prechecked \
  -t rattle-web:local .
```

Prechecked mode trusts the producer of the proof pack. Application
contracts still have to pass verification.

## Deploy an image to Railway

Build and test the Linux amd64 runtime image locally or in CI.
This keeps compiler and proof-checking resource requirements out
of the hosting provider's build environment.

1. Publish the tested runtime image to a container registry under
   an immutable release tag.
2. In Railway, create a service using **Docker Image** as its source.
3. Select the runtime image and configure registry access if private.
4. Keep the image's default entry point.
5. Let Railway provide `PORT`.
6. Set the HTTP healthcheck path to `/healthz`.
7. Review the deployment logs and healthcheck result before enabling
   a public domain.

Railway's public edge can terminate TLS. The application speaks plain
HTTP on its listening port.

Private registry credentials currently require a Railway Pro plan.
Check Railway's documentation for current availability.

- [Services](https://docs.railway.com/services)
- [Healthchecks](https://docs.railway.com/deployments/healthchecks)
- [Private registries](https://docs.railway.com/builds/private-registries)
- [Public networking](https://docs.railway.com/networking/public-networking)

Compatibility with an intermediary's forwarded request headers
requires testing against the restricted grammar.

## Verification boundary

A verified library establishes the stated contracts of its compiled
intermediate representation.

A verified executable also receives Rattle's whole-program verdict.
The intended server contract permits indefinite operation and IO
while excluding panics.

The response specification is parameterized by the reviewed embedded
assets. Integration tests check the actual selected files.

Verification depends on the trusted components documented in
[Rattle's threat model](https://github.com/anthropics/rattle/blob/3237c149/rattle/docs/THREAT_MODEL.md).

It does not establish network delivery, availability, browser
behavior, resource sufficiency, real-time deadlines, or the
correctness of an external TLS proxy.

## Related projects

- [Rattle](https://github.com/anthropics/rattle)
- [Rattle toolchain](https://github.com/martinshane/rattle-toolchain)
- [Rattle HTTPS and TLS](https://github.com/martinshane/rattle-https-tls)

## License

Copyright 2026 Shane Martin.

Licensed under the [Apache License, Version 2.0](LICENSE).

This is an independent project. It is not affiliated with or endorsed
by Anthropic.
