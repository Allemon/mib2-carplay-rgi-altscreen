#!/bin/sh
PATH=${PATH:+$PATH:}/proc/boot:/armle/bin:/armle/scripts:/bin:/usr/bin:/usr/sbin:/sbin:/mnt/app/armle/bin:/mnt/app/armle/sbin:/mnt/app/armle/usr/bin:/mnt/app/armle/usr/sbin:/eso/bin:/eso/bin/apps
export PATH
# GEM (MMI-Cockpit-Carplay fork): can the car's Wi-Fi access point run on 5 GHz?
#
#   wifi_5ghz.sh check   READ-ONLY. What uaputl offers (its help text, the AP config, the
#                        channel/band settings, region / 802.11d, firmware info) and a scan
#                        on mlan0 (the car-as-client interface, not connected): networks heard
#                        on channels above 14 mean the radio and antenna receive 5 GHz.
#   wifi_5ghz.sh try     UNTIL REBOOT. Stops the access point, sets channel 36 on the
#                        5 GHz band with "sys_cfg_channel_ext <ch> 1 0" (or WIFI5_CHANNEL:
#                        36/40/44/48, no radar channels), starts it again,
#                        reads the config back. If the AP does not come back on that channel,
#                        the saved channel is put back at once. A phone on the car's Wi-Fi
#                        drops for a few seconds. A reboot always gives the stock 2.4 GHz back
#                        (the chip is reset and start-ap.sh configures it at every boot).
#   wifi_5ghz.sh back    channel saved by "try" (or 6) back, without a reboot.
#
# Every uaputl call runs under a watchdog (WIFI5_TIMEOUT, 10 s): on the car (2026-11-30)
# "sys_cfg_channel 36 0" never returned and the try report stopped there; plain
# sys_cfg_channel has no band argument, the 5 GHz call is sys_cfg_channel_ext.
# Nothing here writes a file on the unit except /tmp (RAM). Passwords are masked.
# Report: MMI-Cockpit-Carplay/logs/wireless/wifi5_<command>_N.txt on the SD.
set -u
CMD=${1:-}
case "$CMD" in check|try|back) ;; *) echo "usage: wifi_5ghz.sh check|try|back"; exit 2 ;; esac

TESTING=${ALTSCREEN_CHAIN_TESTING:-0}
ROOT=""
if [ "$TESTING" = 1 ]; then
    ROOT=${ALTSCREEN_CHAIN_ROOT:-}
    VOLUME=${ALTSCREEN_CHAIN_VOLUME:-}
    case "$ROOT" in /tmp/*|/var/tmp/*) ;; *) echo "RESULT: FAILED - invalid ALTSCREEN_CHAIN_ROOT"; exit 2 ;; esac
else
    VOLUME=""
    for candidate in /net/mmx/fs/sda0 /net/mmx/fs/sda1 /net/mmx/fs/sdb0 /net/mmx/fs/sdb1 /fs/sda0 /fs/sda1 /fs/sdb0 /fs/sdb1; do
        if [ -d "$candidate/Toolbox" ]; then VOLUME=$candidate; break; fi
    done
fi
UAP=${WIFI5_UAPUTL:-/mnt/app/armle/sbin/uaputl}
[ "$TESTING" = 1 ] || UAP=/mnt/app/armle/sbin/uaputl
SAVED=$ROOT/tmp/mmi_wifi5_saved_channel
CH=${WIFI5_CHANNEL:-36}
TMO=${WIFI5_TIMEOUT:-10}
case "$CH" in 36|40|44|48) ;; *) echo "RESULT: FAILED - WIFI5_CHANNEL must be 36, 40, 44 or 48"; exit 2 ;; esac

can_create() { ( : > "$1" ) 2>/dev/null; }
LOG=""
if [ -n "$VOLUME" ] && [ -d "$VOLUME" ]; then
    LDIR=$VOLUME/MMI-Cockpit-Carplay/logs/wireless
    [ -d "$LDIR" ] || mkdir -p "$LDIR" 2>/dev/null
    n=1; while [ -e "$LDIR/wifi5_${CMD}_$n.txt" ]; do n=$((n + 1)); done
    can_create "$LDIR/wifi5_${CMD}_$n.txt" && LOG="$LDIR/wifi5_${CMD}_$n.txt"
fi
say() { echo "$*"; [ -n "$LOG" ] && echo "$*" >> "$LOG"; }
note() { [ -n "$LOG" ] && echo "$*" >> "$LOG"; }    # report only
result() {
    say "=============================================="
    say " RESULT: $1"; shift
    for line in "$@"; do say " $line"; done
    say "=============================================="
}
mask() { sed -e 's/\(passphrase *= *\).*/\1(masked)/' -e 's/\(WEP KEY_[0-9] *= *\).*/\1(masked)/' -e 's/\(PSK *= *\).*/\1(masked)/'; }
# tmo <seconds> <out file> <command...>: append the output, kill the command if it hangs
# (124 then). The out file is in /tmp.
tmo() {
    _t=$1; _o=$2; shift 2
    "$@" >> "$_o" 2>&1 &
    _p=$!; _i=0
    while kill -0 "$_p" 2>/dev/null; do
        if [ "$_i" -ge "$_t" ]; then
            kill -9 "$_p" 2>/dev/null
            echo "(no answer after $_t s, killed: $*)" >> "$_o"
            return 124
        fi
        sleep 1; _i=$((_i + 1))
    done
    wait "$_p"
}
OUT=$ROOT/tmp/mmi_wifi5_out.txt
run() {   # run <title> <command...>: output (masked) into the report, under the watchdog
    note ""; note "== $1"; shift
    rm -f "$OUT"
    tmo "$TMO" "$OUT" "$@"; _rc=$?
    [ -n "$LOG" ] && mask < "$OUT" >> "$LOG"
    rm -f "$OUT"
    return $_rc
}
[ -x "$UAP" ] || { result FAILED "uaputl not found ($UAP)."; echo "WIFI5_$CMD=FAILED reason=NO_UAPUTL"; exit 1; }

cfg_value() {   # cfg_value <key>: "Channel = 11" -> 11 from uaputl sys_config
    rm -f "$OUT.cfg"
    tmo "$TMO" "$OUT.cfg" "$UAP" sys_config || { rm -f "$OUT.cfg"; return 0; }
    awk -v k="$1" '{ l = $0; sub(/^[ \t]*/, "", l) }
        index(l, k " ") == 1 || index(l, k "=") == 1 { sub(/^[^=]*=[ \t]*/, "", l); sub(/[ \t].*$/, "", l); print l; exit }' "$OUT.cfg"
    rm -f "$OUT.cfg"
}

do_check() {
    say "Wi-Fi 5 GHz check (read-only)"
    run "uaputl (no arguments: its commands)" "$UAP"
    run "uaputl help" "$UAP" help
    run "uaputl version" "$UAP" version
    run "uaputl sys_info" "$UAP" sys_info
    run "uaputl sys_config" "$UAP" sys_config
    run "uaputl sys_cfg_channel" "$UAP" sys_cfg_channel
    run "uaputl sys_cfg_channel_ext" "$UAP" sys_cfg_channel_ext
    for _c in sys_cfg_channel sys_cfg_channel_ext sys_cfg_scan_channels sys_cfg_80211d bss_config radioctrl; do
        run "uaputl $_c --help" "$UAP" "$_c" --help
    done
    run "uaputl sys_cfg_80211d" "$UAP" sys_cfg_80211d
    run "uaputl sys_cfg_tx_power" "$UAP" sys_cfg_tx_power
    run "uaputl sys_cfg_scan_channels" "$UAP" sys_cfg_scan_channels
    run "uaputl sta_list" "$UAP" sta_list
    SCAN=$ROOT/tmp/mmi_wifi5_scan.txt
    if [ "$TESTING" = 1 ]; then
        cp "${WIFI5_TEST_SCAN:-/dev/null}" "$SCAN" 2>/dev/null
    else
        rm -f "$SCAN"; tmo 20 "$SCAN" ifconfig mlan0 scan
    fi
    note ""; note "== ifconfig mlan0 scan"
    [ -n "$LOG" ] && cat "$SCAN" >> "$LOG" 2>/dev/null
    # channel numbers in the scan output ("chan 36", "channel 36", a column ...)
    HI=$(sed -n 's/.*[Cc][Hh][Aa][Nn]\(nel\)\{0,1\}[ :=]*\([0-9][0-9]*\).*/\2/p' "$SCAN" 2>/dev/null | awk '$1 > 14' | wc -l | tr -d ' ')
    LO=$(sed -n 's/.*[Cc][Hh][Aa][Nn]\(nel\)\{0,1\}[ :=]*\([0-9][0-9]*\).*/\2/p' "$SCAN" 2>/dev/null | awk '$1 >= 1 && $1 <= 14' | wc -l | tr -d ' ')
    BAND=$(cfg_value Band); CHN=$(cfg_value Channel)
    say "  AP now: channel ${CHN:-?}, band ${BAND:-?}"
    say "  scan on mlan0: ${LO:-0} network(s) on 2.4 GHz, ${HI:-0} on 5 GHz"
    if [ "${HI:-0}" -gt 0 ]; then VERDICT="The radio hears 5 GHz networks: worth trying channel $CH."
    elif [ "${LO:-0}" -gt 0 ]; then VERDICT="Only 2.4 GHz heard (no 5 GHz network nearby, or no 5 GHz antenna path)."
    else VERDICT="The scan returned nothing readable - see the report."; fi
    result DONE "$VERDICT" "Report: ${LOG#$VOLUME/}" "Nothing on the unit was changed."
    echo "WIFI5_CHECK=DONE channel=${CHN:-?} band=${BAND:-?} scan_24=${LO:-0} scan_5=${HI:-0}"
}

fwlog() {   # fwlog <title>: the driver's / firmware's recent lines from the system log
    note ""; note "== system log: $1"
    rm -f "$OUT.slog"
    tmo "$TMO" "$OUT.slog" sloginfo
    [ -n "$LOG" ] && grep -i -E 'mrvl|uap0|micro_ap|wlan|11d|region|country|channel' "$OUT.slog" 2>/dev/null |
        grep -v 'qnet' | tail -25 >> "$LOG"
    rm -f "$OUT.slog"
}

prep() {   # prep <step>: what is changed before the channel is set (BSS stopped)
    case "$1" in
        d11off)   run "sys_cfg_80211d state 0" "$UAP" sys_cfg_80211d state 0 ;;
        country)  run "sys_cfg_80211d state 1 country $COUNTRY" "$UAP" sys_cfg_80211d state 1 country "$COUNTRY" ;;
        chanlist) run "sys_cfg_80211d state 0" "$UAP" sys_cfg_80211d state 0
                  run "sys_cfg_scan_channels 1 6 11 $CH.1" "$UAP" sys_cfg_scan_channels 1 6 11 "$CH.1" ;;
        d11on)    run "sys_cfg_80211d state 1" "$UAP" sys_cfg_80211d state 1 ;;
    esac
    return 0
}

set_channel() {   # set_channel <n> <band 0|1> [prep step]: stop, (prep), set, start, read back
    note ""; note "== set channel $1 band $2${3:+ after $3}"
    _ok=0
    run "bss_stop" "$UAP" bss_stop
    [ -n "${3:-}" ] && prep "$3"
    if [ "$2" = 1 ]; then
        run "sys_cfg_channel_ext $1 1 0" "$UAP" sys_cfg_channel_ext "$1" 1 0 && _ok=1
    else
        run "sys_cfg_channel $1 0" "$UAP" sys_cfg_channel "$1" 0 && _ok=1
    fi
    run "bss_start" "$UAP" bss_start     # always: the AP must not stay stopped
    sleep 2
    run "uaputl sys_config after" "$UAP" sys_config
    [ "$2" = 1 ] && fwlog "after bss_start on channel $1${3:+ ($3)}"
    [ "$_ok" = 1 ] && [ "$(cfg_value Channel)" = "$1" ] && [ "$(cfg_value 'BSS status')" = started ]
}

# The last experiment (2026-11-30): channel 36 on 5 GHz was accepted but the BSS did not
# start. Each step changes one more thing that can forbid 5 GHz to an access point:
#   d11off    802.11d off (the stored region no longer limits the channels)
#   country   802.11d on with a country that allows 36-48 indoors (WIFI5_COUNTRY, DE)
#   chanlist  802.11d off and 36 added to the AP's channel list (only 1/6/11 now)
# Everything is RAM state: a reboot gives the stock AP back.
COUNTRY=${WIFI5_COUNTRY:-DE}
do_try() {
    say "Wi-Fi 5 GHz try: channel $CH until reboot (802.11d off / country $COUNTRY / channel list)"
    OLD=$(cfg_value Channel)
    case "${OLD:-x}" in *[!0-9]*) result FAILED "Cannot read the current channel from uaputl."; echo "WIFI5_TRY=FAILED reason=NO_CHANNEL"; exit 1 ;; esac
    [ "$OLD" -le 14 ] && echo "$OLD" > "$SAVED"
    run "uaputl sys_config before" "$UAP" sys_config
    run "uaputl sys_cfg_80211d before" "$UAP" sys_cfg_80211d
    fwlog "before"
    WON=""
    for step in d11off country chanlist; do
        say "  step $step ..."
        if set_channel "$CH" 1 "$step"; then WON=$step; break; fi
        say "  step $step: the access point did not start on channel $CH"
    done
    if [ -n "$WON" ]; then
        result DONE "Access point on channel $CH ($(cfg_value Band)) until reboot - step: $WON." \
            "On the phone: is the car's Wi-Fi visible, how strong" \
            "next to the car and inside? Wireless CarPlay follows it." \
            "Back: 'Wi-Fi 5 GHz: back' or reboot."
        echo "WIFI5_TRY=DONE channel=$CH band=$(cfg_value Band) step=$WON"
    else
        say "  no step brought channel $CH up - putting channel $OLD and 802.11d back"
        if set_channel "$OLD" 0 d11on; then
            result FAILED "No step started the access point on 5 GHz (see the report)." "Channel $OLD is back. A reboot restores everything anyway."
        else
            result FAILED "5 GHz refused, and channel $OLD did not come back cleanly." "REBOOT the MMI: it always starts on stock 2.4 GHz."
        fi
        echo "WIFI5_TRY=FAILED reason=CHANNEL_REFUSED"; exit 1
    fi
}

do_back() {
    OLD=6; [ -f "$SAVED" ] && read OLD < "$SAVED"
    say "Wi-Fi 5 GHz back: channel $OLD"
    if set_channel "$OLD" 0 d11on; then
        rm -f "$SAVED"
        result DONE "Access point back on channel $OLD."
        echo "WIFI5_BACK=DONE channel=$OLD"
    else
        result FAILED "Channel $OLD did not come back cleanly." "REBOOT the MMI: it always starts on stock 2.4 GHz."
        echo "WIFI5_BACK=FAILED"; exit 1
    fi
}

case "$CMD" in
    check) do_check ;;
    try) do_try ;;
    back) do_back ;;
esac
exit 0
