# Bundled Finarchy backend

This review candidate includes the Linux x86‑64 backend at
[`linux-x86_64/finarchy`](linux-x86_64/finarchy). Omarchy downloads it as part of the
plugin checkout. The launcher prefers an explicitly installed `bin/finarchy`
when present; otherwise it runs the bundled copy. It makes no download itself.

## Build provenance

- [Public build run 47528874590](https://github.com/xavanish/finarchy/actions/runs/47528874590)
- [Source commit `40bb791c26f457d9547b6ac5e4645eac937e1bb5`](https://github.com/xavanish/finarchy/tree/40bb791c26f457d9547b6ac5e4645eac937e1bb5)
- Build: Ubuntu 24.04 x86‑64, Rust 1.100.1, `cargo build --release --locked`
- [GitHub Actions artifact 15935969512](https://github.com/xavanish/finarchy/actions/runs/47528874590/artifacts/15935969512).
  Archive SHA‑256: `4344b182f38444f106a301bbf69b54504d88ba1172b7822f1327456de2f7e518`
- Executable SHA‑256: `51c2d9171ef44f322e745db00a7add395119e38a77f1ce72208f9bb2f1f9bd0f`

The public build produced the same bytes as the executable tested with the
unmodified **Add Plugin** command on a clean Omarchy 4.5 VM. That test verified
first-attempt enablement and opening the Jellyfin sign-in screen from the bar,
without Cargo or a separate setup step.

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
