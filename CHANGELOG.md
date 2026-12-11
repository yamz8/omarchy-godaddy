# Changelog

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
