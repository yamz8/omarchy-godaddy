# omarchy-godaddy

`omarchy-godaddy` is an Omarchy bar plugin for a GoDaddy account. A globe sits on
the bar and counts down to the next domain that needs you. Its panel lists
every domain by expiry, shows any domain's DNS records, and checks whether a
name is free to register and what it costs.

It only ever reads. It runs GoDaddy's official CLI, `gddy`, for four read-only
commands and nothing else, so nothing in the panel can change, renew, buy or
delete anything.

## What it shows

**On the bar.** The globe turns the theme's urgent colour and shows the days
left (`5d`, or `!` once expired) when a domain:

- has expired, or
- expires within the warning window (30 days by default) **and won't renew on
  its own**.

Domains that auto-renew stay quiet unless you turn on *Warn about domains that
auto-renew too*. Hovering the globe names the next renewal either way.

**Domains.** Every domain in the account, soonest to expire first, with its
expiry date, whether it auto-renews, and whether its DNS is hosted elsewhere.
Type to filter. Enter opens the domain's DNS records, and Ctrl+Enter copies
its name.

**DNS.** One domain's records: A, AAAA, CNAME, MX, TXT, SRV, CAA, NS and SOA,
with TTL and priority. Typing a record type (`mx`, `txt`) shows only that
type, and anything else searches names and values. Enter copies the selected
record's value. Esc goes back to Domains.

If a domain's nameservers aren't GoDaddy's, the panel says so above the
records. GoDaddy still keeps a zone for such a domain, but nobody resolves
from it, so those records are not the live ones.

**Availability.** Type a domain, or just a name for `.com`, and press Enter.
A pasted URL works too. The answer comes from a full registry check and shows
the price of each term with its renewal price. Prices exclude taxes and the
ICANN fee. *Register at GoDaddy* (or Ctrl+Enter) opens GoDaddy's own search
page in your browser, and the purchase happens there.

## Keys

| Key | Does |
|---|---|
| ↑ ↓ | Select |
| Enter | Domains: open DNS · DNS: copy value · Availability: check |
| Ctrl+Enter | Domains: copy name · Availability: open GoDaddy to register |
| Ctrl+1 / 2 / 3 | Domains / DNS / Availability |
| Ctrl+R | Refresh what's shown |
| Tab | Next panel on the bar |
| Esc | Back from DNS, otherwise close |

Left-click the globe for the panel. Right-click opens your GoDaddy domain
portfolio in the browser.

From a keybinding or a script:

```bash
omarchy-shell yamz8.godaddy toggle
omarchy-shell yamz8.godaddy dns example.com
omarchy-shell yamz8.godaddy check brand.io
```

## Requirements

- **Omarchy 4** (Quattro shell).
- **The GoDaddy CLI, `gddy`.** Not in the Arch repos or the AUR yet, so
  install it the way GoDaddy documents. The script checks a SHA-256 and puts
  one binary in `~/.local/bin`:

  ```bash
  curl -fsSL https://github.com/godaddy/cli/releases/latest/download/install.sh | bash
  ```

  Re-run the same command to update it. GoDaddy describes `gddy` as alpha.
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
| Warn this many days before a domain expires | 30 | The window in which a domain lights the globe |
| Warn about domains that auto-renew too | off | On: every domain in the window lights it |
| Background refresh (hours, 0 = off) | 12 | See below |

## What runs, and when

- **In the background:** one domain list every 12 hours, starting when the
  shell starts. Set the refresh to 0 to turn it off. The panel still fetches
  when it opens. The day counts move along hourly from the last list without
  asking GoDaddy again.
- **When the panel opens:** the domain list again, if the last one is over ten
  minutes old or failed.
- **When you ask:** a domain's DNS records, or an availability check.

Every call goes through `bin/godaddy`, which:

- runs only `gddy auth status`, `gddy pat list`, `gddy domain list`,
  `gddy dns list` and `gddy domain available`, always against GoDaddy's
  production API, with a 30-second limit;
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

MIT. Not affiliated with or endorsed by GoDaddy. GoDaddy is a trademark of
GoDaddy Operating Company, LLC.
