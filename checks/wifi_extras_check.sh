#!/bin/bash
# Host check of the Wi-Fi driver patch (Toolbox/scripts/wifi_driver_patch.sh), its emergency
# restore through the btstack wrapper, and the 5 GHz probe (Toolbox/scripts/wifi_5ghz.sh)
# against a fake uaputl, in testing mode on a fake unit under /tmp. Run by run_checks.sh.
set -u
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
D="$PROJECT_DIR/Toolbox/scripts/wifi_driver_patch.sh"
F="$PROJECT_DIR/Toolbox/scripts/wifi_5ghz.sh"
B="$PROJECT_DIR/Toolbox/carplay_alt_screen/wireless/btstack.wrapper.sh"
SH="${WIFI_CHECK_SHELL:-sh}"
ROOT=$(mktemp -d /tmp/mmi-wifi.XXXXXX)
trap 'chmod -R u+w "$ROOT" 2>/dev/null; rm -rf "$ROOT"' EXIT
VOL="$ROOT/sd"
export ALTSCREEN_CHAIN_TESTING=1 ALTSCREEN_CHAIN_ROOT="$ROOT" ALTSCREEN_CHAIN_VOLUME="$VOL"
fails=0
fail() { echo "FAIL: $*"; fails=$((fails + 1)); }
run() {   # run <expected rc> <expected output line> <script> <args...>
    local want_rc=$1 want=$2; shift 2
    out=$("$SH" "$@" 2>&1); rc=$?
    if [ "$rc" != "$want_rc" ] || ! printf '%s\n' "$out" | grep -Fq -- "$want"; then
        fail "${*##*/} -> rc=$rc (want $want_rc), missing '$want'"; printf '%s\n' "$out" | sed 's/^/    /'
    fi
}
sumof() { cksum < "$1" | awk '{print $1" "$2}'; }
unit_state() { (cd "$ROOT" && find . -path ./sd -prune -o -path ./tmp -prune -o -path ./fs -prune -o -type f -print | LC_ALL=C sort |
                while read -r f; do printf '%s %s\n' "$(cksum < "$f" | awk '{print $1"-"$2}')" "$f"; done); }

# ---------------------------------------------------------------- driver patch
DLL="$ROOT/mnt/app/armle/lib/dll"; A="$ROOT/mnt/app/eso/bin/apps"
mkdir -p "$DLL" "$ROOT/sbin" "$A/stock" "$ROOT/mnt/ota" "$ROOT/tmp" "$VOL/Toolbox/carplay_alt_screen/wifi_driver"
printf '\177ELF stock mrvl driver\n' > "$DLL/devnp-mrvl_wlan-sdiorm.so"
printf '\177ELF io-pkt\n' > "$ROOT/sbin/io-pkt-v6-hc"
printf '\177ELF patched mrvl driver\n' > "$VOL/Toolbox/carplay_alt_screen/wifi_driver/devnp-mrvl_wlan-sdiorm.so"
export WIFIDRV_TEST_STOCK="$(sumof "$DLL/devnp-mrvl_wlan-sdiorm.so")" \
       WIFIDRV_TEST_PATCHED="$(sumof "$VOL/Toolbox/carplay_alt_screen/wifi_driver/devnp-mrvl_wlan-sdiorm.so")" \
       WIFIDRV_TEST_IOPKT="$(sumof "$ROOT/sbin/io-pkt-v6-hc")"

# without wireless CarPlay (no emergency path): refused
run 1 "WIFIDRV_INSTALL=REFUSED reason=no_wireless" "$D" install
cp "$B" "$A/btstack"; printf '\177ELF stock btstack\n' > "$A/stock/btstack"
ORIGINAL=$(unit_state)
# other io-pkt: refused, unchanged
WIFIDRV_TEST_IOPKT="1 2" run 1 "reason=iopkt_unknown" "$D" install
[ "$(unit_state)" = "$ORIGINAL" ] || fail "refused driver install changed the unit"
run 0 "Wi-Fi driver: stock" "$D" status

run 0 "WIFIDRV_INSTALL=DONE" "$D" install
[ "$(sumof "$DLL/devnp-mrvl_wlan-sdiorm.so")" = "$WIFIDRV_TEST_PATCHED" ] || fail "driver not patched"
[ "$(sumof "$DLL/stock/devnp-mrvl_wlan-sdiorm.so")" = "$WIFIDRV_TEST_STOCK" ] || fail "stock copy next to the driver missing"
[ "$(sumof "$ROOT/mnt/ota/mmi-wifidrv/stock/devnp-mrvl_wlan-sdiorm.so")" = "$WIFIDRV_TEST_STOCK" ] || fail "stock copy on /mnt/ota missing"
run 0 "Wi-Fi driver: patched" "$D" status
run 0 "WIFIDRV_INSTALL=DONE" "$D" install          # again: no harm
run 0 "WIFIDRV_RESTORE=DONE" "$D" restore
[ "$(unit_state)" = "$ORIGINAL" ] || { fail "restore did not give back the original files"; diff <(echo "$ORIGINAL") <(unit_state) | sed 's/^/    /'; }
run 0 "WIFIDRV_RESTORE=NOT_PATCHED" "$D" restore

# emergency restore from the SD trigger, through the btstack wrapper
run 0 "WIFIDRV_INSTALL=DONE" "$D" install
mkdir -p "$ROOT/fs/sda0"; : > "$ROOT/fs/sda0/MMI-Cockpit-Carplay-WIFIDRV-OFF"
rm -f "$ROOT/tmp/mmi_wireless_boot_once"
BTSTACK_WRAPPER_DRYRUN=1 BTSTACK_WRAPPER_FOREGROUND=1 BTSTACK_WRAPPER_WAIT=2 "$SH" "$A/btstack" > /dev/null 2>&1
[ -f "$ROOT/fs/sda0/MMI-Cockpit-Carplay-WIFIDRV-OFF.done" ] || fail "driver trigger not renamed"
grep -q 'WIFIDRV_RESTORE=DONE' "$ROOT/fs/sda0/MMI-Cockpit-Carplay-WIFIDRV-OFF.log" 2>/dev/null || fail "emergency driver restore failed"
[ "$(unit_state)" = "$ORIGINAL" ] || { fail "emergency restore did not give back the original files"; diff <(echo "$ORIGINAL") <(unit_state) | sed 's/^/    /'; }

# ---------------------------------------------------------------- 5 GHz probe
U="$ROOT/uaputl"; S="$ROOT/uap_state"
cat > "$U" <<'FAKE'
#!/bin/sh
# fake uaputl: channel in $S/ch, BSS in $S/bss; refuses channels listed in $S/refuse.
# Like the car (2026-11-30): plain sys_cfg_channel with a 5 GHz channel never returns.
S=${FAKE_UAP_STATE:?}
case "${2:-}" in --help) echo "Usage: $1 ..."; exit 0 ;; esac
case "${1:-}" in
    sys_config) echo "AP settings:"; echo "SSID = Audi_MMI_0390"; echo "WPA passphrase = 0123456789abcdef"
                echo "Channel = $(cat "$S/ch")"; b=2.4GHz; [ "$(cat "$S/ch")" -gt 14 ] && b=5GHz; echo "Band = $b"
                echo "BSS status = $(cat "$S/bss")" ;;
    bss_stop) echo stopped > "$S/bss" ;;
    bss_start) # 5 GHz starts only when $S/need is met (none / d11off / chanlist / never)
               if [ "$(cat "$S/ch")" -gt 14 ]; then
                   case "$(cat "$S/need" 2>/dev/null)" in
                       never) sleep 30; exit 1 ;;
                       d11off) [ "$(cat "$S/d11")" = 0 ] || { sleep 30; exit 1; } ;;
                       chanlist) grep -q '36.1' "$S/list" 2>/dev/null || { sleep 30; exit 1; } ;;
                   esac
               fi
               echo started > "$S/bss" ;;
    sys_cfg_80211d) [ "${2:-}" = state ] && { echo "$3" > "$S/d11"; exit 0; }; echo "State = $(cat "$S/d11")" ;;
    sys_cfg_scan_channels) [ $# -lt 2 ] && { sleep 30; exit 1; }; shift; echo "$*" > "$S/list" ;;
    sys_cfg_channel) [ $# -lt 2 ] && { echo "Channel = $(cat "$S/ch")"; exit 0; }
                     [ "$2" -gt 14 ] && { sleep 30; exit 1; }
                     echo "$2" > "$S/ch" ;;
    sys_cfg_channel_ext) [ $# -lt 2 ] && { echo "Channel = $(cat "$S/ch")"; exit 0; }
                     grep -qx "$2" "$S/refuse" 2>/dev/null && { echo "ERR: channel not allowed"; exit 1; }
                     [ "$3" = 1 ] || { echo "ERR: band"; exit 1; }
                     echo "$2" > "$S/ch" ;;
    *) echo "uaputl: $*" ;;
esac
FAKE
chmod 755 "$U"; mkdir -p "$S"; echo 11 > "$S/ch"; echo started > "$S/bss"; : > "$S/refuse"; echo 1 > "$S/d11"; echo none > "$S/need"
export WIFI5_UAPUTL="$U" FAKE_UAP_STATE="$S" WIFI5_TIMEOUT=2
printf 'Audi_MMI_x  chan 11  -40\nHomeNet  chan 6  -70\nOffice5G  channel 44  -80\n' > "$ROOT/scan.txt"
WIFI5_TEST_SCAN="$ROOT/scan.txt" run 0 "WIFI5_CHECK=DONE channel=11 band=2.4GHz scan_24=2 scan_5=1" "$F" check
R=$(ls "$VOL"/MMI-Cockpit-Carplay/logs/wireless/wifi5_check_*.txt | head -1)
grep -q 'passphrase = (masked)' "$R" || fail "5 GHz check report does not mask the passphrase"
! grep -q '0123456789abcdef' "$R" || fail "5 GHz check report leaks the passphrase"
[ "$(cat "$S/ch")" = 11 ] || fail "check changed the channel"

run 0 "WIFI5_TRY=DONE channel=36 band=5GHz step=d11off" "$F" try
[ "$(cat "$S/ch")" = 36 ] && [ "$(cat "$S/bss")" = started ] || fail "try did not leave the AP on 36"
run 0 "WIFI5_BACK=DONE channel=11" "$F" back
[ "$(cat "$S/ch")" = 11 ] || fail "back did not restore channel 11"

echo 36 > "$S/refuse"
run 1 "Channel 11 is back." "$F" try
[ "$(cat "$S/ch")" = 11 ] && [ "$(cat "$S/bss")" = started ] || fail "refused try did not put channel 11 back"
WIFI5_CHANNEL=52 run 2 "WIFI5_CHANNEL must be" "$F" try
# the stepped experiment: only the channel list lets 5 GHz start
: > "$S/refuse"; rm -f "$S/list"; echo chanlist > "$S/need"
run 0 "WIFI5_TRY=DONE channel=36 band=5GHz step=chanlist" "$F" try
run 0 "WIFI5_BACK=DONE channel=11" "$F" back
[ "$(cat "$S/d11")" = 1 ] || fail "back did not switch 802.11d on again"
# nothing helps: AP back on 11, 802.11d on again
echo never > "$S/need"
run 1 "Channel 11 is back." "$F" try
[ "$(cat "$S/ch")" = 11 ] && [ "$(cat "$S/bss")" = started ] && [ "$(cat "$S/d11")" = 1 ] || fail "failed experiment did not restore channel 11 / 802.11d"
echo none > "$S/need"
# the watchdog: a uaputl call that never returns is killed, the AP comes back on 11
mv "$U" "$U.real"; printf '#!/bin/sh\ncase "$1" in sys_cfg_channel_ext) sleep 30 ;; *) exec "%s.real" "$@" ;; esac\n' "$U" > "$U"; chmod 755 "$U"
start=$(date +%s)
run 1 "Channel 11 is back." "$F" try
# three steps and the way back, each hanging call killed after WIFI5_TIMEOUT (2 s here)
[ $(( $(date +%s) - start )) -lt 90 ] || fail "watchdog did not stop the hanging uaputl call"
mv -f "$U.real" "$U"
[ "$(cat "$S/ch")" = 11 ] && [ "$(cat "$S/bss")" = started ] || fail "AP not back on 11 after a hanging call"

[ "$fails" = 0 ] || { echo "WIFI_EXTRAS_CHECK=FAIL ($fails)"; exit 1; }
echo "WIFI_EXTRAS_CHECK=PASS"
