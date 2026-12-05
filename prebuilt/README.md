# Bundled Finarchy backend

This review candidate includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

## Build provenance

- [Public build run 47532950525](https://github.com/xavanish/finarchy/actions/runs/47532950525)
- [Source commit `753aad40ec7754a1f0d1ac21b391937af7573351`](https://github.com/xavanish/finarchy/tree/753aad40ec7754a1f0d1ac21b391937af7573351)
- Build: Ubuntu 24.04 x86‑64, Rust 1.100.1, `cargo build --release --locked`
- [GitHub Actions artifact 15938356529](https://github.com/xavanish/finarchy/actions/runs/47532950525/artifacts/15938356529)
- Archive SHA‑256: `ad81049fcd20bc2ef36bd6a086df49607fba446247b0c6a456c8c5a490db853d`
- Executable SHA‑256: `01974fef01945a550d9e3792e6e33800053d586cca228f6649f36672c55c5dbe`

From the repository root, verify the bundled copy with:

```sh
sha256sum --strict -c prebuilt/SHA256SUMS
git ls-tree -r HEAD -- src Cargo.lock Cargo.toml |
  sha256sum --strict -c prebuilt/SOURCES.sha256
```

CI checks both sums and starts the bundled backend against an empty local
profile. The Actions artifact is temporary; the source commit and checksums
remain recorded here. See [third-party notices](THIRD-PARTY-NOTICES.txt) for
the bundled dependencies.
