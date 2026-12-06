# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

Plugin version `0.2.8.1` reuses the tested backend. The helper reports `0.2.8`
because Cargo versions use three numeric components.

## Build provenance

- [Public build run 47588285583](https://github.com/xavanish/finarchy/actions/runs/47588285583)
- [Build log with the executable SHA‑256 (step 16)](https://github.com/xavanish/finarchy/actions/runs/47588285583/job/145888398855#step:16:1)
- [Source commit `e4f697a82a33578b2ef26623cde5e9b907a0e69b`](https://github.com/xavanish/finarchy/tree/e4f697a82a33578b2ef26623cde5e9b907a0e69b)
- Build: Ubuntu 24.04 x86‑64, Rust 1.100.1, `cargo build --release --locked`
- [GitHub Actions artifact 15962230062](https://github.com/xavanish/finarchy/actions/runs/47588285583/artifacts/15962230062)
- Archive SHA‑256: `c5358691a643ffa8a0fede64d853c31ffea6abbb608d798c9fd64fa19589ab50`
- Executable SHA‑256: `72ed8340098c0b5e8fd23f9619b26f21b767ee0ac67dc9a275b0bdc0800c299e`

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
