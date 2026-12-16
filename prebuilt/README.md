# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

The plugin and bundled helper are both version `0.3.0`.

## Build provenance

- [Public build run 49873010045](https://github.com/xavanish/finarchy/actions/runs/49873010045)
- [Build log with the executable SHA‑256 (step 16)](https://github.com/xavanish/finarchy/actions/runs/49873010045/job/153688012932#step:16:1)
- [Source commit `62dab0b62de6840cf952b8025bb87b714cdc1cb9`](https://github.com/xavanish/finarchy/tree/62dab0b62de6840cf952b8025bb87b714cdc1cb9)
- Build: Ubuntu 24.04 x86‑64, stable Rust, `cargo build --release --locked`
- [GitHub Actions artifact 17033839841](https://github.com/xavanish/finarchy/actions/runs/49873010045/artifacts/17033839841)
- Archive SHA‑256: `0cbf49364426c2fa6f9e566d70e91f92d0c6dc1db650fdb11a8a3ca0e656f555`
- Executable SHA‑256: `7f52158fa2303e341100642a4701a5e8cf5cf6cf883656032751e8cd27496d10`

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
