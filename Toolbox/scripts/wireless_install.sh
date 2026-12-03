#!/bin/sh
PATH=${PATH:+$PATH:}/proc/boot:/armle/bin:/armle/scripts:/bin:/usr/bin:/usr/sbin:/sbin:/mnt/app/armle/bin:/mnt/app/armle/sbin:/mnt/app/armle/usr/bin:/mnt/app/armle/usr/sbin:/eso/bin:/eso/bin/apps
export PATH
# GEM (MMI-Cockpit-Carplay fork): native wireless CarPlay, BETA.
#
#   wireless_install.sh install     install (reboot afterwards)
#   wireless_install.sh uninstall   put every file back to stock (reboot afterwards)
#   wireless_install.sh status      read-only: what is installed, what is stock
#   wireless_install.sh logs        read-only: copies the wireless logs and state to the SD
#                                   (MMI-Cockpit-Carplay/logs/wireless/logs_N/)
#
# What it installs (the wireless part of congobg/MHI2Q_WiFi_CarPlay, PolyForm
# Noncommercial 1.0.0, plus this fork's wrappers); paths on the unit:
#   /mnt/ota/wcp/                         congobg's daemons and libraries (wcpd, wcppaird,
#                                         libwcpstart.so, libbthook.so, librgi_hook.so, ...)
#   /mnt/app/eso/lib/libbthook.so         copy: btstack starts before /mnt/ota is mounted
#   /mnt/app/eso/bin/apps/btstack         this fork's wrapper (stock -> .../apps/stock/btstack)
#   /mnt/app/eso/bin/apps/dio_manager     this fork's wrapper (stock -> .../apps/stock/dio_manager);
#                                         V3.8's hook first, then congobg's libraries
#   /mnt/app/eso/telephone/start-ap.sh    congobg's: HT20, channel 6, Apple element
#   /mnt/app/eso/hmi/lsd/jars/WCP.jar     congobg's HMI part (device in the phone menu)
#   /mnt/system/etc/pf*.conf              CarPlay ports + tcp 6031 (V3.8's cluster stream)
#                                         on uap0, in a marked block above the uap0 block rule
#   /mnt/ota/app/wcp_wifi_on              WCP.jar switches the car's Wi-Fi on once
#   /mnt/ota/app/debug_wificp             congobg's logs on (/tmp/wcpd.log ...) during the BETA
#
# Safety:
#   - refuses unless btstack, dio_manager and start-ap.sh are the measured stock files
#     of MHI2Q_ER_AUG22_P5092 (or already this installation), and congobg's own
#     AltScreen.sh install is absent; nothing is written before every check passed
#   - every stock file is copied twice before it is replaced (next to the wrapper and
#     to /mnt/ota/mmi-wireless/stock/), each copy checked by cksum; files are written
#     next to their target and renamed over it
#   - a failed install undoes what it did (the same code as uninstall)
#   - EMERGENCY, without the HMI: a file MMI-Cockpit-Carplay-WIRELESS-OFF in the root of
#     the SD card, then a reboot: the btstack wrapper runs uninstall from
#     /mnt/ota/mmi-wireless (log next to the file on the card)
#   - switches in /mnt/ota/app: bthook_off (Bluetooth stock), wcp_noboot (daemons off);
#     /mnt/app/root/carplay-altscreen/state/wireless-cluster.off (Wi-Fi session without
#     V3.8's hook)
# Order with V3.8: run "uninstall" here BEFORE V3.8's own INSTALL / RESTORE (its RESTORE compares
# dio_manager and pf*.conf with its stock copies afterwards and fails while ours are there), then
# "install" again.
#
# Log: MMI-Cockpit-Carplay/logs/wireless/<command>_N.txt on the SD (and on screen).
set -u
CMD=${1:-}
case "$CMD" in install|uninstall|status|logs) ;; *) echo "usage: wireless_install.sh install|uninstall|status|logs"; exit 2 ;; esac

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

VERSION="mmi-wireless 1 (congobg wcp 1.0, MHI2Q_ER_AUG22_P5092)"
APPS=$ROOT/mnt/app/eso/bin/apps
STOCKDIR=$APPS/stock
ESOLIB=$ROOT/mnt/app/eso/lib
AP=$ROOT/mnt/app/eso/telephone/start-ap.sh
JAR=$ROOT/mnt/app/eso/hmi/lsd/jars/WCP.jar
PFDIR=$ROOT/mnt/system/etc
WCP=$ROOT/mnt/ota/wcp
APPCTL=$ROOT/mnt/ota/app
STATE=$ROOT/mnt/ota/mmi-wireless
PAYLOAD=${VOLUME:+$VOLUME/Toolbox/carplay_alt_screen/wireless}

# Measured stock files of MHI2Q_ER_AUG22_P5092 / MU1329 ("crc size", POSIX cksum).
STOCK_BTSTACK="2520397868 1852334"
STOCK_DIO="1446556070 691203"
STOCK_AP="1021717236 831"
if [ "$TESTING" = 1 ]; then   # host test only: fake stock files
    STOCK_BTSTACK=${WIRELESS_TEST_STOCK_BTSTACK:-$STOCK_BTSTACK}
    STOCK_DIO=${WIRELESS_TEST_STOCK_DIO:-$STOCK_DIO}
    STOCK_AP=${WIRELESS_TEST_STOCK_AP:-$STOCK_AP}
fi
TAG_BT="MMI-Cockpit-Carplay wireless btstack wrapper"
TAG_DIO="MMI-Cockpit-Carplay wireless dio_manager wrapper"
PF_BEGIN="# >>> MMI-Cockpit-Carplay wireless: CarPlay on uap0 (keep above the uap0 block rule)"
PF_END="# <<< MMI-Cockpit-Carplay wireless"
PF_ANCHOR='block in quick on $wlan_if from any to ($wlan_if)'
PF_TCP="5000:5001, 5010, 6000:6001, 6030, 6031, 6100, 6200, 7000:7001, 7100"
PF_UDP="5001, 6000:6002, 6010:6011, 6020:6021, 7010:7011, 7070:7071, 5353"
PF_L1="pass in quick on \$wlan_if proto tcp from any to (\$wlan_if) port { $PF_TCP } keep state allow-opts"
PF_L2="pass in quick on \$wlan_if proto udp from any to (\$wlan_if) port { $PF_UDP } keep state allow-opts"
PF_L3="pass in quick on \$wlan_if proto udp from any to { 224.0.0.251, ff02::fb } port 5353 allow-opts"

# ---------------------------------------------------------------- output
LOG=""
# can_create <file>: in a subshell, because on QNX's sh a failed redirection on a
# special builtin (": > f") ends the whole script, 2>/dev/null or not (car, 2026-11-29:
# "wireless_install.sh[103]: cannot create ..." and the logs command stopped there)
can_create() { ( : > "$1" ) 2>/dev/null; }
LOG_ERR=""
why_not() {   # why_not <file>: the shell's own error text for creating <file> (for the screen)
    LOG_ERR=$( ( : > "$1" ) 2>&1 | tail -1 )
    rm -f "$1" 2>/dev/null
}
log_in() {   # log_in <dir>: LOG = <dir>/<cmd>_N.txt if that can be created
    [ -d "$1" ] || mkdir -p "$1" 2>/dev/null
    [ -d "$1" ] || return 1
    n=1; while [ -e "$1/${CMD}_$n.txt" ]; do n=$((n + 1)); done
    can_create "$1/${CMD}_$n.txt" && LOG="$1/${CMD}_$n.txt"
}
LOG_NOTE=""
if [ -n "$VOLUME" ] && [ -d "$VOLUME" ]; then
    LDIR=${WIRELESS_LOG_DIR:-$VOLUME/MMI-Cockpit-Carplay/logs/wireless}
    log_in "$LDIR" || log_in "$VOLUME" || { LOG_NOTE="cannot write to $LDIR or $VOLUME"; why_not "$VOLUME/.mmiw_write_test"; }
fi
if [ -z "$LOG" ] && [ "$TESTING" != 1 ]; then
    for candidate in /net/mmx/fs/sda0 /net/mmx/fs/sda1 /net/mmx/fs/sdb0 /net/mmx/fs/sdb1 /fs/sda0 /fs/sda1 /fs/sdb0 /fs/sdb1; do
        [ "$candidate" = "$VOLUME" ] && continue
        [ -d "$candidate" ] && log_in "$candidate" && { VOLUME=$candidate; break; }
    done
fi
if [ -n "$LOG_NOTE" ]; then
    echo "!! $LOG_NOTE${LOG:+ - writing to $LOG}"
    # why: the system's error text, the folder, the mounts - readable from a photo
    [ -n "$LOG_ERR" ] && echo "!! error: $LOG_ERR"
    ls -ld "$VOLUME" "$LDIR" 2>&1 | sed 's/^/!! /'
    [ "$TESTING" = 1 ] || df -k "$VOLUME" 2>&1 | tail -1 | sed 's/^/!! df: /'
fi
say() { echo "$*"; [ -n "$LOG" ] && echo "$*" >> "$LOG"; }
result() {
    say "=============================================="
    say " RESULT: $1"; shift
    for line in "$@"; do say " $line"; done
    say "=============================================="
}

# ---------------------------------------------------------------- helpers
sum_of() { [ -f "$1" ] || return 0; set -- $(cksum < "$1" 2>/dev/null); [ -n "${2:-}" ] && echo "$1 $2"; }
has_tag() { [ -f "$1" ] && grep -q "$2" "$1" 2>/dev/null; }

# put <src> <dst> <mode>: copy next to dst, check, rename over it
put() {
    rm -f "$2.new" 2>/dev/null
    if cp "$1" "$2.new" 2>/dev/null && chmod "$3" "$2.new" && [ "$(sum_of "$1")" = "$(sum_of "$2.new")" ] &&
       mv -f "$2.new" "$2" && [ "$(sum_of "$1")" = "$(sum_of "$2")" ]; then
        return 0
    fi
    rm -f "$2.new" 2>/dev/null
    return 1
}
mkd() { [ -d "$1" ] || mkdir -p "$1"; }
rw() {
    [ "$TESTING" = 1 ] && return 0
    mount -uw /mnt/app 2>/dev/null; mount -uw /mnt/system 2>/dev/null
    touch "$APPS/.rwtest" 2>/dev/null && rm -f "$APPS/.rwtest" || return 1
    touch "$PFDIR/.rwtest" 2>/dev/null && rm -f "$PFDIR/.rwtest" || return 1
}
ro() { sync; [ "$TESTING" = 1 ] && return 0; mount -ur /mnt/app 2>/dev/null; mount -ur /mnt/system 2>/dev/null; return 0; }
pf_files() { for _p in "$PFDIR"/pf.conf "$PFDIR"/pf.*.conf; do [ -f "$_p" ] && echo "$_p"; done; }
file_has_line() { while IFS= read -r _x || [ -n "$_x" ]; do [ "$_x" = "$2" ] && return 0; done < "$1"; return 1; }
pfctl_ok() {   # parse-only check of a pf file; no check possible -> ok
    _pfc=/mnt/app/armle/sbin/pfctl
    [ "$TESTING" = 1 ] || [ ! -x "$_pfc" ] && return 0
    _e1=$("$_pfc" -nf "$1" 2>&1) && return 0
    # pf.ppp0.conf names ppp0, which exists only while mobile data is up: accept the
    # same error the unchanged file gives
    _e0=$("$_pfc" -nf "$2" 2>&1)
    [ $? -ne 0 ] && [ "$_e0" = "$_e1" ]
}

# One line per call: QNX 6.5's printf does not reuse its format for extra arguments
# (a "printf '%s\n' a b c" wrote only "a" on the car, 2026-11-29). congobg's
# AltScreen.sh writes line by line with "print -r --" for the same reason.
if (print -r -- x) >/dev/null 2>&1; then putline() { print -r -- "$1"; }
else putline() { printf '%s\n' "$1"; }; fi
is_ours() { [ "$1" = "$PF_BEGIN" ] || [ "$1" = "$PF_L1" ] || [ "$1" = "$PF_L2" ] ||
            [ "$1" = "$PF_L3" ] || [ "$1" = "$PF_END" ]; }
# pf_filter <in> <out> add|remove : drop every line of our block (also a broken
# block from the printf bug: a lone begin line), re-add it above the anchor (add)
pf_filter() {
    _ins=0
    : > "$2" || return 1
    while IFS= read -r _l || [ -n "$_l" ]; do
        is_ours "$_l" && continue
        if [ "$3" = add ] && [ "$_ins" = 0 ] && [ "$_l" = "$PF_ANCHOR" ]; then
            putline "$PF_BEGIN" >> "$2"; putline "$PF_L1" >> "$2"; putline "$PF_L2" >> "$2"
            putline "$PF_L3" >> "$2"; putline "$PF_END" >> "$2"
            _ins=1
        fi
        putline "$_l" >> "$2" || return 1
    done < "$1"
    [ "$3" = remove ] || [ "$_ins" = 1 ]
}
# V3.8's own type-111 rule (its INSTALL writes it, its RESTORE removes it). V3.8's hook reads
# /etc/pf.conf: with this rule it opens the cluster stream on the fixed port 6031, which our
# uap0 block lets in; without it (car, 2026-11-30, after a V3.8 RESTORE) it falls back to a
# random port opened on carplay0 only, so over Wi-Fi the phone never reaches the cluster
# stream (accept -6722) - the map stays on the MMI. If V3.8 is installed and the rule is
# missing, install writes V3.8's exact block (same markers, so V3.8's RESTORE also knows it)
# and notes the file in $STATE/v38_rule_added; uninstall removes it only from those files.
V38_B="# BEGIN ALTSCREEN TYPE111 FIREWALL"
V38_R="pass in quick on carplay0 proto tcp from any to any port = 6031 allow-opts"
V38_E="# END ALTSCREEN TYPE111 FIREWALL"
is_cp_blocker() {
    case "$1" in
        "block in quick on carplay0 all"|"block drop in quick on carplay0 all"|"block return in quick on carplay0 all") return 0 ;;
    esac
    return 1
}
v38_add() {   # v38_add <in> <out>: V3.8's block right above the carplay0 terminal block
    _ins=0
    : > "$2" || return 1
    while IFS= read -r _l || [ -n "$_l" ]; do
        if [ "$_ins" = 0 ] && is_cp_blocker "$_l"; then
            putline "$V38_B" >> "$2"; putline "$V38_R" >> "$2"; putline "$V38_E" >> "$2"
            _ins=1
        fi
        putline "$_l" >> "$2" || return 1
    done < "$1"
    [ "$_ins" = 1 ]
}
v38_remove() {   # v38_remove <in> <out>: drop V3.8's three lines
    : > "$2" || return 1
    while IFS= read -r _l || [ -n "$_l" ]; do
        [ "$_l" = "$V38_B" ] || [ "$_l" = "$V38_R" ] || [ "$_l" = "$V38_E" ] && continue
        putline "$_l" >> "$2" || return 1
    done < "$1"
}
has_cp_blocker() { while IFS= read -r _x || [ -n "$_x" ]; do is_cp_blocker "$_x" && return 0; done < "$1"; return 1; }

# pf_state <file> -> complete | partial | none (complete: the 5 lines in a row,
# directly followed by the anchor)
pf_state() {
    _n=0; _any=0; _ok=0
    while IFS= read -r _l || [ -n "$_l" ]; do
        is_ours "$_l" && _any=1
        case $_n in
            0) [ "$_l" = "$PF_BEGIN" ] && _n=1 ;;
            1) if [ "$_l" = "$PF_L1" ]; then _n=2; else _n=0; fi ;;
            2) if [ "$_l" = "$PF_L2" ]; then _n=3; else _n=0; fi ;;
            3) if [ "$_l" = "$PF_L3" ]; then _n=4; else _n=0; fi ;;
            4) if [ "$_l" = "$PF_END" ]; then _n=5; else _n=0; fi ;;
            5) [ "$_l" = "$PF_ANCHOR" ] && _ok=1; _n=0 ;;
        esac
    done < "$1"
    if [ "$_ok" = 1 ]; then echo complete; elif [ "$_any" = 1 ]; then echo partial; else echo none; fi
}

# ---------------------------------------------------------------- uninstall (idempotent)
FAILS=0
undo_wrapper() {   # undo_wrapper <name> <tag> <stock sum>
    _t=$APPS/$1
    if has_tag "$_t" "$2"; then
        _src=""
        [ "$(sum_of "$STOCKDIR/$1")" = "$3" ] && _src=$STOCKDIR/$1
        [ -z "$_src" ] && [ "$(sum_of "$STATE/stock/$1")" = "$3" ] && _src=$STATE/stock/$1
        if [ -n "$_src" ] && put "$_src" "$_t" 0755; then
            say "  restored $1 (stock)"
        else
            say "  ERROR: no verified stock copy of $1 - wrapper left in place"; FAILS=$((FAILS + 1)); return
        fi
    fi
    if [ "$(sum_of "$_t")" = "$3" ]; then
        rm -f "$STOCKDIR/$1"
    elif [ -e "$STOCKDIR/$1" ]; then
        say "  WARN: $1 is not the measured stock file - kept $STOCKDIR/$1"
    fi
}
do_uninstall() {
    undo_wrapper btstack "$TAG_BT" "$STOCK_BTSTACK"
    undo_wrapper dio_manager "$TAG_DIO" "$STOCK_DIO"
    rmdir "$STOCKDIR" 2>/dev/null
    if [ -f "$AP" ] && [ "$(sum_of "$AP")" != "$STOCK_AP" ]; then
        if [ "$(sum_of "$STATE/stock/start-ap.sh")" = "$STOCK_AP" ] && put "$STATE/stock/start-ap.sh" "$AP" 0755; then
            say "  restored start-ap.sh (stock)"
        else
            say "  ERROR: start-ap.sh is not stock and no verified copy exists"; FAILS=$((FAILS + 1))
        fi
    fi
    [ -f "$JAR" ] && { rm -f "$JAR" && say "  removed WCP.jar" || FAILS=$((FAILS + 1)); }
    [ -f "$ESOLIB/libbthook.so" ] && { rm -f "$ESOLIB/libbthook.so" && say "  removed /eso/lib/libbthook.so" || FAILS=$((FAILS + 1)); }
    if [ -f "$STATE/v38_rule_added" ]; then
        while read -r _n; do
            _p=$PFDIR/$_n
            [ -n "$_n" ] && [ -f "$_p" ] && file_has_line "$_p" "$V38_R" || continue
            if v38_remove "$_p" "$_p.mmiw" && ! file_has_line "$_p.mmiw" "$V38_R" && cat "$_p.mmiw" > "$_p"; then
                say "  pf: V3.8 6031 rule (added by install) removed from $_n"
            else
                say "  ERROR: pf: could not remove the V3.8 6031 rule from $_n"; FAILS=$((FAILS + 1))
            fi
            rm -f "$_p.mmiw"
        done < "$STATE/v38_rule_added"
    fi
    for _p in $(pf_files); do
        [ "$(pf_state "$_p")" = none ] && continue
        if pf_filter "$_p" "$_p.mmiw" remove && [ "$(pf_state "$_p.mmiw")" = none ] && cat "$_p.mmiw" > "$_p" &&
           [ "$(pf_state "$_p")" = none ]; then
            say "  pf: block removed from ${_p##*/}"
        elif [ -f "$STATE/stock/pf/${_p##*/}" ] && [ "$(pf_state "$STATE/stock/pf/${_p##*/}")" = none ] &&
             cat "$STATE/stock/pf/${_p##*/}" > "$_p"; then
            say "  pf: ${_p##*/} put back from the copy saved at install"
        else
            say "  ERROR: pf: could not remove the block from ${_p##*/}"; FAILS=$((FAILS + 1))
            [ -n "$LOG" ] && cp "$_p" "${LOG%.txt}.${_p##*/}" 2>/dev/null
        fi
        rm -f "$_p.mmiw"
    done
    rm -f "$APPCTL/wcp_wifi_on" "$APPCTL/debug_wificp" 2>/dev/null
    if [ -d "$WCP" ]; then rm -rf "$WCP" && say "  removed /mnt/ota/wcp" || FAILS=$((FAILS + 1)); fi
    if [ "$FAILS" = 0 ]; then rm -rf "$STATE"; fi
}

# ---------------------------------------------------------------- status (read-only)
show() {   # show <label> <file> <stock sum> <tag> <stock copy>
    if [ ! -f "$2" ]; then say "  $1: missing"
    elif [ "$(sum_of "$2")" = "$3" ]; then say "  $1: stock"
    elif [ -n "$4" ] && has_tag "$2" "$4"; then say "  $1: wireless version (stock copy: $( [ "$(sum_of "$5")" = "$3" ] && echo ok || echo MISSING))"
    else say "  $1: UNKNOWN ($(sum_of "$2"))"; fi
}
do_status() {
    say "$VERSION - status"
    [ -f "$STATE/installed.txt" ] && say "  installed: $(sed -n 's/^date=//p' "$STATE/installed.txt")" || say "  installed: no"
    show btstack "$APPS/btstack" "$STOCK_BTSTACK" "$TAG_BT" "$STOCKDIR/btstack"
    show dio_manager "$APPS/dio_manager" "$STOCK_DIO" "$TAG_DIO" "$STOCKDIR/dio_manager"
    show start-ap.sh "$AP" "$STOCK_AP" "RGI-Q overlay" "$STATE/stock/start-ap.sh"
    [ -f "$JAR" ] && say "  WCP.jar: installed" || say "  WCP.jar: none"
    [ -d "$WCP" ] && say "  /mnt/ota/wcp: present" || say "  /mnt/ota/wcp: none"
    for _p in $(pf_files); do
        _st=$(pf_state "$_p")
        if [ "$_st" = complete ]; then say "  pf ${_p##*/}: uap0 block present"
        elif [ "$_st" = partial ]; then say "  pf ${_p##*/}: BROKEN uap0 block (uninstall/install repairs it)"
        elif file_has_line "$_p" "$PF_ANCHOR"; then say "  pf ${_p##*/}: stock (no uap0 block)"
        else say "  pf ${_p##*/}: no uap0 rule (not used for Wi-Fi)"; fi
        if has_cp_blocker "$_p"; then
            file_has_line "$_p" "$V38_R" && say "  pf ${_p##*/}: V3.8 6031 rule present" ||
                say "  pf ${_p##*/}: V3.8 6031 rule MISSING - cluster over Wi-Fi fails (run INSTALL again)"
        fi
    done
    for _s in bthook_off wcp_noboot; do [ -f "$APPCTL/$_s" ] && say "  switch on: /mnt/ota/app/$_s"; done
    [ -f "$ROOT/mnt/app/root/carplay-altscreen/state/wireless-cluster.off" ] && say "  switch on: wireless-cluster.off"
}

# ---------------------------------------------------------------- install
fail_install() {   # undo, report
    say ""; say "install failed: $1 - undoing what was done"
    FAILS=0; do_uninstall; ro
    if [ "$FAILS" = 0 ]; then
        result FAILED "$1" "Everything was put back to stock." "Nothing to reboot for."
    else
        result FAILED "$1" "Undo was INCOMPLETE ($FAILS error(s)) - see the log." "Run 'Wireless CarPlay: UNINSTALL' or put" "MMI-Cockpit-Carplay-WIRELESS-OFF on the SD and reboot."
    fi
    echo "WIRELESS_INSTALL=FAILED reason=$2"
    exit 1
}
refuse() { result FAILED "$1" "Nothing was changed."; echo "WIRELESS_INSTALL=REFUSED reason=$2"; exit 1; }

state_of() {   # state_of <file> <stock sum> <tag> -> stock | ours | other
    if [ "$(sum_of "$1")" = "$2" ]; then echo stock
    elif has_tag "$1" "$3"; then echo ours
    else echo other; fi
}

do_install() {
    say "$VERSION - install"
    [ -n "$PAYLOAD" ] && [ -f "$PAYLOAD/payload.cksum" ] ||
        refuse "No wireless payload on the SD (Toolbox/carplay_alt_screen/wireless)." NO_PAYLOAD
    # 1. payload complete and unchanged
    _bad=0
    while read -r _c _s _f; do
        [ -n "$_f" ] || continue
        [ "$(sum_of "$PAYLOAD/payload/$_f")" = "$_c $_s" ] || { say "  payload damaged or missing: $_f"; _bad=1; }
    done < "$PAYLOAD/payload.cksum"
    for _w in dio_manager.wrapper.sh btstack.wrapper.sh; do
        [ -s "$PAYLOAD/$_w" ] || { say "  missing: $_w"; _bad=1; }
    done
    [ "$_bad" = 0 ] || refuse "The wireless payload on the SD is incomplete." PAYLOAD_CHECKSUM
    # 2. the unit is the measured one
    [ -d "$ROOT/mnt/ota/altscreen" ] || [ -f "$ROOT/mnt/app/eso/bin/servicemgrmibhigh.orig" ] &&
        refuse "congobg's own AltScreen.sh install is present. Uninstall it first." CONGOBG_INSTALLED
    # files this installer would own (and uninstall would delete) must not predate it
    if [ ! -f "$STATE/installed.txt" ]; then
        for _o in "$WCP" "$JAR" "$ESOLIB/libbthook.so"; do
            [ -e "$_o" ] && refuse "${_o#$ROOT} already exists (another mod?). Remove it first." LEFTOVER
        done
    fi
    BT=$(state_of "$APPS/btstack" "$STOCK_BTSTACK" "$TAG_BT")
    DIO=$(state_of "$APPS/dio_manager" "$STOCK_DIO" "$TAG_DIO")
    say "  btstack: $BT, dio_manager: $DIO, start-ap.sh: $(sum_of "$AP")"
    [ "$BT" != other ] || refuse "btstack is not the stock file of P5092." BTSTACK_UNKNOWN
    [ "$DIO" != other ] || refuse "dio_manager is not the stock file of P5092." DIO_UNKNOWN
    [ "$BT" = stock ] || [ "$(sum_of "$STOCKDIR/btstack")" = "$STOCK_BTSTACK" ] ||
        refuse "btstack wrapper without a verified stock copy." BTSTACK_NO_STOCK
    [ "$DIO" = stock ] || [ "$(sum_of "$STOCKDIR/dio_manager")" = "$STOCK_DIO" ] ||
        refuse "dio_manager wrapper without a verified stock copy." DIO_NO_STOCK
    _apsum=$(sum_of "$AP")
    [ "$_apsum" = "$STOCK_AP" ] || [ "$_apsum" = "$(sum_of "$PAYLOAD/payload/mnt/app/eso/telephone/start-ap.sh")" ] ||
        refuse "start-ap.sh is neither stock nor this installation's." STARTAP_UNKNOWN
    _anchor=0
    for _p in $(pf_files); do file_has_line "$_p" "$PF_ANCHOR" && _anchor=1; done
    [ "$_anchor" = 1 ] || refuse "No uap0 block rule in /mnt/system/etc/pf*.conf." PF_ANCHOR
    if [ "$TESTING" != 1 ]; then
        _free=$(df -k /mnt/app 2>/dev/null | awk '$NF == "/mnt/app/" || $NF == "/mnt/app" { print $4 }')
        case "${_free:-x}" in *[!0-9]*) ;; *) [ "$_free" -ge 8192 ] || refuse "Less than 8 MB free on /mnt/app." NO_SPACE ;; esac
    fi
    rw || refuse "Cannot make /mnt/app and /mnt/system writable." MOUNT_RW

    # 3. stock copies first (twice, checked)
    mkd "$STATE/stock" && mkd "$STATE/stock/pf" && mkd "$STOCKDIR" || fail_install "Cannot create the stock copy folders." MKDIR
    if [ "$BT" = stock ]; then
        put "$APPS/btstack" "$STOCKDIR/btstack" 0755 && put "$APPS/btstack" "$STATE/stock/btstack" 0755 ||
            fail_install "Copying the stock btstack failed." COPY_BTSTACK
    elif [ "$(sum_of "$STATE/stock/btstack")" != "$STOCK_BTSTACK" ]; then
        put "$STOCKDIR/btstack" "$STATE/stock/btstack" 0755 || fail_install "Copying the stock btstack failed." COPY_BTSTACK
    fi
    if [ "$DIO" = stock ]; then
        put "$APPS/dio_manager" "$STOCKDIR/dio_manager" 0755 && put "$APPS/dio_manager" "$STATE/stock/dio_manager" 0755 ||
            fail_install "Copying the stock dio_manager failed." COPY_DIO
    elif [ "$(sum_of "$STATE/stock/dio_manager")" != "$STOCK_DIO" ]; then
        put "$STOCKDIR/dio_manager" "$STATE/stock/dio_manager" 0755 || fail_install "Copying the stock dio_manager failed." COPY_DIO
    fi
    if [ "$_apsum" = "$STOCK_AP" ] && [ "$(sum_of "$STATE/stock/start-ap.sh")" != "$STOCK_AP" ]; then
        put "$AP" "$STATE/stock/start-ap.sh" 0755 || fail_install "Copying the stock start-ap.sh failed." COPY_AP
    fi
    for _p in $(pf_files); do
        [ -f "$STATE/stock/pf/${_p##*/}" ] || [ "$(pf_state "$_p")" != none ] || put "$_p" "$STATE/stock/pf/${_p##*/}" 0644 ||
            fail_install "Copying ${_p##*/} failed." COPY_PF
    done
    { echo "version=$VERSION"; echo "date=$(date)"; } > "$STATE/installed.txt"

    # 4. /mnt/ota/wcp and the installer copy for the emergency uninstall
    mkd "$WCP" && mkd "$WCP/nv" || fail_install "Cannot create /mnt/ota/wcp." MKDIR_WCP
    while read -r _c _s _f; do
        case "$_f" in mnt/ota/wcp/*) ;; *) continue ;; esac
        _m=0755; case "$_f" in *.so|*.so.*) _m=0644 ;; esac
        put "$PAYLOAD/payload/$_f" "$ROOT/$_f" $_m || fail_install "Copying $_f failed." COPY_WCP
    done < "$PAYLOAD/payload.cksum"
    put "$0" "$STATE/wireless_install.sh" 0755 || fail_install "Saving the uninstaller failed." COPY_SELF
    # 5. flash: library, wrappers, access point script, HMI part
    put "$WCP/libbthook.so" "$ESOLIB/libbthook.so" 0644 || fail_install "Copying libbthook.so to /eso/lib failed." COPY_BTHOOK
    put "$PAYLOAD/payload/mnt/app/eso/telephone/start-ap.sh" "$AP" 0755 || fail_install "Replacing start-ap.sh failed." PUT_AP
    put "$PAYLOAD/payload/mnt/app/eso/hmi/lsd/jars/WCP.jar" "$JAR" 0644 || fail_install "Copying WCP.jar failed." PUT_JAR
    put "$PAYLOAD/btstack.wrapper.sh" "$APPS/btstack" 0755 || fail_install "Installing the btstack wrapper failed." PUT_BTSTACK
    put "$PAYLOAD/dio_manager.wrapper.sh" "$APPS/dio_manager" 0755 || fail_install "Installing the dio_manager wrapper failed." PUT_DIO
    # 6. firewall
    for _p in $(pf_files); do
        file_has_line "$_p" "$PF_ANCHOR" || { say "  pf: ${_p##*/} has no uap0 block rule - skipped"; continue; }
        pf_filter "$_p" "$_p.mmiw" add && [ "$(pf_state "$_p.mmiw")" = complete ] ||
            { [ -n "$LOG" ] && cp "$_p" "${LOG%.txt}.${_p##*/}" 2>/dev/null; rm -f "$_p.mmiw"
              fail_install "pf: cannot add the block to ${_p##*/}." PF_EDIT; }
        if ! pfctl_ok "$_p.mmiw" "$_p"; then rm -f "$_p.mmiw"; fail_install "pf: pfctl rejects the new ${_p##*/}." PF_CHECK; fi
        cat "$_p.mmiw" > "$_p" && rm -f "$_p.mmiw" || fail_install "pf: cannot write ${_p##*/}." PF_WRITE
        if [ "$(pf_state "$_p")" != complete ]; then
            [ -n "$LOG" ] && cp "$_p" "${LOG%.txt}.${_p##*/}" 2>/dev/null
            fail_install "pf: the block in ${_p##*/} did not come out complete." PF_VERIFY
        fi
        say "  pf: uap0 block in ${_p##*/}"
        if [ -d "$ROOT/mnt/app/root/carplay-altscreen" ] && has_cp_blocker "$_p" && ! file_has_line "$_p" "$V38_R"; then
            v38_add "$_p" "$_p.mmiw" && file_has_line "$_p.mmiw" "$V38_R" && pfctl_ok "$_p.mmiw" "$_p" &&
                cat "$_p.mmiw" > "$_p" && file_has_line "$_p" "$V38_R" ||
                { rm -f "$_p.mmiw"; fail_install "pf: cannot add V3.8's 6031 rule to ${_p##*/}." PF_V38; }
            rm -f "$_p.mmiw"
            grep -qx "${_p##*/}" "$STATE/v38_rule_added" 2>/dev/null || putline "${_p##*/}" >> "$STATE/v38_rule_added"
            say "  pf: V3.8's carplay0 rule for port 6031 was missing - added to ${_p##*/}"
        fi
    done
    mkd "$APPCTL" && can_create "$APPCTL/wcp_wifi_on" && can_create "$APPCTL/debug_wificp"
    ro
    result SUCCESS "Wireless CarPlay installed (BETA). REBOOT the MMI now." \
        "Then: delete the iPhone in the car and the car in the iPhone," \
        "pair again and allow CarPlay. The car's Wi-Fi must be on." \
        "Undo: 'Wireless CarPlay: UNINSTALL', or without the menu:" \
        "file MMI-Cockpit-Carplay-WIRELESS-OFF on the SD + reboot."
    echo "WIRELESS_INSTALL=DONE"
}

do_logs() {
    # SD not writable: keep the logs on the unit's flash while wireless is installed
    # ($STATE is removed by uninstall), else in RAM; the next logs run that can write
    # to the SD moves the kept ones there (saved_*)
    FALLBACK=$ROOT/tmp/mmi_wireless_logs
    [ -d "$STATE" ] && FALLBACK=$STATE/logs_saved/logs_$(date +%H%M%S 2>/dev/null || echo x)
    if [ -n "$LOG" ]; then D=${LOG%.txt}; else D=$FALLBACK; fi
    if ! mkd "$D" 2>/dev/null; then D=$FALLBACK; mkd "$D" 2>/dev/null; fi
    case "$D" in
        "$ROOT"/tmp/*|"$STATE"/*) ;;
        *) if [ -d "$STATE/logs_saved" ]; then
               for _s in "$STATE"/logs_saved/*; do
                   [ -d "$_s" ] || continue
                   mkd "$D/saved_${_s##*/}" && cp "$_s"/* "$D/saved_${_s##*/}/" 2>/dev/null &&
                       say "  earlier logs (SD was not writable then): ${D#$VOLUME/}/saved_${_s##*/}"
               done
               rm -rf "$STATE/logs_saved"
           fi ;;
    esac
    do_status
    for _f in wcpd.log wcppaird.log wcphook.log wcpstart.log bthook.log wcp_boot.log wcp_dio_up.log wcp_hmi.log \
              dio_trace.log dio_manual.log mmi_cockpit_btstack_wrapper.log mmi_cockpit_dio_wrapper.log \
              wcp_session wcp_dio_mode wcp_btmac wcp_phones wcp_ap_sta .sf_features rgi_dio.log; do
        [ -f "$ROOT/tmp/$_f" ] && tr -d '\000' < "$ROOT/tmp/$_f" > "$D/tmp_$_f" 2>/dev/null
    done
    # V3.8's own diagnostics (hook, RGI, HMI state): wired CarPlay goes through them too
    for _p in "$ROOT"/tmp/*altscreen* "$ROOT"/tmp/*carplay* "$ROOT"/tmp/mmi-* "$ROOT"/tmp/*rgi*; do
        [ -f "$_p" ] && tr -d '\000' < "$_p" > "$D/tmp_${_p##*/}" 2>/dev/null
    done
    for _p in $(pf_files); do cp "$_p" "$D/${_p##*/}" 2>/dev/null; done
    ls -l "$WCP" "$APPCTL" "$STOCKDIR" > "$D/ls.txt" 2>&1
    if [ "$TESTING" != 1 ]; then
        pidin arg 2>/dev/null | grep -E 'btstack|dio_manager|wcpd|wcppaird|mdnsd|smartphone_integrator|connectionmanager|inetd|lsd|/bin/sh' > "$D/processes.txt" 2>&1
        # unfiltered: smartphone_integrator / terminal mode lines do not match the filter below
        sloginfo 2>/dev/null | tail -1500 > "$D/sloginfo_all.txt" 2>&1
        ifconfig -a > "$D/ifconfig.txt" 2>&1
        /mnt/app/armle/sbin/uaputl sys_config 2>&1 | sed -e 's/\(passphrase *= *\).*/\1(masked)/' -e 's/\(WEP KEY_[0-9] *= *\).*/\1(masked)/' > "$D/uaputl.txt"
        /mnt/app/armle/sbin/uaputl sta_list > "$D/uaputl_sta_list.txt" 2>&1
        /mnt/app/armle/sbin/pfctl -sr > "$D/pf_loaded_rules.txt" 2>&1
        sloginfo 2>/dev/null | grep -i -E 'uap0|mlan|wlan|btstack|rfcomm|iap|carplay|dio_manager|wcp' | tail -300 > "$D/sloginfo.txt" 2>&1
    fi
    sed -e 's/\(passphrase *= *\).*/\1(masked)/' "$ROOT/tmp/uaputl_wcp.cfg" > "$D/tmp_uaputl_wcp.cfg" 2>/dev/null
    # the essentials on screen too (GEM console): readable from a photo if the SD fails
    for _f in wcp_hmi.log mmi_cockpit_dio_wrapper.log wcp_dio_up.log; do
        [ -f "$ROOT/tmp/$_f" ] || { echo "-- /tmp/$_f: none"; continue; }
        echo "-- /tmp/$_f (last lines):"; tr -d '\000' < "$ROOT/tmp/$_f" | tail -6
    done
    echo "-- dio_manager processes:"; grep dio_manager "$D/processes.txt" 2>/dev/null | head -4
    case "$D" in
        "$ROOT"/tmp/*) result DONE "SD not writable - logs in $D only (lost on reboot)." \
                           "Photograph this screen. Nothing on the unit was changed."
                       echo "WIRELESS_LOGS=DONE dir=$D sd=no" ;;
        "$STATE"/*) result DONE "SD not writable - logs kept on the unit ($D)." \
                        "They go to the SD with the next 'collect logs' that can write it." \
                        "Photograph this screen (the reason is at the top)."
                    echo "WIRELESS_LOGS=DONE dir=$D sd=no kept=yes" ;;
        *) result DONE "Logs: ${D#$VOLUME/}" "Nothing on the unit was changed."
           echo "WIRELESS_LOGS=DONE dir=${D#$VOLUME/}" ;;
    esac
}

case "$CMD" in
    status) do_status; echo "WIRELESS_STATUS=DONE" ;;
    logs) do_logs ;;
    install) do_install ;;
    uninstall)
        say "$VERSION - uninstall"
        _pfany=0; for _p in $(pf_files); do [ "$(pf_state "$_p")" = none ] || _pfany=1; done
        if [ ! -d "$STATE" ] && [ ! -d "$WCP" ] && [ "$_pfany" = 0 ] && ! has_tag "$APPS/btstack" "$TAG_BT" && ! has_tag "$APPS/dio_manager" "$TAG_DIO"; then
            result "NOTHING TO DO" "Wireless CarPlay is not installed."; echo "WIRELESS_UNINSTALL=NOT_INSTALLED"; exit 0
        fi
        rw || { result FAILED "Cannot make /mnt/app and /mnt/system writable." "Nothing was changed."; echo "WIRELESS_UNINSTALL=FAILED reason=MOUNT_RW"; exit 1; }
        FAILS=0; do_uninstall; ro
        if [ "$FAILS" = 0 ]; then
            result SUCCESS "Wireless CarPlay removed, every file is stock again." "REBOOT the MMI now."
            echo "WIRELESS_UNINSTALL=DONE"
        else
            result FAILED "$FAILS file(s) could not be put back - see the log." "Stock copies: /mnt/ota/mmi-wireless/stock and the SD."
            echo "WIRELESS_UNINSTALL=FAILED errors=$FAILS"; exit 1
        fi ;;
esac
exit 0
