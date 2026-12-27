# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

The plugin and bundled helper are both version `0.5.0`.

## Build provenance

- [Public build run 52084163944](https://github.com/xavanish/finarchy/actions/runs/52084163944)
- [Build log with the executable SHA‑256 (step 17)](https://github.com/xavanish/finarchy/actions/runs/52084163944/job/161047668130#step:17:1)
- [Source commit `0cbbab9619ef00e6c535e9e927ae8f976a14abb2`](https://github.com/xavanish/finarchy/tree/0cbbab9619ef00e6c535e9e927ae8f976a14abb2)
- Build: Ubuntu 24.04 x86‑64, stable Rust, `cargo build --release --locked`
- [GitHub Actions artifact 17965604601](https://github.com/xavanish/finarchy/actions/runs/52084163944/artifacts/17965604601)
- Archive SHA‑256: `0e0a64ce816e0125c60628914b287c02c1e349b573384e968305691706d7f83b`
- Executable SHA‑256: `af86b4beb3be2f12b857ef25bbcb5436da14282479ddd8c8693feba678771fcd`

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
