#!/bin/bash
# Tests bin/godaddy against a stand-in gddy, so nothing here reaches
# GoDaddy. The stand-in records every call it gets and which xdg-open it would
# have reached, which is how the browser guard is checked.
#
#   bash tests/helper.test.sh

set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/home"

# The stand-in answers from files the test writes, and logs its arguments.
cat >"$work/bin/gddy" <<'EOF'
#!/bin/bash
echo "$*" >>"$FAKE_DIR/calls"
command -v xdg-open >>"$FAKE_DIR/xdg"
case "$1 $2" in
"auth status") cat "$FAKE_DIR/status" ;;
"pat list") cat "$FAKE_DIR/pats" ;;
*)
  # Real gddy reports failures on stderr; the test picks the stream.
  if [[ -e $FAKE_DIR/to_stderr ]]; then cat "$FAKE_DIR/answer" >&2; else cat "$FAKE_DIR/answer"; fi
  # How much of stderr the helper kept on disk, once this call has written it.
  [[ -e $FAKE_DIR/measure ]] && stat -c %s "$TMPDIR"/*/err >"$FAKE_DIR/err_size" 2>/dev/null
  exit "$(cat "$FAKE_DIR/exit" 2>/dev/null || echo 0)"
  ;;
esac
EOF
chmod +x "$work/bin/gddy"
# A real-looking xdg-open later on PATH, which the guard must shadow.
printf '#!/bin/sh\necho OPENED >>"$FAKE_DIR/opened"\n' >"$work/bin/xdg-open"
chmod +x "$work/bin/xdg-open"

export FAKE_DIR=$work HOME=$work/home PATH="$work/bin:/usr/bin:/bin"
unset GDDY_PAT GDDY_PAT_PROD

signed_in='{"data":{"env":"prod","expired":false,"refreshable":true}}'
signed_out='{"data":{"env":"prod","expired":true,"refreshable":false}}'
no_pats='{"data":[]}'

failures=0
check() {
  if [[ $2 == "$3" ]]; then
    echo "ok   $1"
  else
    echo "FAIL $1: expected [$3], got [$2]"
    failures=$((failures + 1))
  fi
}
reset() {
  : >"$work/calls"
  : >"$work/xdg"
  rm -f "$work/opened" "$work/exit" "$work/to_stderr" "$work/measure" "$work/err_size"
  echo "$1" >"$work/status"
  echo "$no_pats" >"$work/pats"
  echo '{"data":[]}' >"$work/answer"
}
run() { "$here/bin/godaddy" "$@"; }

reset "$signed_in"
check "status signed in" "$(run status)" '{"data":{"signedIn":true}}'

reset "$signed_out"
check "status signed out" "$(run status)" '{"data":{"signedIn":false}}'

reset '{"data":{"env":"prod","expired":false,"refreshable":true,"identity":"someone@example.com","expires_at":"2026-12-11T12:00:00Z"}}'
out=$(run account)
check "account names who is signed in" "$(jq -c '.data | [.signedIn, .oauth, .token, .identity, .refreshable, .expiresAt]' <<<"$out")" '[true,true,false,"someone@example.com",true,"2026-12-11T12:00:00Z"]'
check "account opened no browser" "$([[ -e $work/opened ]] && echo opened || echo never)" never

reset '{"data":{"env":"prod","expired":false,"refreshable":false,"identity":"<b>x</b>'"$(printf 'a%.0s' {1..400})"'"}}'
check "a long identity is cut" "$(run account | jq '.data.identity | length')" 254

reset "$signed_out"
check "account when signed out" "$(run account | jq -c '.data | [.signedIn, .oauth, .identity]')" '[false,false,null]'

reset "$signed_out"
echo '{"data":{"env":"prod"}}' >"$work/pats"
check "a token counts as signed in" "$(run account | jq -c '.data | [.signedIn, .oauth, .token]')" '[true,false,true]'

reset "$signed_in"
echo 'not json' >"$work/status"
check "unreadable auth status reads as signed out" "$(run account | jq -c '.data | [.signedIn, .identity]')" '[false,null]'

reset "$signed_out"
out=$(run domains)
check "domains refused when signed out" "$?" 11
check "signed-out error code" "$(jq -r .error.code <<<"$out")" SIGNED_OUT
check "no data command ran while signed out" "$(grep -c "domain list" "$work/calls")" 0

reset "$signed_out"
echo '{"data":[{"env":"prod","name":"ci"}]}' >"$work/pats"
run domains >/dev/null
check "a stored prod PAT counts as signed in" "$(grep -c "domain list" "$work/calls")" 1

reset "$signed_out"
GDDY_PAT=gd_pat_x run domains >/dev/null
check "GDDY_PAT counts as signed in" "$(grep -c "domain list" "$work/calls")" 1

reset "$signed_in"
echo '{"data":[{"domain":"a.com"}]}' >"$work/answer"
check "domains passes gddy's answer through" "$(run domains)" '{"data":[{"domain":"a.com"}]}'
check "domains asks prod, JSON, with a time limit" \
  "$(grep "domain list" "$work/calls" | grep -c -- "--env prod --json --timeout 30s")" 1
check "gddy saw the plugin's xdg-open, not the real one" \
  "$(sort -u "$work/xdg")" "$here/bin/noopen/xdg-open"

reset "$signed_in"
run dns Example.COM >/dev/null
check "dns lower-cases the domain" "$(grep -c "^dns list example.com " "$work/calls")" 1

reset "$signed_in"
run available brand.io >/dev/null
check "available asks for a definitive check" "$(grep -c "^domain available brand.io .*--check-type full" "$work/calls")" 1

for bad in '' 'x' 'a;b.com' '$(id).com' '-a.com' 'a .com' '../../etc/passwd' 'a.com --env ote'; do
  reset "$signed_in"
  out=$(run dns "$bad")
  check "rejects domain [$bad]" "$?:$(jq -r .error.code <<<"$out")" "12:BAD_DOMAIN"
  check "nothing ran for [$bad]" "$(wc -l <"$work/calls")" 0
done

reset "$signed_in"
echo '{"error":{"code":"ZONE_NOT_FOUND","message":"zone not found"}}' >"$work/answer"
echo 4 >"$work/exit"
out=$(run dns example.com)
check "gddy's error and exit status come through" "$?:$(jq -r .error.code <<<"$out")" "4:ZONE_NOT_FOUND"

reset "$signed_in"
echo '{"error":{"code":"ZONE_NOT_FOUND","message":"zone not found"},"fix":"gddy domain list"}' >"$work/answer"
echo 4 >"$work/exit"
touch "$work/to_stderr"
out=$(run dns example.com 2>/dev/null)
check "an error gddy writes to stderr comes through on stdout" "$?:$out" '4:{"error":{"code":"ZONE_NOT_FOUND","message":"zone not found"}}'

reset "$signed_in"
echo 'panic: something broke' >"$work/answer"
echo 3 >"$work/exit"
touch "$work/to_stderr"
out=$(run dns example.com 2>/dev/null)
check "stderr that isn't a JSON error is not passed on" "$?:$out" "3:"

reset "$signed_in"
run suggest OmaFarm com io >/dev/null
check "suggest passes the name and each ending" \
  "$(grep -c "^domain suggest omafarm --punycode --limit 30 --tlds com --tlds io --env prod" "$work/calls")" 1

reset "$signed_in"
run suggest omafarm >/dev/null
check "suggest with no endings asks for any" "$(grep -c -- "--tlds" "$work/calls")" 0

for bad in 'oma.farm' '-oma' 'a b' '$(id)' ''; do
  reset "$signed_in"
  out=$(run suggest "$bad" com)
  check "suggest rejects name [$bad]" "$?:$(jq -r .error.code <<<"$out")" "12:BAD_DOMAIN"
done

for bad in 'co.uk' '--env' 'c' 'com;id' 'COM'; do
  reset "$signed_in"
  out=$(run suggest omafarm com "$bad")
  check "suggest rejects ending [$bad]" "$?:$(jq -r .error.code <<<"$out")" "13:BAD_TLD"
  check "nothing ran for ending [$bad]" "$(wc -l <"$work/calls")" 0
done

reset "$signed_in"
out=$(run suggest omafarm $(seq -f "t%g" 1 21 | tr -d 0-9 | sed 's/^/a/;s/$/bc/'))
check "suggest refuses more than 20 endings" "$?:$(jq -r .error.code <<<"$out")" "13:BAD_TLD"

reset "$signed_in"
head -c 5000000 /dev/zero | tr '\0' 'x' >"$work/answer"
check "output is capped at 4 MiB" "$(run domains | wc -c)" 4194304

reset "$signed_in"
head -c 5000000 /dev/zero | tr '\0' 'x' >"$work/answer"
echo 4 >"$work/exit"
touch "$work/to_stderr" "$work/measure"
mkdir -p "$work/tmp"
TMPDIR=$work/tmp run dns example.com >/dev/null 2>&1
check "stderr is capped at 64 KiB as it is captured" "$(cat "$work/err_size" 2>/dev/null)" 65536
check "the capture leaves nothing behind" "$(ls -A "$work/tmp")" ""

reset "$signed_in"
out=$(run delete example.com)
check "unknown commands are refused" "$?:$(jq -r .error.code <<<"$out")" "2:USAGE"
check "nothing ran for an unknown command" "$(wc -l <"$work/calls")" 0

check "the real xdg-open was never reached" "$([[ -e $work/opened ]] && echo opened || echo never)" never

PATH="/usr/bin:/bin" HOME="$work/empty-home"
out=$("$here/bin/godaddy" domains)
check "missing gddy is reported" "$?:$(jq -r .error.code <<<"$out")" "10:NO_GDDY"

echo
if ((failures > 0)); then
  echo "$failures failed"
  exit 1
fi
echo "all passed"
