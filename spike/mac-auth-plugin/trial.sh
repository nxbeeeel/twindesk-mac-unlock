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
# lock_try <label>: lock, then up to 4 times: wake, type a WRONG password (1), Return, watch. The user's real
# password is not known here, so any unlock below happened without one.
lock_try() {
  local i n s T0; T0=$(date '+%Y-%m-%d %H:%M:%S')
  if [ "$("$P" locked)" = UNLOCKED ]; then "$P" lock >/dev/null; for i in $(seq 40); do [ "$("$P" locked)" = LOCKED ] && break; sleep 0.25; done; fi
  s=$("$P" locked); say "$1: after lock call: $s, $("$P" keychain)"
  [ "$s" = LOCKED ] || { say "$1: RESULT could-not-see-a-lock"; return; }
  sleep 2; caffeinate -u -t 45 &
  for n in 1 2 3 4; do
    "$P" mouse; sleep 1.5
    [ "$("$P" locked)" = LOCKED ] || { say "$1: opened before any typing"; break; }
    echo 1 | "$P" type; sleep 1; limit 10 screencapture -x "shots/$1-$n.png" 2>/dev/null
    for i in $(seq 12); do s=$("$P" locked); [ "$s" = UNLOCKED ] && break 2; sleep 0.5; done
  done
  say "$1: RESULT $("$P" locked), try $n, $("$P" keychain)"
  sudo log show --start "$T0" --info --style compact --predicate '(process == "loginwindow" AND (eventMessage CONTAINS "Screensaver authorization" OR eventMessage CONTAINS "Calling Auth" OR eventMessage CONTAINS "returnPAMAuthResult" OR eventMessage CONTAINS "SecKeychainLogin returned")) OR subsystem == "org.twindesk.spike" OR eventMessage CONTAINS "running mechanism" OR eventMessage CONTAINS "Library Validation failed" OR eventMessage CONTAINS "filepath not found" OR (eventMessage CONTAINS "TwinDeskSpike" AND eventMessage CONTAINS[c] "error")' 2>/dev/null  > "$W/log"
  say "$1: VERDICT $("$P" locked), real attempts=$(grep -c "Calling Auth" "$W/log"), answered=$(grep -cE "Screensaver authorization (succeeded|failed)" "$W/log")"
  cat "$W/log" \
    | grep -v 'log run' | tail -n +2 | cut -c12-290 | head -24 | sed 's/^/    /'
}
put() { mkrule "$1" | sudo security authorizationdb write $RULE; sudo security authorizationdb write $RIGHT < "$W/new.plist"; }
say "2. plugin says yes"; lock_try YES
say "3. original rule (control: must stay locked)"; sudo security authorizationdb write $RIGHT < "$W/saved.plist"; lock_try CONTROL
say "4. plugin says no"; put "$NAME:deny"; lock_try NO
say "5. plugin missing"; sudo rm -rf "$DEST"; put "$NAME:allow"; lock_try MISSING
say "6. plugin file damaged"; sudo cp -R "$B" "$DEST"; sudo chown -R root:wheel "$DEST"
sudo dd if=/dev/zero of="$DEST/Contents/MacOS/$NAME" bs=1024 count=8 conv=notrunc 2>/dev/null; put "$NAME:allow"; lock_try DAMAGED
