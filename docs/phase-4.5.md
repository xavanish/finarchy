# Phase 4.5 — Settings and menu usability

Start after Phase 4 subtitle testing. Keep the current settings format and
permissions. Prioritize tasks people perform while browsing and watching.

## First pass

1. **Find a setting.** Add a search field to Settings. Match section names,
   control labels and familiar terms such as “captions”, “Greek” and “cache”.
   Show the section and scope beside each result. Selecting a result should
   open the right page, scroll the control into view and focus it.
2. **Understand the scope.** Label changes as “This device”, “Jellyfin account”,
   “This title” or “This session”. Explain why an option is unavailable and
   what enables it. Keep administrator-only entries out of ordinary accounts.
3. **Organize frequent actions.** Group language, timing and appearance in
   Subtitles. Put double subtitle controls near the primary selector. Keep
   playback actions at the top of poster menus and destructive actions in a
   separate group with their current confirmations.
4. **Review and undo.** Keep Save and Discard visible while editing. Show
   which values will change and preserve the draft when navigation is cancelled.

## Acceptance checks

- Find Greek priority and the second subtitle controls using only the keyboard.
- Reorder Home rows, navigate away, cancel, and verify the draft is intact.
- Check narrow and wide layouts, text wrapping, keyboard focus, Escape and
  contrast in light and dark themes. Return focus to the invoking menu item.
- Confirm that searching and opening menus cause no writes, that non-admin
  search results never expose admin pages, and that switching accounts clears
  previous results. Use isolated accounts and offscreen fixtures.
