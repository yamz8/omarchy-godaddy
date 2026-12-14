<p align="center">
  <img src="assets/banner.png" width="240" alt="GoDaddy's mark woven through Omarchy's mark">
</p>

<h1 align="center">omarchy-godaddy</h1>

<p align="center">
  Your GoDaddy domains in the Omarchy bar.<br>
  Search what's free, compare prices, and see renewals coming. Read-only.
</p>

<p align="center">
  <a href="https://x.com/yamzeight/status/2131412372879528181"><img src="https://img.shields.io/badge/Watch_the_demo-on_X-000000?style=flat-square&logo=x&logoColor=white" alt="Watch the demo on X"></a>
  <a href="https://github.com/yamz8/omarchy-godaddy/releases/latest"><img src="https://img.shields.io/github/v/release/yamz8/omarchy-godaddy?style=flat-square&color=9ECE6A&label=release" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-1BDBDB?style=flat-square" alt="MIT licence"></a>
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#keys">Keys</a> ·
  <a href="#settings">Settings</a> ·
  <a href="CHANGELOG.md">Changelog</a>
</p>

## About

`omarchy-godaddy` is an Omarchy bar plugin for a GoDaddy account. GoDaddy's
mark sits on the bar and counts down to the next domain that needs you. Its
panel has two tabs: **SEARCH** checks whether a domain is free to register,
and what it costs; **MY DOMAINS** lists every domain by expiry, and clicking
one shows its renewal, nameservers and DNS records.

It only ever reads. It runs GoDaddy's official CLI, `gddy`, for six read-only
commands, plus signing in when you click to, so nothing in the panel
can change, renew, buy or delete anything in your account.

<p align="center">
  <a href="https://x.com/yamzeight/status/2131412372879528181">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="assets/post-dark.webp">
      <img src="assets/post-light.webp" width="600" alt="The demo post on X: Made a GoDaddy plugin for Omarchy. Search, filter and track your domains from the bar.">
    </picture>
  </a>
</p>

## What it shows

**On the bar.** The mark turns the theme's urgent colour and shows the days
left (`5d`, or `!` once expired) when a domain:

- has expired, or
- expires within the warning window (30 days by default) **and won't renew on
  its own**.

Domains that auto-renew stay quiet unless you turn on *Warn about domains that
auto-renew too*. Hovering the mark names the next renewal either way.

**MY DOMAINS.** Every domain in the account, soonest to expire first, with
its expiry date and the days left, flagging any that renew manually or have
DNS hosted elsewhere. Type to filter. The copy button at the end of a row
copies its name, as do Ctrl+Enter and right-click.

**A domain.** Click a domain, or press Enter, to open it: renewal, nameservers
and status, then its DNS records (A, AAAA, CNAME, MX, TXT, SRV, CAA, NS, SOA).
Click a record, or press Enter, to copy its value. A zone with more than eight
records gets a filter: typing a record type (`mx`, `txt`) shows only that
type, and anything else searches names and values. Esc goes back.

If a domain's nameservers aren't GoDaddy's, the page says so. GoDaddy may
still keep a zone for it, but nobody resolves from it.

**SEARCH.** The panel opens here. Type a domain, or just a name, and press Enter. A pasted URL
works too. The panel checks that exact domain (a bare name means `.com`) with
a full registry check, and shows its first-year and renewal price. Below it,
*More options* lists other available domains for the same name, with their
prices; click one, or pick it with ↑ ↓ and Enter, to check it. *Register at
GoDaddy* (or Ctrl+Enter) opens GoDaddy's own search page in your browser, and
the purchase happens there. A domain you already own says so, and opens to
its page. Prices exclude taxes and the ICANN fee.

The button at the end of the search box opens the filter, like GoDaddy's:

- **Sort by** Recommended (the name's own endings first) or price, low to
  high.
- **Endings**: tick which of 15 common endings to look through. Six are on to
  start with; with none ticked, any ending is fair game.
- **Similar names**: off shows only the name you typed, in other endings.

The filter stays as you left it until the shell restarts.

**Settings.** The tile in the header corner opens it: the account you're
signed in as, and the refresh and warning settings. Its corner tiles open
GoDaddy and go back. It shows the identity `gddy` reports, usually your
email, so leave it out of screenshots you share. The small sync icon beside
the count on MY DOMAINS refreshes the list now, for after a change made on
GoDaddy.

## Keys

| Key | Does |
|---|---|
| Ctrl+1 / Ctrl+2 | SEARCH / MY DOMAINS |
| ↑ ↓ | Select |
| Enter | Open the domain · on a domain: copy the record · on SEARCH: search, or check the picked option |
| Ctrl+Enter | Copy the domain name · on SEARCH: register at GoDaddy |
| Esc | Back from a domain or settings, clear the field, then close |
| Backspace, ← | Back from a domain or settings |
| Ctrl+R | Refresh what's shown |
| Ctrl+F | On SEARCH: open or close the filter |
| ↑ ↓ ← → · Space | In the filter: move between options · toggle the one highlighted |
| Tab | Next panel on the bar |

Left-click the mark for the panel. Right-click opens your GoDaddy domain
portfolio in the browser.

From a keybinding or a script:

```bash
omarchy-shell yamz8.godaddy toggle
omarchy-shell yamz8.godaddy dns example.com
omarchy-shell yamz8.godaddy check brand.io
omarchy-shell yamz8.godaddy search
omarchy-shell yamz8.godaddy settings
omarchy-shell yamz8.godaddy filters
```

## Requirements

- **Omarchy 4** (Quattro shell).
- **The GoDaddy CLI, `gddy`.** Not in the Arch repos or the AUR yet. Download
  a pinned release from [GoDaddy's releases](https://github.com/godaddy/cli/releases),
  check it against the SHA-256 below before unpacking anything, and put its
  one binary in `~/.local/bin`. For v0.3.5 on x86_64 Linux:

  ```bash
  cd "$(mktemp -d)"
  curl -fsSLO https://github.com/godaddy/cli/releases/download/v0.3.5/gddy-x86_64-unknown-linux-gnu.tar.gz
  echo "bf0115baa1ebd919f4a666a974dce9446a19a6278877d27328aa300829ab6aea  gddy-x86_64-unknown-linux-gnu.tar.gz" | sha256sum -c
  tar -xzf gddy-x86_64-unknown-linux-gnu.tar.gz gddy
  install -Dm755 gddy ~/.local/bin/gddy
  ```

  If `sha256sum -c` does not print `OK`, stop. On ARM, use
  `gddy-aarch64-unknown-linux-gnu.tar.gz` with
  `7eb087c879999afdec6d7ce9017baa6ddd8e4ff80b84c79a73f382ac25e96fa3`. To
  update, take a newer release's tarball and the SHA-256 GitHub lists beside
  it on the release page. GoDaddy describes `gddy` as alpha.
- **A GoDaddy account signed in to `gddy`.** Click *Sign in* in the panel, or
  run `gddy auth login`. Either way GoDaddy's consent page opens in your
  browser. A personal access token works too (`gddy pat add`, or
  `GDDY_PAT`), and only needs the `domains.domain:read` scope.
- `jq` and `wl-copy`, which Omarchy ships.

## Install

```bash
omarchy plugin add https://github.com/yamz8/omarchy-godaddy --enable
```

Or from a clone: put the folder at `~/.config/omarchy/plugins/yamz8.godaddy`
and run `omarchy bar put yamz8.godaddy --section right`.

## Remove

```bash
omarchy plugin remove yamz8.godaddy
```

That removes the plugin only. `gddy` and its sign-in stay. To sign out, run
`gddy auth logout`. To remove `gddy`, delete `~/.local/bin/gddy` and
`~/.config/gddy`.

## Settings

Under the widget's settings in the bar editor:

| Setting | Default | |
|---|---|---|
| Warn this many days before a domain expires | 30 | The window in which a domain lights the mark |
| Warn about domains that auto-renew too | off | On: every domain in the window lights it |
| Background refresh (hours, 0 = off) | 12 | See below |

## What runs, and when

- **In the background:** one domain list every 12 hours, starting when the
  shell starts. Set the refresh to 0 to turn it off. The panel still fetches
  when it opens. The day counts move along hourly from the last list without
  asking GoDaddy again.
- **When the panel opens:** the domain list again, if the last one is over ten
  minutes old or failed.
- **When you ask:** a domain's DNS records, or a search: one availability
  check and one list of suggestions.

Every call goes through `bin/godaddy`, which:

- runs only `gddy auth status`, `gddy pat list`, `gddy domain list`,
  `gddy dns list`, `gddy domain available` and `gddy domain suggest`,
  always against GoDaddy's production API, with a 30-second limit;
- checks that you're signed in **before** running a data command, because a
  signed-out `gddy` starts a browser login by itself;
- runs `gddy` with a stand-in `xdg-open` that opens nothing, so a background
  refresh can never pop a browser up even if a token refresh fails;
- accepts only a well-formed domain name as an argument, and caps every answer
  at 4 MiB.

Signing in is the one exception. It runs `gddy auth login` in a terminal you
can see, and only when you click *Sign in*.

Everything GoDaddy returns is treated as untrusted. Fields are type-checked
and length-capped, lists are bounded, and every label is drawn as plain text.

## Tests

```bash
node --test tests/godaddy.test.mjs   # parsing, expiry arithmetic, validation
bash tests/helper.test.sh            # bin/godaddy against a stand-in gddy
```

Neither test contacts GoDaddy.

## Licence

MIT. Not affiliated with or endorsed by GoDaddy. GoDaddy and its mark are trademarks of
GoDaddy Operating Company, LLC.

The mark in `GoDaddyMark.qml` is drawn from the `godaddy` path in
[Simple Icons](https://simpleicons.org) (CC0-1.0), in the theme's colours.
It is used only to show which service the plugin is for.
