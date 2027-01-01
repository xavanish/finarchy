# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

The plugin and bundled helper are both version `0.7.0`.

## Build provenance

- [Public build run 53118483476](https://github.com/xavanish/finarchy/actions/runs/53118483476)
- [Build log with the executable SHA‑256 (step 17)](https://github.com/xavanish/finarchy/actions/runs/53118483476/job/164488118678#step:17:1)
- [Source commit `208ca04e120388de8e74ef7f052553879c1093ff`](https://github.com/xavanish/finarchy/tree/208ca04e120388de8e74ef7f052553879c1093ff)
- Build: Ubuntu 24.04 x86‑64, Rust 1.101.0, `cargo build --release --locked`
- [GitHub Actions artifact 18393233983](https://github.com/xavanish/finarchy/actions/runs/53118483476/artifacts/18393233983)
- Archive SHA‑256: `54663c6211a95e22fe18844138eb07e8a61bb7a131ecf3a3046dd7828811f595`
- Executable SHA‑256: `72c502aad709a0977c557414dca7900a080f9625b4bdc362dedf5624dd6bd2b4`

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
