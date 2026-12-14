# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

The 0.3.0 staging branch retains plugin and helper version `0.2.9` until release.

## Build provenance

- [Public build run 49321867829](https://github.com/xavanish/finarchy/actions/runs/49321867829)
- [Build log with the executable SHA‑256 (step 16)](https://github.com/xavanish/finarchy/actions/runs/49321867829/job/151767108778#step:16:1)
- [Source commit `e8f47d03502a71d2de720e9716025c569f3d6213`](https://github.com/xavanish/finarchy/tree/e8f47d03502a71d2de720e9716025c569f3d6213)
- Build: Ubuntu 24.04 x86‑64, Rust 1.100.1, `cargo build --release --locked`
- [GitHub Actions artifact 16772041855](https://github.com/xavanish/finarchy/actions/runs/49321867829/artifacts/16772041855)
- Archive SHA‑256: `4d07ffda472e7fca4f91270dc7bf9dc49b596740b5d0571678e7aeb05ab3fcad`
- Executable SHA‑256: `8c7f592f0f65dc5a9d8e82d03b78b3bc791b5fd31e999f47b9190c5b87bc1e50`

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
