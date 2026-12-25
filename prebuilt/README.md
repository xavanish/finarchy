# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

The plugin and bundled helper are both version `0.4.1-stage.1`.

## Build provenance

- [Public build run 51815930960](https://github.com/xavanish/finarchy/actions/runs/51815930960)
- [Build log with the executable SHA‑256 (step 17)](https://github.com/xavanish/finarchy/actions/runs/51815930960/job/160191504086#step:17:1)
- [Source commit `9d8446a94bbf66f576c969bea7611c9e55ec3f24`](https://github.com/xavanish/finarchy/tree/9d8446a94bbf66f576c969bea7611c9e55ec3f24)
- Build: Ubuntu 24.04 x86‑64, stable Rust, `cargo build --release --locked`
- [GitHub Actions artifact 17860990132](https://github.com/xavanish/finarchy/actions/runs/51815930960/artifacts/17860990132)
- Archive SHA‑256: `c09bc45bcc78265feacacd9af48d5aa3b2a33183e0a8b0f75f9c2c9d8fdf2cbb`
- Executable SHA‑256: `e521934d9afe5a16896cc6b16537fc795148a9e83c06851e325e91a7810ee0c0`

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
