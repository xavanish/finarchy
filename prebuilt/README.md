# Bundled Finarchy backend

This review candidate includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

## Build provenance

- [Public build run 47562671089](https://github.com/xavanish/finarchy/actions/runs/47562671089)
- [Build log with the executable SHA‑256 (step 16)](https://github.com/xavanish/finarchy/actions/runs/47562671089/job/145807324407#step:16:1)
- [Source commit `2eb879f5b18774f98b12dcdad84bed257dadc5f5`](https://github.com/xavanish/finarchy/tree/2eb879f5b18774f98b12dcdad84bed257dadc5f5)
- Build: Ubuntu 24.04 x86‑64, Rust 1.100.1, `cargo build --release --locked`
- [GitHub Actions artifact 15950997364](https://github.com/xavanish/finarchy/actions/runs/47562671089/artifacts/15950997364)
- Archive SHA‑256: `34e6f64355abba1ed0714e5f7397b9d3138c91e7c1f1608c14bf71a28e0c60bf`
- Executable SHA‑256: `48d1d7b6d671dbb901fbb8e9dc8d6c9e654b03b71f75461b1855e141dd556eca`

The rebuild produced the same bytes as `linux-x86_64/finarchy`. Step 16 logs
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
