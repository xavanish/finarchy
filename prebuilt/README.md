# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

The plugin and bundled helper are both version `0.6.0-stage.1`.

## Build provenance

- [Public build run 52114591815](https://github.com/xavanish/finarchy/actions/runs/52114591815)
- [Build log with the executable SHA‑256 (step 17)](https://github.com/xavanish/finarchy/actions/runs/52114591815/job/161145239071#step:17:1)
- [Source commit `b94136483876862a9d74e0dda1a074067792d429`](https://github.com/xavanish/finarchy/tree/b94136483876862a9d74e0dda1a074067792d429)
- Build: Ubuntu 24.04 x86‑64, stable Rust, `cargo build --release --locked`
- [GitHub Actions artifact 17978602092](https://github.com/xavanish/finarchy/actions/runs/52114591815/artifacts/17978602092)
- Archive SHA‑256: `b412dc822a5fea4a3c5f73086692971a669bd3c581845a117d719f01655a8511`
- Executable SHA‑256: `dd649167ed74c29aecd6e9b02c766f05f557f8981d636d2f3c2837321c63da99`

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
