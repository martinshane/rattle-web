# Mutation tests

Each row breaks the `pages` crate on purpose and records what rejects the
change. The original files were restored afterwards and
`bazel build //pages:pages` passed again.

Compiler: Rattle built from source at upstream rev `3237c149` (x86-64
Linux), upstream's default `checked=off`. Command for every row:
`bazel build //pages:pages`.

| # | Change | Result | Rejected by |
|---|---|---|---|
| 1 | `pages/src/html.rt`: `<` emits `&lt` (no semicolon) | build fails | `html-emit`, goal `returns-clause-exact`: `out.new ≡ out.old ++ specs.token b` |
| 2 | `pages/src/html.rt`: delete the `&` arm (ampersand passes through raw) | build fails | `html-emit`, goal `returns-clause-exact` |
| 3 | Stop escaping `'` in BOTH the code and the reference encoding (`specs.token`), so the exact-output check still agrees | build fails | the `SafeText` induction in `pages/proofs/Escape.antt:97` no longer type-checks |

Row 3 is the important one: the code and its reference were changed
together, consistently, so only the independent safety property could
catch it. It did. The proof fails structurally (its case analysis no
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
