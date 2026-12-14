# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

The 0.3.0 staging branch retains plugin and helper version `0.2.9` until release.

## Build provenance

- [Public build run 49351132668](https://github.com/xavanish/finarchy/actions/runs/49351132668)
- [Build log with the executable SHA‑256 (step 16)](https://github.com/xavanish/finarchy/actions/runs/49351132668/job/151872436742#step:16:1)
- [Source commit `a01813f9cce6a5ae65b4ad734d64384be6abc737`](https://github.com/xavanish/finarchy/tree/a01813f9cce6a5ae65b4ad734d64384be6abc737)
- Build: Ubuntu 24.04 x86‑64, Rust 1.100.1, `cargo build --release --locked`
- [GitHub Actions artifact 16790672570](https://github.com/xavanish/finarchy/actions/runs/49351132668/artifacts/16790672570)
- Archive SHA‑256: `4a4fbfd698a21790f6f849b199cd026f75861b2753192d267ba26a8e90a88d1c`
- Executable SHA‑256: `f798a5fae496c946df3ff70a777438c8edd0ba60b42e3fed68e01d8e44245846`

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
