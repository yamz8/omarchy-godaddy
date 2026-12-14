# Changelog

## Unreleased

- Every row in MY DOMAINS has a copy button, so a domain
  name can be copied with one click without opening it.
  The icon turns into a check once the name is copied, in place of the
  "Copied" line above the list.
- The README installs `gddy` from a pinned release, checked against its
  SHA-256 before anything is unpacked, in place of piping GoDaddy's latest
  install script to a shell.
- The helper caps gddy's error output at 64 KiB as it is captured, not only
  when it is read back, so a runaway stream never grows on disk.

## 0.2.1 - 2026-12-11

- SEARCH keeps its final shape while GoDaddy answers: the card shows the
  domain being checked at once, with a spinner and placeholder prices, and
  More options shows placeholder rows the size of the real ones. Results
  fade in where the placeholders were, so the panel no longer jumps.
- Picking a domain from More options shows its suggested price at once and
  says "Confirming…" while the full registry check runs, instead of
  starting over as a blank search. The card turns to Taken if the registry
  disagrees with the suggestion.
- The SEARCH filter works from the keyboard. Ctrl+F opens and closes it;
  the arrow keys move a highlight across sort, endings, similar names and
  Done, Space toggles the highlighted option, and Enter or Esc applies it.

## 0.2.0 - 2026-12-11

- Redesign the panel at the size of Omarchy's own panels, 380 wide.
- Replace the Domains, DNS and Availability tabs with two, SEARCH and MY
  DOMAINS, drawn the way the Basecamp plugin draws its tabs. DNS is no longer
  a tab: click a domain to open its renewal, nameservers and DNS records, and
  Esc to go back. SEARCH says when you already own a domain.
- Show only what is unusual on a domain row: manual renewal or DNS hosted
  elsewhere.
- Search lists other available endings for the name, with prices, under
  the domain checked. A filter button at the end of the search box sorts
  them by price and picks the endings to look through, like GoDaddy's own.
- Replace the header's refresh and open buttons with one settings tile,
  drawn the way the Agents panel draws its own. Settings shows the signed-in
  account and the refresh and warning settings; its tiles open GoDaddy and
  go back. A small sync icon beside the count on MY DOMAINS refreshes the
  list.
- Fix the `omarchy-shell` page commands sometimes landing on the domain list
  when the panel was closed.
- Open on SEARCH, the first tab. Lists of domains and DNS records start
  with nothing picked until you use the arrows or the mouse.
- Keep secondary text lighter than the main text in light themes too; it
  came out darker than the values before.
- Draw GoDaddy's mark on the bar and in the panel, in the theme's colours,
  instead of a globe.
- Show a domain's first-year and renewal price on its result card.
- Fix every `gddy` error showing as "couldn't be read": `gddy` reports
  failures on stderr, and the helper now passes them on. A domain on another
  provider's nameservers now says its DNS is hosted elsewhere.

## 0.1.0 - 2026-12-11

- Add a bar globe that counts down to the next domain needing attention: one
  that has expired, or expires inside the warning window without auto-renew.
- List every domain in the GoDaddy account by expiry, with auto-renew and
  whether its DNS is hosted elsewhere.
- Show a domain's DNS records, filterable by type, name or value, and warn
  when its nameservers aren't GoDaddy's.
- Check whether a domain can be registered, with the price and renewal price
  of each term, and hand off to GoDaddy's site to buy.
- Run everything through GoDaddy's official `gddy` CLI, read-only, with a
  helper that refuses to start a browser login from the background.
