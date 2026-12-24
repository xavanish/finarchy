# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

The plugin and bundled helper are both version `0.4.0`.

## Build provenance

- [Public build run 51664429920](https://github.com/xavanish/finarchy/actions/runs/51664429920)
- [Build log with the executable SHA‑256 (step 17)](https://github.com/xavanish/finarchy/actions/runs/51664429920/job/159701297798#step:17:1)
- [Source commit `5190211bdf92f6c88e42fd84ca32fe5e0d3462b0`](https://github.com/xavanish/finarchy/tree/5190211bdf92f6c88e42fd84ca32fe5e0d3462b0)
- Build: Ubuntu 24.04 x86‑64, stable Rust, `cargo build --release --locked`
- [GitHub Actions artifact 17800955099](https://github.com/xavanish/finarchy/actions/runs/51664429920/artifacts/17800955099)
- Archive SHA‑256: `cf552418570ca2301a9c3a6c4b6c0151581d25239c6866a0246c312731954dbb`
- Executable SHA‑256: `923ca3ad4b3d8b937739c5398a2c73682508700f7cd911d64b107af71862de61`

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
