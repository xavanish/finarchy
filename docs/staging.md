# Smarter Home · `0.6.0-stage.1`

Check out `staging/0.6.0` to use the bundled Linux x86‑64 helper. If you have
a local `bin/finarchy` override, rebuild it with `make install` before restarting the shell.
In **Profile → All settings → Home**, move or hide any of the eleven rows.
Existing layouts keep their order and get the three new rows at the end.
Back up local settings before saving a new layout if you plan to downgrade:
older helpers reject unknown settings.

- **Continue watching** puts unfinished videos first within each page and sorts
  by most recent play. Missing dates retain their server order within ties.
- **Continue a Series** highlights episodes from the first Next Up page added
  or premiered in the past 30 days. Next Up keeps its full paged list.
- **Recently Released** uses movie and series premieres in the past 90 days,
  regardless of when the library imported them.
- **Rediscover** looks for completed movies and series last watched at least
  180 days ago, excluding titles in progress.
- **Because you watched** uses the first of two recent distinct watched titles
  with eligible matches. **Recommended for you** alternates between their
  remaining suggestions. Both exclude played and in-progress titles.
- **Include suggested titles in Spotlight** mixes up to two recommendations
  from visible rows with recently added titles. Hiding Recently added still
  disables Spotlight. The widget switch also applies.

Discovery uses the active Jellyfin account. Missing dates and limited history
can leave rows empty. No external recommendation service or local history
database is required.
