#!/bin/bash
# Host check of the wireless CarPlay installer (Toolbox/scripts/wireless_install.sh) and the
# emergency uninstall of the btstack wrapper, in testing mode on a fake unit under /tmp.
# The key property: uninstall (menu, failed install, or the SD trigger) leaves every file
# exactly as it was before install. Run by scripts/run_checks.sh.
set -u
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
I="${WIRELESS_INSTALLER:-$PROJECT_DIR/Toolbox/scripts/wireless_install.sh}"
SH="${WIRELESS_CHECK_SHELL:-sh}"
ROOT=$(mktemp -d /tmp/mmi-wireless.XXXXXX)
trap 'chmod -R u+w "$ROOT" 2>/dev/null; rm -rf "$ROOT"' EXIT
VOL="$ROOT/sd"
export ALTSCREEN_CHAIN_TESTING=1 ALTSCREEN_CHAIN_ROOT="$ROOT" ALTSCREEN_CHAIN_VOLUME="$VOL"
fails=0
fail() { echo "FAIL: $*"; fails=$((fails + 1)); }
run() {   # run <expected rc> <expected output line> <args...>
    local want_rc=$1 want=$2; shift 2
    out=$("$SH" "$I" "$@" 2>&1); rc=$?
    if [ "$rc" != "$want_rc" ] || ! printf '%s\n' "$out" | grep -Fq -- "$want"; then
        fail "$* -> rc=$rc (want $want_rc), missing '$want'"; printf '%s\n' "$out" | sed 's/^/    /'
    fi
}
# every file outside the SD cards (sd/, fs/) and /tmp, with its checksum (directories do not count)
unit_state() { (cd "$ROOT" && find . -path ./sd -prune -o -path ./tmp -prune -o -path ./fs -prune -o -type f -print | LC_ALL=C sort |
                while read -r f; do printf '%s %s\n' "$(cksum < "$f" | awk '{print $1"-"$2}')" "$f"; done); }
sumof() { cksum < "$1" | awk '{print $1" "$2}'; }

# ---- fake unit (P5092 layout)
A="$ROOT/mnt/app/eso/bin/apps"
mkdir -p "$A" "$ROOT/mnt/app/eso/lib" "$ROOT/mnt/app/eso/telephone" "$ROOT/mnt/app/eso/hmi/lsd/jars" \
         "$ROOT/mnt/system/etc" "$ROOT/mnt/ota" "$ROOT/tmp" "$ROOT/mnt/app/root/carplay-altscreen/state"
printf '\177ELF stock btstack\n' > "$A/btstack"
printf '\177ELF stock dio_manager\n' > "$A/dio_manager"
printf '#!/bin/sh\n# stock start-ap\n' > "$ROOT/mnt/app/eso/telephone/start-ap.sh"
printf 'existing.jar\n' > "$ROOT/mnt/app/eso/hmi/lsd/jars/carplay_hook.jar"
for f in pf.conf pf.mlan0.conf; do
    printf 'wlan_if = "uap0"\npass in quick on carplay0 proto tcp from any to any port = 6031 allow-opts\nblock in quick on $wlan_if from any to ($wlan_if)\npass out quick on $wlan_if all\n' > "$ROOT/mnt/system/etc/$f"
done
printf 'ext_if = "ppp0"\nblock drop in quick on $ext_if all\n' > "$ROOT/mnt/system/etc/pf.ppp0.conf"
# pf.mlan0.conf as the car had it on 2026-11-30: carplay0 terminal block, V3.8's 6031 rule missing
printf 'wlan_if = "uap0"\npass in quick on carplay0 proto tcp from any port 5001 to any allow-opts\nblock drop in quick on carplay0 all\nblock in quick on $wlan_if from any to ($wlan_if)\npass out quick on $wlan_if all\n' > "$ROOT/mnt/system/etc/pf.mlan0.conf"
export WIRELESS_TEST_STOCK_BTSTACK="$(sumof "$A/btstack")" WIRELESS_TEST_STOCK_DIO="$(sumof "$A/dio_manager")" \
       WIRELESS_TEST_STOCK_AP="$(sumof "$ROOT/mnt/app/eso/telephone/start-ap.sh")"
ORIGINAL=$(unit_state)

# ---- no payload on the card
mkdir -p "$VOL/Toolbox"
run 1 "WIRELESS_INSTALL=REFUSED reason=NO_PAYLOAD" install
[ "$(unit_state)" = "$ORIGINAL" ] || fail "refused install changed the unit"

# ---- fake payload (as scripts/stage_wireless.sh lays it out)
W="$VOL/Toolbox/carplay_alt_screen/wireless"
P="$W/payload"
mkdir -p "$P/mnt/ota/wcp/nv" "$P/mnt/app/eso/telephone" "$P/mnt/app/eso/hmi/lsd/jars"
for f in libwcpstart.so libbthook.so wcpd wcppaird wcp-boot.sh dio-up.sh librgi_hook.so nv/libairplay.so; do
    printf 'payload %s\n' "$f" > "$P/mnt/ota/wcp/$f"
done
printf '#!/bin/sh\n# congobg start-ap (RGI-Q overlay)\n' > "$P/mnt/app/eso/telephone/start-ap.sh"
printf 'WCP.jar\n' > "$P/mnt/app/eso/hmi/lsd/jars/WCP.jar"
cp "$PROJECT_DIR/Toolbox/carplay_alt_screen/wireless/dio_manager.wrapper.sh" "$PROJECT_DIR/Toolbox/carplay_alt_screen/wireless/btstack.wrapper.sh" "$W/"
(cd "$P" && find . -type f | sed 's|^\./||' | LC_ALL=C sort | while read -r f; do
    set -- $(cksum < "$f"); echo "$1 $2 $f"; done) > "$W/payload.cksum"

# damaged payload
cp "$P/mnt/ota/wcp/wcpd" "$ROOT/wcpd.good"; echo x >> "$P/mnt/ota/wcp/wcpd"
run 1 "WIRELESS_INSTALL=REFUSED reason=PAYLOAD_CHECKSUM" install
cp "$ROOT/wcpd.good" "$P/mnt/ota/wcp/wcpd"; rm -f "$ROOT/wcpd.good"
ORIGINAL=$(unit_state)

# not the measured btstack
WIRELESS_TEST_STOCK_BTSTACK="1 2" run 1 "WIRELESS_INSTALL=REFUSED reason=BTSTACK_UNKNOWN" install
# a leftover /mnt/ota/wcp of something else
mkdir -p "$ROOT/mnt/ota/wcp"; : > "$ROOT/mnt/ota/wcp/foreign"
run 1 "WIRELESS_INSTALL=REFUSED reason=LEFTOVER" install
rm -rf "$ROOT/mnt/ota/wcp"
[ "$(unit_state)" = "$ORIGINAL" ] || fail "refused installs changed the unit"

# ---- install
run 0 "WIRELESS_INSTALL=DONE" install
grep -q 'MMI-Cockpit-Carplay wireless btstack wrapper' "$A/btstack" || fail "btstack wrapper not installed"
grep -q 'MMI-Cockpit-Carplay wireless dio_manager wrapper' "$A/dio_manager" || fail "dio_manager wrapper not installed"
[ "$(sumof "$A/stock/btstack")" = "$WIRELESS_TEST_STOCK_BTSTACK" ] || fail "stock/btstack copy wrong"
[ "$(sumof "$ROOT/mnt/ota/mmi-wireless/stock/dio_manager")" = "$WIRELESS_TEST_STOCK_DIO" ] || fail "state copy of dio_manager wrong"
[ "$(sumof "$ROOT/mnt/ota/mmi-wireless/stock/start-ap.sh")" = "$WIRELESS_TEST_STOCK_AP" ] || fail "state copy of start-ap.sh wrong"
cmp -s "$ROOT/mnt/app/eso/hmi/lsd/jars/WCP.jar" "$P/mnt/app/eso/hmi/lsd/jars/WCP.jar" || fail "WCP.jar not installed"
cmp -s "$ROOT/mnt/app/eso/lib/libbthook.so" "$P/mnt/ota/wcp/libbthook.so" || fail "libbthook.so not in /eso/lib"
cmp -s "$ROOT/mnt/ota/wcp/nv/libairplay.so" "$P/mnt/ota/wcp/nv/libairplay.so" || fail "/mnt/ota/wcp not populated"
grep -q 'RGI-Q overlay' "$ROOT/mnt/app/eso/telephone/start-ap.sh" || fail "start-ap.sh not replaced"
[ -f "$ROOT/mnt/ota/app/wcp_wifi_on" ] || fail "wcp_wifi_on missing"
[ -x "$ROOT/mnt/ota/mmi-wireless/wireless_install.sh" ] || fail "installer copy for the emergency uninstall missing"
for f in pf.conf pf.mlan0.conf; do
    awk '/^# >>> MMI-Cockpit-Carplay wireless/{b=NR} /port \{ 5000:5001.*6031/{t=NR} /^block in quick on \$wlan_if from any to \(\$wlan_if\)$/{a=NR}
         END{exit !(b && t && a && b < t && t < a)}' "$ROOT/mnt/system/etc/$f" || fail "$f: uap0 block (with 6031) not above the block rule"
done
cmp -s "$ROOT/mnt/system/etc/pf.ppp0.conf" <(printf 'ext_if = "ppp0"\nblock drop in quick on $ext_if all\n') || fail "pf.ppp0.conf (no uap0 rule) was changed"
run 0 "dio_manager: wireless version (stock copy: ok)" status
run 0 "start-ap.sh: wireless version (stock copy: ok)" status
run 0 "pf pf.conf: uap0 block present" status
run 0 "pf pf.mlan0.conf: V3.8 6031 rule present" status
awk '/^# BEGIN ALTSCREEN TYPE111 FIREWALL$/{b=NR} /^pass in quick on carplay0 proto tcp from any to any port = 6031 allow-opts$/{r=NR} /^block drop in quick on carplay0 all$/{k=NR}
     END{exit !(b && r && k && b < r && r < k)}' "$ROOT/mnt/system/etc/pf.mlan0.conf" || fail "V3.8's 6031 rule not added above the carplay0 block"
[ "$(grep -c 'port = 6031 allow-opts' "$ROOT/mnt/system/etc/pf.conf")" = 1 ] || fail "V3.8 rule duplicated where it already was"

# reinstall is idempotent
run 0 "WIRELESS_INSTALL=DONE" install
[ "$(grep -c '^# >>> MMI-Cockpit-Carplay wireless' "$ROOT/mnt/system/etc/pf.conf")" = 1 ] || fail "reinstall duplicated the pf block"
[ "$(sumof "$A/stock/btstack")" = "$WIRELESS_TEST_STOCK_BTSTACK" ] || fail "reinstall lost the stock btstack"

# ---- uninstall: back to exactly the original files
run 0 "WIRELESS_UNINSTALL=DONE" uninstall
[ "$(unit_state)" = "$ORIGINAL" ] || { fail "uninstall did not restore the original files"; diff <(echo "$ORIGINAL") <(unit_state) | sed 's/^/    /'; }
run 0 "WIRELESS_UNINSTALL=NOT_INSTALLED" uninstall

# ---- the car's state after the QNX printf bug (2026-11-29): install wrote only the
# begin line of the pf block; uninstall and install must both repair that
run 0 "WIRELESS_INSTALL=DONE" install
for f in pf.conf pf.mlan0.conf; do
    awk 'BEGIN{s=0} /^# >>> MMI-Cockpit-Carplay wireless/{print; s=1; next} s && /^# <<< MMI-Cockpit-Carplay wireless/{s=0; next} !s' \
        "$ROOT/mnt/system/etc/$f" > "$ROOT/pf.tmp" && cat "$ROOT/pf.tmp" > "$ROOT/mnt/system/etc/$f"
done; rm -f "$ROOT/pf.tmp"
run 0 "pf pf.conf: BROKEN uap0 block" status
run 0 "WIRELESS_INSTALL=DONE" install
run 0 "pf pf.mlan0.conf: uap0 block present" status
[ "$(grep -c '^# >>> MMI-Cockpit-Carplay wireless' "$ROOT/mnt/system/etc/pf.conf")" = 1 ] || fail "repair left two begin lines"
for f in pf.conf pf.mlan0.conf; do
    awk 'BEGIN{s=0} /^# >>> MMI-Cockpit-Carplay wireless/{print; s=1; next} s && /^# <<< MMI-Cockpit-Carplay wireless/{s=0; next} !s' \
        "$ROOT/mnt/system/etc/$f" > "$ROOT/pf.tmp" && cat "$ROOT/pf.tmp" > "$ROOT/mnt/system/etc/$f"
done; rm -f "$ROOT/pf.tmp"
[ -f "$ROOT/mnt/ota/app/debug_wificp" ] || fail "debug_wificp not created"
run 0 "WIRELESS_LOGS=DONE dir=MMI-Cockpit-Carplay/logs/wireless/logs_1" logs
[ -f "$VOL/MMI-Cockpit-Carplay/logs/wireless/logs_1/pf.conf" ] || fail "logs did not copy pf.conf"
run 0 "WIRELESS_UNINSTALL=DONE" uninstall
[ "$(unit_state)" = "$ORIGINAL" ] || { fail "uninstall did not repair the broken pf block"; diff <(echo "$ORIGINAL") <(unit_state) | sed 's/^/    /'; }

# ---- the diagnostic modes of 2026-11-29 are gone; the manual switch file is still reported
for gone in install-nojar cluster-off cluster-on; do run 2 "usage" "$gone"; done
[ "$(unit_state)" = "$ORIGINAL" ] || fail "a removed command changed the unit"
CL="$ROOT/mnt/app/root/carplay-altscreen/state/wireless-cluster.off"
: > "$CL"
run 0 "switch on: wireless-cluster.off" status
rm -f "$CL"

# ---- installed, SD not writable: logs kept on the unit, moved to the SD by the next run
run 0 "WIRELESS_INSTALL=DONE" install
echo "kept marker" > "$ROOT/tmp/wcp_hmi.log"
chmod a-w "$VOL" "$VOL/MMI-Cockpit-Carplay/logs/wireless"
run 0 "sd=no kept=yes" logs
run 0 "!! error:" logs
ls -d "$ROOT"/mnt/ota/mmi-wireless/logs_saved/logs_* >/dev/null 2>&1 || fail "logs were not kept on the unit"
chmod u+w "$VOL" "$VOL/MMI-Cockpit-Carplay/logs/wireless"
run 0 "earlier logs (SD was not writable then)" logs
ls "$VOL"/MMI-Cockpit-Carplay/logs/wireless/logs_*/saved_logs_*/tmp_wcp_hmi.log >/dev/null 2>&1 ||
    fail "kept logs did not reach the SD"
[ -d "$ROOT/mnt/ota/mmi-wireless/logs_saved" ] && fail "kept logs not removed from the unit after the move"
rm -f "$ROOT/tmp/wcp_hmi.log"
run 0 "WIRELESS_UNINSTALL=DONE" uninstall
[ "$(unit_state)" = "$ORIGINAL" ] || { fail "uninstall after kept logs did not restore the original files"; diff <(echo "$ORIGINAL") <(unit_state) | sed 's/^/    /'; }

# ---- logs with an SD that cannot be written (car, 2026-11-29: "cannot create", script stopped)
echo "WCP.jar loaded marker" > "$ROOT/tmp/wcp_hmi.log"
chmod a-w "$VOL" "$VOL/MMI-Cockpit-Carplay/logs/wireless"
run 0 "WIRELESS_LOGS=DONE dir=$ROOT/tmp/mmi_wireless_logs sd=no" logs
run 0 "WCP.jar loaded marker" logs
chmod u+w "$VOL" "$VOL/MMI-Cockpit-Carplay/logs/wireless"
rm -rf "$ROOT/tmp/mmi_wireless_logs" "$ROOT/tmp/wcp_hmi.log"

# QNX 6.5's printf does not reuse its format: never several lines in one printf call
PRINTF_MULTI='printf '\''[^'\'']*'\''( +"[^"]*"){2,}|printf '\''[^'\'']*'\'' +"[^"]*" *\\$'
if grep -nE "$PRINTF_MULTI" "$I" "$PROJECT_DIR"/Toolbox/carplay_alt_screen/wireless/*.sh; then
    fail "multi-argument printf (QNX writes only the first argument)"
fi

# ---- a failing install undoes itself (WCP.jar cannot be written)
chmod 555 "$ROOT/mnt/app/eso/hmi/lsd/jars"
run 1 "Everything was put back to stock." install
chmod 755 "$ROOT/mnt/app/eso/hmi/lsd/jars"
[ "$(unit_state)" = "$ORIGINAL" ] || { fail "failed install left changes"; diff <(echo "$ORIGINAL") <(unit_state) | sed 's/^/    /'; }

# ---- emergency uninstall from the SD trigger, through the installed btstack wrapper
run 0 "WIRELESS_INSTALL=DONE" install
mkdir -p "$ROOT/fs/sda0"; : > "$ROOT/fs/sda0/MMI-Cockpit-Carplay-WIRELESS-OFF"
rm -f "$ROOT/tmp/mmi_wireless_boot_once" "$ROOT/tmp/wcp_boot_started"
out=$(BTSTACK_WRAPPER_DRYRUN=1 BTSTACK_WRAPPER_FOREGROUND=1 BTSTACK_WRAPPER_WAIT=3 "$SH" "$A/btstack" 2>&1)
printf '%s\n' "$out" | grep -q "BTSTACK_WRAPPER real=$A/stock/btstack" || fail "btstack wrapper did not exec the stock btstack ($out)"
[ -f "$ROOT/fs/sda0/MMI-Cockpit-Carplay-WIRELESS-OFF.done" ] || fail "trigger not renamed"
grep -q 'WIRELESS_UNINSTALL=DONE' "$ROOT/fs/sda0/MMI-Cockpit-Carplay-WIRELESS-OFF.log" 2>/dev/null || fail "emergency uninstall log missing or failed"
[ "$(unit_state)" = "$ORIGINAL" ] || { fail "emergency uninstall did not restore the original files"; diff <(echo "$ORIGINAL") <(unit_state) | sed 's/^/    /'; }

# ---- btstack wrapper normal boot: library preloaded, daemons started once
run 0 "WIRELESS_INSTALL=DONE" install
rm -f "$ROOT/tmp/mmi_wireless_boot_once" "$ROOT/tmp/wcp_boot_started" "$ROOT/fs/sda0/"*
out=$(BTSTACK_WRAPPER_DRYRUN=1 BTSTACK_WRAPPER_FOREGROUND=1 BTSTACK_WRAPPER_WAIT=2 "$SH" "$A/btstack" -x 2>&1)
printf '%s\n' "$out" | grep -q "LD_PRELOAD=/mnt/app/eso/lib/libbthook.so args=-x" || fail "libbthook not preloaded ($out)"
[ "$(grep -c 'WCP_BOOT start' "$ROOT/tmp/mmi_cockpit_btstack_wrapper.log")" = 1 ] || fail "daemons not started exactly once"
[ "$(cat "$ROOT/tmp/.sf_features")" = "v3 wcp" ] || fail ".sf_features not written"
: > "$ROOT/mnt/ota/app/bthook_off"
out=$(BTSTACK_WRAPPER_DRYRUN=1 "$SH" "$A/btstack" 2>&1)
printf '%s\n' "$out" | grep -q "LD_PRELOAD= args=" || fail "bthook_off did not keep btstack stock ($out)"
rm -f "$ROOT/mnt/ota/app/bthook_off"
run 0 "WIRELESS_UNINSTALL=DONE" uninstall
[ "$(unit_state)" = "$ORIGINAL" ] || fail "final uninstall did not restore the original files"

[ "$fails" = 0 ] || { echo "WIRELESS_INSTALL_CHECK=FAIL ($fails)"; exit 1; }
echo "WIRELESS_INSTALL_CHECK=PASS"
