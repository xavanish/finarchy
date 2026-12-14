# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

Plugin and helper version: `0.2.9`.

## Build provenance

- [Public build run 49297880929](https://github.com/xavanish/finarchy/actions/runs/49297880929)
- [Build log with the executable SHA‑256 (step 16)](https://github.com/xavanish/finarchy/actions/runs/49297880929/job/151682030052#step:16:1)
- [Source commit `0448d1c05a355e08c4a6a2c00a7351eefabf3091`](https://github.com/xavanish/finarchy/tree/0448d1c05a355e08c4a6a2c00a7351eefabf3091)
- Build: Ubuntu 24.04 x86‑64, Rust 1.100.1, `cargo build --release --locked`
- [GitHub Actions artifact 16757435888](https://github.com/xavanish/finarchy/actions/runs/49297880929/artifacts/16757435888)
- Archive SHA‑256: `6e45bacc92c4389404cec40975862af349acb74fdf383accdf2977073ddc818e`
- Executable SHA‑256: `d9c7a9012f51fcaf569ed25601a6733132ce684b9116ac009b7fe83032453d2f`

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
