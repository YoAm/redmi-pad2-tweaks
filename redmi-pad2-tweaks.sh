#!/usr/bin/env bash
# Reversible debloat and storage fixes for the Redmi Pad 2 9.7" 4G (model 2603ARP14G, HyperOS 3)
# over adb. Nothing needs root.
#
# Without options the script only reports and changes nothing. Every change is opt-in and is
# undone with --undo GROUP (or the command it prints).
#
# Usage:
#   redmi-pad2-tweaks.sh [--remove GROUP]... [--undo GROUP]... [--expert]
#                        [--storage-internal] [--sd-portable DISK --confirm-erase]
#                        [--private-dns HOST|off] [--animations off|default]
#     --remove GROUP   remove a package group for the current user (see the groups below)
#     --undo GROUP     bring a group back
#     --expert         also allow the "expert" group, whose removal breaks things you may need
#     --storage-internal  move shared storage from an SD card set up as internal storage back
#                      to the tablet's own memory (copies the files; deletes nothing)
#     --sd-portable DISK  ERASE the SD card DISK (e.g. disk:179,0) and make it a normal removable
#                      card. Needs --confirm-erase, and shared storage must already be internal.
#     --private-dns HOST  Private DNS (DNS over TLS), e.g. dns.adguard-dns.com; "off" = automatic
#     --animations off|default  animation scales 0, or back to 1
# Groups: ads, apps, account, google-replaced, expert (run without options to see their packages)
# Environment: ADB=/path/to/adb (default: adb on PATH), ANDROID_SERIAL to pick a device,
#   DEVICE_MODEL (default: 2603ARP14G)
# Exit codes: 0 ok, 1 error, 2 usage
set -euo pipefail

ADB="${ADB:-$(command -v adb || true)}"
DEVICE_MODEL="${DEVICE_MODEL:-2603ARP14G}"

# Ads, telemetry and partner installers.
G_ADS=(com.miui.analytics com.miui.daemon com.miui.misightservice com.miui.msa.global com.miui.bugreport
  com.miui.miservice com.google.android.feedback android.autoinstalls.config.Xiaomi.model
  com.android.providers.partnerbookmarks)
# Apps many owners do not use. FM radio is deliberately not here.
G_APPS=(com.mi.globalbrowser com.miui.player com.miui.videoplayer com.miui.cleaner com.miui.cloudservice
  com.miui.cloudbackup com.miui.micloudsync com.google.android.apps.youtube.music com.google.android.videos
  com.google.android.apps.tachyon com.google.android.apps.docs com.google.android.apps.subscriptions.red
  com.google.ambient.streaming)
# Xiaomi account pieces that are safe without a signed-in Xiaomi account.
G_ACCOUNT=(com.xiaomi.account com.xiaomi.xmsfkeeper com.xiaomi.mi_connect_service)
# Xiaomi apps with an official Google replacement (install the replacement first).
G_GOOGLE=(com.mi.android.globalFileexplorer com.miui.mediaeditor com.miui.extraphoto com.miui.phrase
  com.xiaomi.scanner com.miui.qr com.xiaomi.aiasst.vision com.miui.calculator)
# Removal breaks something: Gallery (screenshot preview), xmsf (Xiaomi apps, Xiaomi clock alarms),
# finddevice (factory reset from Settings), micloud.sdk (rated unsafe by UAD-NG; was fine here).
G_EXPERT=(com.miui.gallery com.xiaomi.xmsf com.xiaomi.finddevice com.xiaomi.micloud.sdk)
# Never touched, whatever is asked: boot loops, lost settings pages, no updates, no launcher.
NEVER=(com.miui.powerkeeper com.miui.securitycenter com.miui.securitycore com.miui.securityadd
  com.android.updater com.xiaomi.discover com.miui.home com.xiaomi.joyose com.miui.system com.miui.rom
  com.xiaomi.misettings com.lbe.security.miui com.google.android.gms com.android.vending
  com.google.android.gsf com.google.android.webview com.android.systemui)

REMOVE=() UNDO=() EXPERT=0 STORAGE=0 SDDISK="" ERASE=0 DNS="" ANIM=""
usage() { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; }
need_value() { [ $# -ge 2 ] && [ -n "$2" ] || { echo "$1 needs a value" >&2; exit 2; }; }
group_ok() { case "$1" in ads|apps|account|google-replaced|expert) return 0 ;; esac; return 1; }
while [ $# -gt 0 ]; do
  case "$1" in
    --remove) need_value "$@"; group_ok "$2" || { echo "unknown group: $2" >&2; exit 2; }; REMOVE+=("$2"); shift 2 ;;
    --undo) need_value "$@"; group_ok "$2" || { echo "unknown group: $2" >&2; exit 2; }; UNDO+=("$2"); shift 2 ;;
    --expert) EXPERT=1; shift ;;
    --storage-internal) STORAGE=1; shift ;;
    --sd-portable) need_value "$@"; SDDISK="$2"; shift 2 ;;
    --confirm-erase) ERASE=1; shift ;;
    --private-dns) need_value "$@"; DNS="$2"; shift 2 ;;
    --animations) need_value "$@"; ANIM="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
for g in "${REMOVE[@]}"; do
  [ "$g" != expert ] || [ "$EXPERT" -eq 1 ] || { echo "--remove expert also needs --expert (read the README first)" >&2; exit 2; }
done
case "$ANIM" in ''|off|default) ;; *) echo "--animations takes off or default" >&2; exit 2 ;; esac
host_re='^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$'
if [ -n "$DNS" ] && [ "$DNS" != off ] && ! [[ "$DNS" =~ $host_re ]]; then
  echo "--private-dns needs a host name such as dns.adguard-dns.com, or off" >&2; exit 2
fi
disk_re='^disk:[0-9]+,[0-9]+$'
if [ -n "$SDDISK" ]; then
  [[ "$SDDISK" =~ $disk_re ]] || { echo "--sd-portable needs a disk id such as disk:179,0" >&2; exit 2; }
  [ "$ERASE" -eq 1 ] || { echo "--sd-portable erases the card; add --confirm-erase if you mean it" >&2; exit 2; }
fi
[ "$ERASE" -eq 0 ] || [ -n "$SDDISK" ] || { echo "--confirm-erase only makes sense with --sd-portable" >&2; exit 2; }

die() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }
[ -n "$ADB" ] && [ -f "$ADB" ] && [ -x "$ADB" ] || die "adb not found; install platform-tools or set ADB=/path/to/adb"
[ "$("$ADB" get-state 2>/dev/null || true)" = device ] ||
  die "no single tablet on adb (USB debugging or wireless debugging on, this computer authorised? several devices: set ANDROID_SERIAL)"
# </dev/null: adb shell reads stdin, and inside a `while read` loop it would swallow the list.
sh_() { "$ADB" shell "$1" </dev/null 2>/dev/null | tr -d '\r'; }
model="$(sh_ 'getprop ro.product.model')"
[ "$model" = "$DEVICE_MODEL" ] || die "the device on adb is '${model:-unknown}', expected $DEVICE_MODEL. Nothing was changed"

members() {
  case "$1" in
    ads) printf '%s\n' "${G_ADS[@]}" ;; apps) printf '%s\n' "${G_APPS[@]}" ;; account) printf '%s\n' "${G_ACCOUNT[@]}" ;;
    google-replaced) printf '%s\n' "${G_GOOGLE[@]}" ;; expert) printf '%s\n' "${G_EXPERT[@]}" ;;
  esac
}
never() { local n; for n in "${NEVER[@]}"; do [ "$n" = "$1" ] && return 0; done; return 1; }
pkg_state() {  # package -> removed | disabled | enabled | absent
  local out; out="$(sh_ "dumpsys package $1" | grep -m2 -o -E 'installed=(true|false)|enabled=[0-9]' | tr '\n' ' ')"
  case "$out" in
    *installed=false*) echo removed ;;
    *enabled=2*|*enabled=3*) echo disabled ;;
    *installed=true*) echo enabled ;;
    *) echo absent ;;
  esac
}
primary() { sh_ 'sm get-primary-storage-uuid'; }

report() {
  echo "Tablet: $model, $(sh_ 'getprop ro.mi.os.version.incremental')"
  local g p
  for g in ads apps account google-replaced expert; do
    echo "Group $g:"
    while read -r p; do printf '  %-44s %s\n' "$p" "$(pkg_state "$p")"; done < <(members "$g")
  done
  echo "Shared storage on: $([ "$(primary)" = null ] && echo "internal memory" || echo "an SD card set up as internal storage ($(primary))")"
  echo "Volumes: $(sh_ 'sm list-volumes all' | tr '\n' ';')"
  echo "Disks: $(sh_ 'sm list-disks all' | tr '\n' ' ')"
  echo "Private DNS: $(sh_ 'settings get global private_dns_mode') $(sh_ 'settings get global private_dns_specifier')"
  echo "Animations: $(sh_ 'settings get global window_animation_scale') $(sh_ 'settings get global transition_animation_scale') $(sh_ 'settings get global animator_duration_scale')"
}

changed=0
for g in "${REMOVE[@]}"; do
  echo "==> Removing group $g"
  if [ "$g" = google-replaced ] && [ "$(pkg_state com.google.android.calculator)" = absent ]; then
    echo "  note: Google Calculator is not installed; com.miui.calculator is skipped"
  fi
  while read -r p; do
    never "$p" && { echo "  $p: on the never-touch list, skipped"; continue; }
    [ "$p" = com.miui.calculator ] && [ "$(pkg_state com.google.android.calculator)" = absent ] && continue
    [ "$(pkg_state "$p")" = absent ] && { echo "  $p: not on this tablet"; continue; }
    r="$(sh_ "pm uninstall -k --user 0 $p")"
    # Some system apps refuse removal (Failure [-1000]); disabling has the same effect.
    [ "$r" = Success ] || sh_ "pm disable-user --user 0 $p" >/dev/null || true
    echo "  $p: $(pkg_state "$p")"
  done < <(members "$g")
  changed=1
done
for g in "${UNDO[@]}"; do
  echo "==> Restoring group $g"
  while read -r p; do
    sh_ "cmd package install-existing $p" >/dev/null || true
    sh_ "pm enable $p" >/dev/null || true
    echo "  $p: $(pkg_state "$p")"
  done < <(members "$g")
  changed=1
done
if [ "$STORAGE" -eq 1 ]; then
  if [ "$(primary)" = null ]; then echo "==> Shared storage is already on internal memory"
  else
    echo "==> Moving shared storage to internal memory (copies the files; can take minutes)"
    r="$(sh_ 'pm move-primary-storage internal')"; echo "  $r"
    [ "$r" = Success ] || die "the move did not succeed; nothing else was changed"
  fi
  changed=1
fi
if [ -n "$SDDISK" ]; then
  [ "$(primary)" = null ] || die "shared storage still lives on the SD card; run --storage-internal first. Nothing was erased"
  sh_ 'sm list-disks all' | grep -qx "$SDDISK" || die "$SDDISK is not a disk on this tablet (see the report). Nothing was erased"
  old="$(sh_ 'sm list-volumes all' | awk '/^private:/ && $3 != "null" {print $3}')"
  echo "==> Erasing $SDDISK as a normal removable card"
  sh_ "sm partition $SDDISK public" >/dev/null
  for u in $old; do sh_ "sm forget $u" >/dev/null || true; echo "  forgot the old internal-storage card $u"; done
  changed=1
fi
if [ -n "$ANIM" ]; then
  v=0; [ "$ANIM" = off ] || v=1
  echo "==> Animation scales to $v"
  for k in window_animation_scale transition_animation_scale animator_duration_scale; do sh_ "settings put global $k $v" >/dev/null; done
  changed=1
fi
if [ -n "$DNS" ]; then
  if [ "$DNS" = off ]; then
    echo "==> Private DNS back to automatic"
    sh_ 'settings put global private_dns_mode opportunistic' >/dev/null; sh_ 'settings delete global private_dns_specifier' >/dev/null
  else
    echo "==> Private DNS to $DNS"
    sh_ 'settings put global private_dns_mode hostname' >/dev/null; sh_ "settings put global private_dns_specifier $DNS" >/dev/null
  fi
  changed=1
fi

echo; report
if [ "$changed" -eq 1 ] && { [ ${#REMOVE[@]} -gt 0 ] || [ ${#UNDO[@]} -gt 0 ]; }; then
  echo
  echo "Wait 30 seconds before restarting: Android saves app state after a short delay."
  echo "Processes of removed apps keep running until the next restart."
fi
