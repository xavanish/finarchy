# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

The Home paging candidate retains plugin version `0.2.8.1` and helper version `0.2.8` during staging.

## Build provenance

- [Public build run 49113480593](https://github.com/xavanish/finarchy/actions/runs/49113480593)
- [Build log with the executable SHA‑256 (step 16)](https://github.com/xavanish/finarchy/actions/runs/49113480593/job/151078377709#step:16:1)
- [Source commit `1928d374adb11e3878652599e3c4ce9c520cca85`](https://github.com/xavanish/finarchy/tree/1928d374adb11e3878652599e3c4ce9c520cca85)
- Build: Ubuntu 24.04 x86‑64, Rust 1.100.1, `cargo build --release --locked`
- [GitHub Actions artifact 16676285953](https://github.com/xavanish/finarchy/actions/runs/49113480593/artifacts/16676285953)
- Archive SHA‑256: `ebc98f354e9f7b165d0c23381f011d89eda127c7d19fc7408904236758a2ed72`
- Executable SHA‑256: `e979e220a659bc635bf199d4c72c2e9990862c36467bbfe4b972662b2b678797`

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
