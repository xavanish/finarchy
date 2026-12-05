# Bundled Finarchy backend

This review candidate includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

## Build provenance

- [Public build run 47561130183](https://github.com/xavanish/finarchy/actions/runs/47561130183)
- [Source commit `9ffb7d93a268012ac41cf422acd4d57410791ef4`](https://github.com/xavanish/finarchy/tree/9ffb7d93a268012ac41cf422acd4d57410791ef4)
- Build: Ubuntu 24.04 x86‑64, Rust 1.100.1, `cargo build --release --locked`
- [GitHub Actions artifact 15950330476](https://github.com/xavanish/finarchy/actions/runs/47561130183/artifacts/15950330476)
- Archive SHA‑256: `6b581885fd0ff93c0b75c974f6287f0931723e5aa8e679fa64516ae0a07f6535`
- Executable SHA‑256: `48d1d7b6d671dbb901fbb8e9dc8d6c9e654b03b71f75461b1855e141dd556eca`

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
