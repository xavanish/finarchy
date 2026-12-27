# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

The plugin and bundled helper are both version `0.4.2`.

## Build provenance

- [Public build run 52078243159](https://github.com/xavanish/finarchy/actions/runs/52078243159)
- [Build log with the executable SHA‑256 (step 17)](https://github.com/xavanish/finarchy/actions/runs/52078243159/job/161028688700#step:17:1)
- [Source commit `30f9eb521c8f764e9910d56f311514d0c93e6678`](https://github.com/xavanish/finarchy/tree/30f9eb521c8f764e9910d56f311514d0c93e6678)
- Build: Ubuntu 24.04 x86‑64, stable Rust, `cargo build --release --locked`
- [GitHub Actions artifact 17963348124](https://github.com/xavanish/finarchy/actions/runs/52078243159/artifacts/17963348124)
- Archive SHA‑256: `dc1218eb7e634310864884597a7f909081abdc0f60520242db2a9131fe206773`
- Executable SHA‑256: `430b6a6d2fdd51094fc91b401f87c77cd102a79f97d9b9fc22c8973830fb43ff`

The verified artifact supplied `linux-x86_64/finarchy`. Step 17 logs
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
