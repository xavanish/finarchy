# Bundled Finarchy backend

Finarchy includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

The plugin and bundled helper are both version `0.6.0`.

## Build provenance

- [Public build run 52719029438](https://github.com/xavanish/finarchy/actions/runs/52719029438)
- [Build log with the executable SHA‑256 (step 17)](https://github.com/xavanish/finarchy/actions/runs/52719029438/job/163159851588#step:17:1)
- [Source commit `541ee0bd78203b0337a4102dba64bb13d8ad59a2`](https://github.com/xavanish/finarchy/tree/541ee0bd78203b0337a4102dba64bb13d8ad59a2)
- Build: Ubuntu 24.04 x86‑64, stable Rust, `cargo build --release --locked`
- [GitHub Actions artifact 18228765209](https://github.com/xavanish/finarchy/actions/runs/52719029438/artifacts/18228765209)
- Archive SHA‑256: `69af02bf37dfb169392a2272b18987cf3917bae0e6c17858bdd24b58b7588f5f`
- Executable SHA‑256: `c85f47259f17b656e42e3d12e05349830c7f47ee2f45c181eae7ecf898a532b7`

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
