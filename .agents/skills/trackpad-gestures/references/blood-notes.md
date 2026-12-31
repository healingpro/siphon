# Blood errors met in gesture code

Each of these was reproduced with Blood 0.0.26. They cover what gesture code has run into, not the language: that is the [`blood` skill](../../blood/SKILL.md) and `blood guide`.

If a note no longer holds in the version you have, delete it. Add one only after reproducing the failure and the fix, and give the exact error. A guess written here becomes the next agent's mistake.

| You write | Blood says | Write instead |
|---|---|---|
| `let gap = { (i: u64, j: u64) => i + j }` | `parenthesized brace-closure parameters require an explicit return type` | `let gap: fn(u64, u64) -> u64 = { i, j => i + j }`. A stored closure can't capture, so use a list comprehension or a plain function when it needs outside values |
| `for sign in [-1.0, 1.0]` | `untyped_literal` | `[-1.0f64, 1.0]` |
| `let row = [(-20.0, 0.0), (1.0, 2.0)]` | `type_mismatch: found ?0` | `let row: Vec<(f64, f64)> = [...]` |
| `f(1.0, landed: true)` | `unsupported_type: inferred struct literal`, or `extra_struct_field` | `f(1.0, true)`. Arguments have no labels, so pass the defaults before it too |
| `fn f(at: (f64, f64) = (0.0, 0.0))` | `unsupported construct: field_default` | No default for a tuple. Use a second function |
| `let _ = v.pop()` | `unhandled_failure`, for `std.NotFound` | `v.pop()?` in a test |

Five things that give no useful error:

- **Changing a finger taken from a list changes a copy.** After `let first = hand[0]`, writing `first.x` compiles and leaves `hand` as it was. Write `hand[0].x`, or loop with `for c in mut hand`.
- **`blood build` doesn't compile tests.** It exits 0 while a test file is broken. Use `blood check` and `blood test`.
- **`blood test -k word` matches test names only.** A test without the word is left out silently, so a rule you broke on purpose can look as if no test covers it. Name the test file instead, and check the `picked` count.
- **`dbg` prints nothing from a release build.** It needs `blood build --dev`, `blood run` or a test with `--show-output`.
- **A failed assert in a loop doesn't say which case failed.** It gives the line and, for a comparison, the two numbers. Add `let _ = dbg(case)` while you look for it.

`blood show std.f64.sqrt` prints one function's signature. `blood guide std` doesn't list everything, so try the likely name before writing your own.
