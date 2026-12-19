# Mutation tests

Each row changes the renderer, request parser or site on purpose and records
what rejected the change. After the original files were restored, the
corresponding build passed again.

Compiler: Rattle built from source at upstream rev `3237c149` (x86-64
Linux), upstream's default `checked=off`. Build commands by group:

- Rows 1–3: `bazel build //pages:pages`
- Rows 4–9: `bazel build //http:http`
- Rows 10–16: `bazel build --jobs=8 //site:site`

| # | Change | Result | Rejected by |
|---|---|---|---|
| 1 | `pages/src/html.rt`: `<` emits `&lt` (no semicolon) | build fails | `html-emit`, goal `returns-clause-exact`: `out.new ≡ out.old ++ specs.token b` |
| 2 | `pages/src/html.rt`: delete the `&` arm (ampersand passes through raw) | build fails | `html-emit`, goal `returns-clause-exact` |
| 3 | Stop escaping `'` in BOTH the code and the reference encoding (`specs.token`), so the exact-output check still agrees | build fails | the `SafeText` induction in `pages/proofs/Escape.antt:97` no longer type-checks |
| 4 | `http/src/lib.rt`: head limit `> 8192` → `> 8193` | build fails | `parse_head`, goal `returns`: `result ≡ specs.parse_head input.now` |
| 5 | `http/src/lib.rt`: field budget `more(31, …)` → `more(32, …)` (33 fields) | build fails | `after_request`, goal `returns` |
| 6 | `http/src/request.rt`: target limit `> 2048` → `> 2049` | build fails | `request-target`, goals `returns-then-not-valid_path` and `returns` |
| 7 | `http/src/fields.rt`: accept `Content-Length: 1` instead of `0` | build fails | `fields-classify`, goals `returns-then-same`, `returns-then-same_name-3` |
| 8 | `http/src/fields.rt`: delete the `Transfer-Encoding` rejection | build fails | `fields-classify`, goal `returns` |
| 9 | `http/src/query.rt`: hex digit `A` decodes as `b - 54` | build fails | `query-hex`, goals `returns` and `returns-clause-fits` |
| 10 | `site/src/reply.rt`: Content-Length serializes `body.len() + 1` | build fails | `reply-wire`, goal `returns`: `result ≡ specs.wire status.now mime.now body.now` |
| 11 | `site/src/reply.rt`: `/style.css` serves the logo bytes | build fails | `reply-respond`, goal `returns`: `result ≡ specs.response assets.now decision` |
| 12 | `site/src/reply.rt`: preview inserts the raw text instead of `Html::echo` | build fails | `reply-preview`, goal `returns` |
| 13 | `site/src/reply.rt`: unknown path returns `200 OK` instead of `404 Not Found` | build fails | `reply-respond`, goal `returns` |
| 14 | `site/src/transport.rt`: head ends at a single CRLF | build fails | `site/proofs/Lib.antt:43` (the `ended` ≡ `specs.ended` answer no longer type-checks) |
| 15 | `site/src/transport.rt`: request budget 5 s → 6 s | build fails | `transport-budget`, goal `returns` |
| 16 | `site/src/transport.rt`: head room `8192 - used` → `8193 - used` | build fails | `transport-receive`, goal `returns-then-feed`: `length bytes ≤ 8192` |

In row 3, the code and reference agreed on the same change. The separate
`SafeText` rule still prohibited raw apostrophes. The [unit tests](pages/src/html.rt)
also expect `&#39;`; this experiment records the build failure, not a test run
against the changed files. The proof fails structurally (its case analysis no
longer matches `token`) rather than by printing a counterexample, so the
message names the proof line, not the offending byte:

```
error: computed as far as they go, the two types differ only where one has `b ∷ []` (expected) and the other has `cond (is_eq (compare b 39)) (38 ∷ 35 ∷ 51 ∷ 57 ∷ 59 ∷ []) (b ∷ [])` (found)
  --> pages/proofs/Escape.antt:97:5
   |
97 |     branch b 38 a t60 ys (inl refl) refl ok λ na.
```

Row 1:

```
error: `html-emit` has goals that its tactic doesn't prove
  --> pages/src/html.rt:11:1
    goal returns-clause-exact, line 22 : ⟦out.new ≡ out.old ++ specs.token b⟧ where out = args.out, b = args.b
```

These experiments show that the contracts detect these specific changes.
They are not an independent proof that the reference encoding is the
right one for HTML; attribute, JavaScript, CSS and URL contexts remain
outside the escaping contract.
