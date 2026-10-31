#!/usr/bin/env bash
# Health check for the BRPLABS apps (H-040 stopgap for B-011).
#
# After 2 failures in a row it emails once ("down"), and once more when the app
# answers again ("recovered"). State lives in state.json, committed only when it
# changes. It reports a heartbeat to the Chief of Staff so a dead monitor shows
# up in the brief. Not a dependency of any app.
set -uo pipefail

STATE=state.json
[ -f "$STATE" ] || echo '{}' > "$STATE"
before=$(cat "$STATE")
FAILS_NEEDED="${FAILS_NEEDED:-2}"
results='[]'

send_mail() { # subject, body
  jq -n --arg from "$RESEND_FROM_EMAIL" --arg to "$CEO_EMAIL" --arg s "$1" --arg t "$2" \
    '{from:$from,to:[$to],subject:$s,text:$t}' |
    curl -sS -m 30 -o /dev/null -w 'mail:%{http_code}\n' -X POST https://api.resend.com/emails \
      -H "Authorization: Bearer $RESEND_API_KEY" -H 'Content-Type: application/json' --data @-
}

while IFS='=' read -r name url; do
  [[ -z "$name" || "$name" == \#* ]] && continue
  code=$(curl -s -o /dev/null -m 20 -w '%{http_code}' "$url" || true)
  [ -z "$code" ] && code=000
  fails=$(jq -r --arg n "$name" '.[$n].fails // 0' "$STATE")
  down=$(jq -r --arg n "$name" '.[$n].down // false' "$STATE")
  now=$(date -u +%FT%TZ)
  if [ "$code" = "200" ]; then
    if [ "$down" = "true" ]; then
      send_mail "BRPLABS: $name is back up" "$name answered $url with 200 at $now. It had been marked down since $(jq -r --arg n "$name" '.[$n].since' "$STATE")."
    fi
    jq --arg n "$name" 'del(.[$n])' "$STATE" > s.tmp && mv s.tmp "$STATE"
  else
    fails=$((fails + 1))
    since=$(jq -r --arg n "$name" '.[$n].since // empty' "$STATE"); since=${since:-$now}
    if [ "$fails" -ge "$FAILS_NEEDED" ] && [ "$down" != "true" ]; then
      send_mail "BRPLABS: $name is DOWN" "$name did not answer $url properly $fails checks in a row (last answer: $code) at $now. See Docs/Runbooks/Outage_Guide.md: ./scripts/outage.sh check, then restart."
      down=true
    fi
    jq --arg n "$name" --argjson f "$fails" --argjson d "$down" --arg s "$since" '.[$n]={fails:$f,down:$d,since:$s}' "$STATE" > s.tmp && mv s.tmp "$STATE"
  fi
  results=$(jq -c --arg n "$name" --arg c "$code" '. + [{name:$n,code:$c}]' <<<"$results")
  echo "$name $code"
done < "${TARGETS:-targets.txt}"

# Heartbeat to the Chief of Staff: proves this monitor is running.
if [ -n "${COS_URL:-}" ] && [ -n "${MONITOR_SECRET:-}" ]; then
  jq -n --argjson r "$results" '{results:$r}' |
    curl -sS -m 20 -o /dev/null -w 'heartbeat:%{http_code}\n' -X POST "$COS_URL/api/monitor/heartbeat" \
      -H "Authorization: Bearer $MONITOR_SECRET" -H 'Content-Type: application/json' --data @- || true
fi

[ "$(cat "$STATE")" != "$before" ] && echo "state-changed" > .changed || true
exit 0
