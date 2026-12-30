# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

The plugin and bundled helper are both version `0.7.0-stage.2`.

## Build provenance

- [Public build run 52751050359](https://github.com/xavanish/finarchy/actions/runs/52751050359)
- [Build log with the executable SHA‑256 (step 17)](https://github.com/xavanish/finarchy/actions/runs/52751050359/job/163267888761#step:17:1)
- [Source commit `04a49edb05e37eaaabc09e4b4277bfae01a2680c`](https://github.com/xavanish/finarchy/tree/04a49edb05e37eaaabc09e4b4277bfae01a2680c)
- Build: Ubuntu 24.04 x86‑64, stable Rust, `cargo build --release --locked`
- [GitHub Actions artifact 18240014817](https://github.com/xavanish/finarchy/actions/runs/52751050359/artifacts/18240014817)
- Archive SHA‑256: `eb9fd659d188a558bdacd4f5f6aee805d76f12311f6a877cac8d90d1ed7eb845`
- Executable SHA‑256: `8fe68bcf5e88015501eb367529f14076f6b596e2a0bdc80dbbbc51be4864d58b`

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
