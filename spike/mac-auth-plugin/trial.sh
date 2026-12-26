#!/bin/bash
# TwinDesk — Copyright (C) 2026 inukaasith. GPL-3.0, see LICENSE.
# THROWAWAY TRIAL: installs the test plugin, tests it, removes it. trial.sh self-signed|ad-hoc
# It opens the lock screen for ANYONE while installed, so it only runs on GitHub's own machines.
set -u
[ "${GITHUB_ACTIONS:-}" = true ] && [ "${RUNNER_ENVIRONMENT:-}" = github-hosted ] && [ "$(id -un)" = runner ] \
  || { echo "Refusing: only for GitHub-hosted runners." >&2; exit 3; }
cd "$(dirname "$0")"
SIGNING=$1; RIGHT=system.login.screensaver; RULE=org.twindesk.spike; NAME=TwinDeskSpike
DEST=/Library/Security/SecurityAgentPlugins/$NAME.bundle
W=$(mktemp -d); START=$(date '+%Y-%m-%d %H:%M:%S')
say() { echo "[$(date +%T)] $*"; }
limit() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }

echo "## $(sw_vers -productVersion) ($(sw_vers -buildVersion)) $(uname -m), signing: $SIGNING"
csrutil status

# --- build and sign
B=$W/$NAME.bundle; mkdir -p "$B/Contents/MacOS"
cat > "$B/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$NAME</string><key>CFBundleIdentifier</key><string>org.twindesk.spike</string>
<key>CFBundleName</key><string>$NAME</string><key>CFBundlePackageType</key><string>BNDL</string>
<key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1</string></dict></plist>
P
clang -fobjc-arc -bundle -fvisibility=hidden -framework Foundation -framework Security plugin.m -o "$B/Contents/MacOS/$NAME" || exit 1
clang -fobjc-arc -framework Foundation -framework CoreGraphics -framework Security probe.m -o "$W/probe" 2>/dev/null || exit 1
P=$W/probe
if [ "$SIGNING" = self-signed ]; then
  # The project's own certificate script and codesign options (mac/build-app.sh), so this is TwinDesk's signing.
  KC=$(../../mac/scripts/signing-identity.sh) || exit 1
  security list-keychains -d user -s "$KC" $(security list-keychains -d user | tr -d '"')
  codesign --force --keychain "$KC" --sign "TwinDesk Self-Signed" "$B" || exit 1
else codesign --force --sign - "$B" || exit 1; fi
codesign -dvv "$B" 2>&1 | grep -E 'Signature|Authority|TeamId|flags'

# --- save the rule, and put it back however this ends
security authorizationdb read $RIGHT > "$W/saved.plist" 2>/dev/null && [ -s "$W/saved.plist" ] || { echo "cannot read $RIGHT"; exit 1; }
echo "rule before: $(plutil -extract rule json -o - "$W/saved.plist")"
restore() {
  sudo security authorizationdb write $RIGHT < "$W/saved.plist" 2>&1
  security authorizationdb read $RIGHT > "$W/after.plist" 2>/dev/null
  python3 rule.py same "$W/saved.plist" "$W/after.plist"
  sudo security authorizationdb remove $RULE >/dev/null 2>&1; sudo security authorizationdb remove $RULE.privileged >/dev/null 2>&1
  sudo rm -rf "$DEST"; [ -e "$DEST" ] && echo "PLUGIN STILL THERE" || echo "plugin removed"
}
trap restore EXIT
trap 'exit 1' INT TERM HUP

# --- install
sudo mkdir -p "$(dirname "$DEST")" && sudo cp -R "$B" "$DEST" && sudo chown -R root:wheel "$DEST" && sudo chmod -R go-w "$DEST" || exit 1
mkrule() { cat <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>class</key><string>evaluate-mechanisms</string>
<key>mechanisms</key><array><string>$1</string></array><key>shared</key><true/><key>tries</key><integer>1</integer></dict></plist>
P
}
mkrule "$NAME:allow" | sudo security authorizationdb write $RULE || exit 1
mkrule "$NAME:allow,privileged" | sudo security authorizationdb write $RULE.privileged || exit 1

say "1. direct load tests (no lock screen involved)"
limit 25 "$P" authorize $RULE || say "direct test did not allow (exit $?)"
limit 25 "$P" authorize $RULE.privileged || say "privileged test did not allow (exit $?)"

python3 rule.py add "$W/saved.plist" "$W/new.plist" $RULE || exit 1
sudo security authorizationdb write $RIGHT < "$W/new.plist" || exit 1
echo "rule during: $(security authorizationdb read $RIGHT 2>/dev/null | plutil -extract rule json -o - -)"


# The whole rule, asked directly by a program (screen not locked).
limit 25 "$P" authorize $RIGHT || say "direct $RIGHT did not allow (exit $?)"

mkdir -p shots
# lock_try <label> <digits>: lock, wake, type the digits and Return, watch for 25 s.
lock_try() {
  local i s; say "$1: before: $("$P" locked), $("$P" keychain)"
  if [ "$("$P" locked)" = UNLOCKED ]; then "$P" lock >/dev/null; for i in $(seq 40); do [ "$("$P" locked)" = LOCKED ] && break; sleep 0.25; done; fi
  s=$("$P" locked); say "$1: after lock call: $s, $("$P" keychain)"
  [ "$s" = LOCKED ] || { say "$1: RESULT could-not-see-a-lock"; return; }
  sleep 3; caffeinate -u -t 40 & sleep 2; "$P" key; sleep 2
  [ "$("$P" locked)" = LOCKED ] || { say "$1: RESULT UNLOCKED on wake alone"; return; }
  say "$1: typing and pressing Return"; printf '%s\n' "$2" | "$P" type
  sleep 1; limit 10 screencapture -x "shots/$1.png" 2>/dev/null
  for i in $(seq 48); do s=$("$P" locked); [ "$s" = UNLOCKED ] && break; sleep 0.5; done
  say "$1: RESULT $s after about $((i / 2 + 1)) s, $("$P" keychain)"
  sleep 2; say "$1: 2 s later: $("$P" locked), $("$P" keychain)"
}
WRONG=1
say "2. plugin entry, wrong password"; lock_try PLUGIN-WRONG $WRONG
say "3. original rule back, wrong password (control: must stay locked)"; restore; lock_try CONTROL-WRONG $WRONG
# Throwaway machine: give its user a random password that is never printed, to prove typed input arrives.
PASS=$(jot -s '' -r 12 0 9); echo "::add-mask::$PASS"
sudo dscl . -passwd /Users/runner "$PASS" && say "test user got a random password"
say "4. original rule, right password (control: should open)"; lock_try CONTROL-RIGHT "$PASS"
say "5. entry whose plugin is missing, right password (does the normal way still work?)"
mkrule "TwinDeskMissing:allow" | sudo security authorizationdb write $RULE
sudo security authorizationdb write $RIGHT < "$W/new.plist"; lock_try BROKEN-RIGHT "$PASS"

say "6. system log"
sudo log show --start "$START" --info --debug --style compact --predicate \
 'subsystem == "org.twindesk.spike" OR eventMessage CONTAINS "TwinDeskSpike:" OR eventMessage CONTAINS "TwinDeskMissing" OR eventMessage CONTAINS "Library Validation failed" OR (process == "authd" AND eventMessage CONTAINS "system.login.screensaver" AND NOT eventMessage CONTAINS "config.") OR (process == "loginwindow" AND (eventMessage CONTAINS[c] "unlock" OR eventMessage CONTAINS[c] "authorization" OR eventMessage CONTAINS[c] "authentic"))' \
 2>/dev/null | cut -c12-300 > shots/system.log; wc -l shots/system.log
grep -vE 'log run noninter' shots/system.log | grep -E 'SPIKE|Library Val|Missing|system.login.screensaver|running mechanism' | head -60
