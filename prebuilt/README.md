# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

The 0.3.0 staging branch retains plugin and helper version `0.2.9` until release.

## Build provenance

- [Public build run 49489323557](https://github.com/xavanish/finarchy/actions/runs/49489323557)
- [Build log with the executable SHA‑256 (step 16)](https://github.com/xavanish/finarchy/actions/runs/49489323557/job/152351815703#step:16:1)
- [Source commit `ef92ad488d9165ff2f801e3e3107f00f3e783906`](https://github.com/xavanish/finarchy/tree/ef92ad488d9165ff2f801e3e3107f00f3e783906)
- Build: Ubuntu 24.04 x86‑64, stable Rust, `cargo build --release --locked`
- [GitHub Actions artifact 16853874936](https://github.com/xavanish/finarchy/actions/runs/49489323557/artifacts/16853874936)
- Archive SHA‑256: `1f18aada868797ab6bb2862792da82b783685bdd4b846b57dee58e429fa0c92f`
- Executable SHA‑256: `6c6172a77f8a225ab9bdac9e06b9adec9bf3f5e3b0e9172219e11f449ea16d40`

The verified artifact supplied `linux-x86_64/finarchy`. Step 16 logs
the SHA‑256 of the executable before upload. From the repository root, verify
the bundled copy with:

```sh
sha256sum --strict -c prebuilt/SHA256SUMS
git ls-tree -r HEAD -- src Cargo.lock Cargo.toml |
  sha256sum --strict -c prebuilt/SOURCES.sha256
```

CI checks both sums and starts the bundled backend against an empty local
profile. The Actions artifact is temporary; the source commit and checksums
remain recorded here. See [third-party notices](THIRD-PARTY-NOTICES.txt) for
the bundled dependencies.
