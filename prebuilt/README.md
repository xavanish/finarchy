# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

The plugin and bundled helper are both version `0.4.1`.

## Build provenance

- [Public build run 51868023996](https://github.com/xavanish/finarchy/actions/runs/51868023996)
- [Build log with the executable SHA‑256 (step 17)](https://github.com/xavanish/finarchy/actions/runs/51868023996/job/160358201371#step:17:1)
- [Source commit `5f968554aacce52be3712d7b2163c9b695cfa58e`](https://github.com/xavanish/finarchy/tree/5f968554aacce52be3712d7b2163c9b695cfa58e)
- Build: Ubuntu 24.04 x86‑64, stable Rust, `cargo build --release --locked`
- [GitHub Actions artifact 17880716147](https://github.com/xavanish/finarchy/actions/runs/51868023996/artifacts/17880716147)
- Archive SHA‑256: `3d162fd909585b091926b1e5e4605a897e10cfeef8fa76258ab2c667077baec3`
- Executable SHA‑256: `2ac53faf79853efd88da79834f25f1554f2d5c4919e064aa9469ff3ee019bfd5`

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
