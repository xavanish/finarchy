# Bundled Finarchy backend

This review candidate includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

## Build provenance

- [Public build run 47586369939](https://github.com/xavanish/finarchy/actions/runs/47586369939)
- [Build log with the executable SHA‑256 (step 16)](https://github.com/xavanish/finarchy/actions/runs/47586369939/job/145882234735#step:16:1)
- [Source commit `d7d180f0a05796fdc8ca8bdd2501fa7b3187a0d4`](https://github.com/xavanish/finarchy/tree/d7d180f0a05796fdc8ca8bdd2501fa7b3187a0d4)
- Build: Ubuntu 24.04 x86‑64, Rust 1.100.1, `cargo build --release --locked`
- [GitHub Actions artifact 15960124653](https://github.com/xavanish/finarchy/actions/runs/47586369939/artifacts/15960124653)
- Archive SHA‑256: `3824ca6b6a1290d730649043e7f2f92e04c351ca47b6051901b62d4574dfe090`
- Executable SHA‑256: `9afd63d9bd5fdba34046a4831137e6cfb369935d6572c27d6833787923d9f685`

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
