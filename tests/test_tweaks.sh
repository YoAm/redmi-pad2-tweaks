#!/usr/bin/env bash
# Offline tests for redmi-pad2-tweaks.sh against a fake adb that keeps state in files.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SANDBOX="$(mktemp -d "${TEST_TMPDIR:-/var/tmp}/redmi-tweaks-test.XXXXXX")"
trap 'rm -rf "$SANDBOX"' EXIT
export STUB="$SANDBOX"
S="$ROOT/redmi-pad2-tweaks.sh"

# Fake adb. Packages in REFUSE (space-separated) answer uninstall with Failure [-1000], as
# com.xiaomi.scanner and com.miui.calculator did on the real tablet. Packages listed in ABSENT
# are not on the fake tablet.
cat >"$SANDBOX/adb" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$STUB/calls"
[ "$1" = get-state ] && { [ -f "$STUB/offline" ] && exit 1; echo device; exit 0; }
[ "$1" = shell ] || exit 1
# Real adb shell forwards stdin to the device, so it drains whatever the caller's stdin holds.
[ -t 0 ] || cat >/dev/null
cmd="$2"; set -- $cmd
st() { cat "$STUB/pkg.$1" 2>/dev/null || echo "enabled=0 installed=true"; }
absent() { case " ${ABSENT:-} " in *" $1 "*) return 0 ;; esac; return 1; }
case "$cmd" in
  "getprop ro.product.model") echo "${FAKE_MODEL:-2603ARP14G}" ;;
  "getprop ro.mi.os.version.incremental") echo OS3.STUB ;;
  "dumpsys package "*) absent "$3" && exit 0
    echo "User 0: installed=$(st "$3" | grep -o 'installed=[a-z]*' | cut -d= -f2) enabled=$(st "$3" | grep -o 'enabled=[0-9]' | cut -d= -f2)" ;;
  "pm uninstall -k --user 0 "*) case " ${REFUSE:-} " in *" $6 "*) echo "Failure [-1000]"; exit 0 ;; esac
    echo "enabled=0 installed=false" >"$STUB/pkg.$6"; echo Success ;;
  "pm disable-user --user 0 "*) echo "enabled=3 installed=true" >"$STUB/pkg.$5"; echo "new state: disabled-user" ;;
  "pm enable "*) echo "enabled=1 installed=true" >"$STUB/pkg.$3" ;;
  "cmd package install-existing "*) echo "enabled=0 installed=true" >"$STUB/pkg.$4" ;;
  "sm get-primary-storage-uuid") cat "$STUB/primary" 2>/dev/null || echo null ;;
  "pm move-primary-storage internal") echo null >"$STUB/primary"; echo Success ;;
  "sm list-volumes all") if [ "$(cat "$STUB/primary" 2>/dev/null || echo null)" != null ] || [ -f "$STUB/adopted" ]; then echo "private:179,2 mounted card-uuid"; fi; echo "emulated;0 mounted null" ;;
  "sm list-disks all") echo "disk:179,0" ;;
  "sm partition "*) echo "$3 $4" >>"$STUB/partitioned"; rm -f "$STUB/adopted" ;;
  "sm forget "*) echo "$3" >>"$STUB/forgotten" ;;
  "settings get global "*) cat "$STUB/set.$4" 2>/dev/null || echo null ;;
  "settings put global "*) echo "$5" >"$STUB/set.$4" ;;
  "settings delete global "*) rm -f "$STUB/set.$4" ;;
  *) echo "fake adb: unexpected: $cmd" >&2; exit 1 ;;
esac
STUB
chmod +x "$SANDBOX/adb"
A=(env "ADB=$SANDBOX/adb")

fails=0
reset() { rm -f "$SANDBOX"/pkg.* "$SANDBOX"/set.* "$SANDBOX"/calls "$SANDBOX"/offline "$SANDBOX"/primary "$SANDBOX"/adopted "$SANDBOX"/partitioned "$SANDBOX"/forgotten; touch "$SANDBOX/calls"; }
writes() { grep -c -E 'shell (pm (uninstall|disable|enable|move)|cmd package install|settings (put|delete)|sm (partition|forget))' "$SANDBOX/calls" || true; }
state() { cat "$SANDBOX/pkg.$1" 2>/dev/null || echo "enabled=0 installed=true"; }
check() {  # name want_exit want_text -- command...
  local name="$1" want="$2" text="$3"; shift 4
  local out code; out="$(timeout 60 "$@" 2>&1 </dev/null)"; code=$?
  if [ "$code" = "$want" ] && grep -qF -- "$text" <<<"$out"; then echo "PASS $name"
  else echo "FAIL $name (exit $code, want $want)"; echo "$out" | tail -5; fails=$((fails + 1)); fi
}
expect() { local name="$1"; shift; if "$@"; then echo "PASS $name"; else echo "FAIL $name"; fails=$((fails + 1)); fi; }

echo "# arguments"
reset
check "unknown argument is a usage error" 2 "unknown argument" -- "${A[@]}" "$S" --bogus
check "unknown group is a usage error" 2 "unknown group" -- "${A[@]}" "$S" --remove everything
check "the expert group needs --expert" 2 "also needs --expert" -- "${A[@]}" "$S" --remove expert
check "--sd-portable needs --confirm-erase" 2 "add --confirm-erase" -- "${A[@]}" "$S" --sd-portable disk:179,0
check "--sd-portable needs a disk id" 2 "needs a disk id" -- "${A[@]}" "$S" --sd-portable 'disk:1;reboot' --confirm-erase
check "--confirm-erase alone is a usage error" 2 "only makes sense" -- "${A[@]}" "$S" --confirm-erase
check "a private DNS value with shell characters is refused" 2 "needs a host name" -- "${A[@]}" "$S" --private-dns 'x;reboot'
expect "and none of those touched the tablet" test ! -s "$SANDBOX/calls"

echo "# refusals"
reset
check "the wrong model is refused" 1 "expected 2603ARP14G" -- "${A[@]}" FAKE_MODEL=M50T_EEA "$S" --remove ads
expect "and nothing was changed" test "$(writes)" = 0
reset; touch "$SANDBOX/offline"
check "no tablet on adb is reported" 1 "no single tablet on adb" -- "${A[@]}" "$S"

echo "# report only"
reset
check "without options it reports every group" 0 "Group expert:" -- "${A[@]}" "$S"
expect "and changes nothing" test "$(writes)" = 0
reset; echo card-uuid >"$SANDBOX/primary"
check "shared storage on an SD card is pointed out" 0 "an SD card set up as internal storage" -- "${A[@]}" "$S"

echo "# removal"
reset
check "--remove ads removes the ad and telemetry packages" 0 "com.miui.msa.global" -- "${A[@]}" "$S" --remove ads
expect "msa is removed for the user" grep -q installed=false "$SANDBOX/pkg.com.miui.msa.global"
expect "and so is every other package in the group, not just the first" test "$(grep -l installed=false "$SANDBOX"/pkg.* | wc -l)" = 9
expect "FM radio is in no group" bash -c "! grep -q 'com.miui.fm' '$S'"
reset
check "a refused removal falls back to disabling" 0 "com.xiaomi.scanner                           disabled" -- "${A[@]}" REFUSE=com.xiaomi.scanner "$S" --remove google-replaced
reset
check "the Xiaomi calculator is kept while Google Calculator is missing" 0 "com.miui.calculator is skipped" -- "${A[@]}" ABSENT=com.google.android.calculator "$S" --remove google-replaced
expect "and its state is untouched" test "$(state com.miui.calculator)" = "enabled=0 installed=true"
reset
check "absent packages are reported, not touched" 0 "com.mi.globalbrowser: not on this tablet" -- "${A[@]}" ABSENT=com.mi.globalbrowser "$S" --remove apps
reset
check "--remove expert --expert removes Gallery and the framework" 0 "com.xiaomi.xmsf" -- "${A[@]}" "$S" --remove expert --expert
expect "Gallery is removed" grep -q installed=false "$SANDBOX/pkg.com.miui.gallery"
expect "nothing on the never-touch list is in any group" bash -c "
  . <(sed -n '/^G_ADS=/,/^REMOVE=/p' '$S' | sed '\$d')
  for n in \"\${NEVER[@]}\"; do for p in \"\${G_ADS[@]}\" \"\${G_APPS[@]}\" \"\${G_ACCOUNT[@]}\" \"\${G_GOOGLE[@]}\" \"\${G_EXPERT[@]}\"; do [ \"\$n\" != \"\$p\" ] || exit 1; done; done"
expect "the never-touch list includes powerkeeper and the Security app" bash -c "grep -A3 '^NEVER=' '$S' | grep -q com.miui.powerkeeper && grep -A3 '^NEVER=' '$S' | grep -q com.miui.securitycenter"
reset
"${A[@]}" "$S" --remove account >/dev/null 2>&1
check "--undo brings a group back" 0 "com.xiaomi.account" -- "${A[@]}" "$S" --undo account
expect "the account app is installed again" grep -q installed=true "$SANDBOX/pkg.com.xiaomi.account"

echo "# storage"
reset; echo card-uuid >"$SANDBOX/primary"
check "erasing the card is refused while shared storage lives on it" 1 "run --storage-internal first" -- "${A[@]}" "$S" --sd-portable disk:179,0 --confirm-erase
expect "and the card was not erased" test ! -e "$SANDBOX/partitioned"
check "--storage-internal moves shared storage back" 0 "Success" -- "${A[@]}" "$S" --storage-internal
expect "shared storage is now internal" test "$(cat "$SANDBOX/primary")" = null
reset; touch "$SANDBOX/adopted"
check "an unknown disk is refused" 1 "is not a disk on this tablet" -- "${A[@]}" "$S" --sd-portable disk:179,64 --confirm-erase
check "--sd-portable erases the card and forgets the old setup" 0 "forgot the old internal-storage card card-uuid" -- "${A[@]}" "$S" --sd-portable disk:179,0 --confirm-erase
expect "the card was partitioned as public" grep -qx "disk:179,0 public" "$SANDBOX/partitioned"

echo "# settings"
reset
check "--animations off sets all three to 0" 0 "Animation scales to 0" -- "${A[@]}" "$S" --animations off
check "--private-dns sets hostname mode" 0 "Private DNS: hostname dns.adguard-dns.com" -- "${A[@]}" "$S" --private-dns dns.adguard-dns.com

echo "$fails failure(s)"
[ "$fails" -eq 0 ]
