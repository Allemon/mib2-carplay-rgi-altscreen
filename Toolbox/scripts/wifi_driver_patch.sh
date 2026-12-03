#!/bin/sh
PATH=${PATH:+$PATH:}/proc/boot:/armle/bin:/armle/scripts:/bin:/usr/bin:/usr/sbin:/sbin:/mnt/app/armle/bin:/mnt/app/armle/sbin:/mnt/app/armle/usr/bin:/mnt/app/armle/usr/sbin:/eso/bin:/eso/bin/apps
export PATH
# GEM (MMI-Cockpit-Carplay fork): Wi-Fi driver latency patch, EXPERIMENTAL.
#
#   wifi_driver_patch.sh install   patched Marvell 88W8787 driver (reboot afterwards)
#   wifi_driver_patch.sh restore   stock driver back (reboot afterwards)
#   wifi_driver_patch.sh status    read-only
#
# The driver is luka-dev/mib2q-carplay-rgi deploy/wifi/runtime/driver.so (GPL-3.0,
# commit a4df6964; source of the patch: wireless/driver_re/ there), byte for byte the
# file congobg's AltScreen.sh installs as "5092-full". It fixes the RX reorder window /
# expiry arithmetic and batches TX wake-ups (latency on a busy 2.4 GHz channel); it
# adds no feature. luka verified it on MHI2Q_US_AUG22_P5087; the stock driver of this
# P5092 is the very file it was built from.
#
# Safety:
#   - refuses unless the live driver is the measured stock one (or already the patched
#     one) and /sbin/io-pkt-v6-hc is the io-pkt it was built for
#   - refuses unless wireless CarPlay (this fork's btstack wrapper) is installed: that
#     wrapper gives the emergency path without the HMI or the network
#   - the stock driver is copied twice before it is replaced (next to it in
#     .../lib/dll/stock/ and to /mnt/ota/mmi-wifidrv/stock/), each copy checked; the new
#     file is written next to the driver and renamed over it (io-pkt keeps the running
#     copy mapped; the new one loads at the next boot)
#   - EMERGENCY, without the menu: a file MMI-Cockpit-Carplay-WIFIDRV-OFF in the root of
#     the SD card, then reboot (twice: the second boot loads the stock driver)
# Log: MMI-Cockpit-Carplay/logs/wireless/wifidrv_<command>_N.txt on the SD.
set -u
CMD=${1:-}
case "$CMD" in install|restore|status) ;; *) echo "usage: wifi_driver_patch.sh install|restore|status"; exit 2 ;; esac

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

NAME=devnp-mrvl_wlan-sdiorm.so
DLL=$ROOT/mnt/app/armle/lib/dll
DRV=$DLL/$NAME
COPY1=$DLL/stock/$NAME
STATE=$ROOT/mnt/ota/mmi-wifidrv
COPY2=$STATE/stock/$NAME
IOPKT=$ROOT/sbin/io-pkt-v6-hc
BTWRAP=$ROOT/mnt/app/eso/bin/apps/btstack
PAYLOAD=${VOLUME:+$VOLUME/Toolbox/carplay_alt_screen/wifi_driver/$NAME}

# POSIX cksum "crc size" (as QNX prints it)
SUM_STOCK="3675690355 418361"      # P5092 stock = luka's stock.so (sha256 d7fbf49b...)
SUM_PATCHED="521950619 484052"     # luka driver.so (sha256 47a370bc...)
SUM_IOPKT="3318228940 1299484"     # /sbin/io-pkt-v6-hc of P5092 (sha256 2f8b1ae6...)
if [ "$TESTING" = 1 ]; then
    SUM_STOCK=${WIFIDRV_TEST_STOCK:-$SUM_STOCK}
    SUM_PATCHED=${WIFIDRV_TEST_PATCHED:-$SUM_PATCHED}
    SUM_IOPKT=${WIFIDRV_TEST_IOPKT:-$SUM_IOPKT}
fi

# ---------------------------------------------------------------- output
# subshell: on QNX's sh a failed redirection on ":" ends the whole script
can_create() { ( : > "$1" ) 2>/dev/null; }
LOG=""
if [ -n "$VOLUME" ] && [ -d "$VOLUME" ]; then
    LDIR=${WIRELESS_LOG_DIR:-$VOLUME/MMI-Cockpit-Carplay/logs/wireless}
    [ -d "$LDIR" ] || mkdir -p "$LDIR" 2>/dev/null
    n=1; while [ -e "$LDIR/wifidrv_${CMD}_$n.txt" ]; do n=$((n + 1)); done
    can_create "$LDIR/wifidrv_${CMD}_$n.txt" && LOG="$LDIR/wifidrv_${CMD}_$n.txt"
fi
say() { echo "$*"; [ -n "$LOG" ] && echo "$*" >> "$LOG"; }
result() {
    say "=============================================="
    say " RESULT: $1"; shift
    for line in "$@"; do say " $line"; done
    say "=============================================="
}

sum_of() { [ -f "$1" ] || return 0; set -- $(cksum < "$1" 2>/dev/null); [ -n "${2:-}" ] && echo "$1 $2"; }
put() {   # put <src> <dst> <mode>: copy next to dst, check, rename over it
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
    mount -uw /mnt/app 2>/dev/null
    can_create "$DLL/.rwtest" && rm -f "$DLL/.rwtest"
}
ro() { sync; [ "$TESTING" = 1 ] || mount -ur /mnt/app 2>/dev/null; return 0; }
label() {   # label <crc size>
    case "$1" in
        "$SUM_STOCK") echo stock ;;
        "$SUM_PATCHED") echo patched ;;
        "") echo missing ;;
        *) echo "UNKNOWN ($1)" ;;
    esac
}
stock_copy() {   # a verified stock copy, or nothing
    if [ "$(sum_of "$COPY1")" = "$SUM_STOCK" ]; then echo "$COPY1"
    elif [ "$(sum_of "$COPY2")" = "$SUM_STOCK" ]; then echo "$COPY2"; fi
}
case "$CMD" in install) CMDU=INSTALL ;; restore) CMDU=RESTORE ;; *) CMDU=STATUS ;; esac
refuse() { result FAILED "$1" "Nothing was changed."; echo "WIFIDRV_$CMDU=REFUSED reason=$2"; exit 1; }

do_status() {
    say "Wi-Fi driver: $(label "$(sum_of "$DRV")")"
    say "io-pkt: $( [ "$(sum_of "$IOPKT")" = "$SUM_IOPKT" ] && echo "P5092 (patch target)" || echo "OTHER ($(sum_of "$IOPKT"))")"
    say "stock copies: next to the driver $( [ "$(sum_of "$COPY1")" = "$SUM_STOCK" ] && echo ok || echo none), /mnt/ota $( [ "$(sum_of "$COPY2")" = "$SUM_STOCK" ] && echo ok || echo none)"
    [ -f "$ROOT/tmp/mmi_wifidrv_changed" ] && say "changed this boot: REBOOT to load it"
    echo "WIFIDRV_STATUS=DONE driver=$(label "$(sum_of "$DRV")" | cut -d' ' -f1)"
}

do_install() {
    say "Wi-Fi driver patch (luka-dev latency, = congobg 5092-full) - install"
    [ -n "$PAYLOAD" ] && [ -f "$PAYLOAD" ] || refuse "No patched driver on the SD (Toolbox/carplay_alt_screen/wifi_driver)." no_payload
    [ "$(sum_of "$PAYLOAD")" = "$SUM_PATCHED" ] || refuse "The patched driver on the SD is damaged." payload_checksum
    [ "$(sum_of "$IOPKT")" = "$SUM_IOPKT" ] || refuse "io-pkt is not the one of P5092 - other firmware." iopkt_unknown
    grep -q "MMI-Cockpit-Carplay wireless btstack wrapper" "$BTWRAP" 2>/dev/null ||
        refuse "Install Wireless CarPlay first (its btstack wrapper gives the emergency undo)." no_wireless
    CUR=$(label "$(sum_of "$DRV")")
    say "  live driver: $CUR"
    case "$CUR" in
        stock) ;;
        patched) [ -n "$(stock_copy)" ] || refuse "Driver already patched but no verified stock copy exists." no_stock_copy ;;
        *) refuse "The live driver is neither stock nor this patch." driver_unknown ;;
    esac
    rw || refuse "Cannot make /mnt/app writable." mount_rw
    mkd "$DLL/stock" && mkd "$STATE/stock" || { ro; refuse "Cannot create the stock copy folders." mkdir; }
    if [ "$CUR" = stock ]; then
        SRC=$DRV
    else
        SRC=$(stock_copy)
    fi
    [ "$(sum_of "$COPY1")" = "$SUM_STOCK" ] || put "$SRC" "$COPY1" 0755 || { ro; refuse "Copying the stock driver failed." copy1; }
    [ "$(sum_of "$COPY2")" = "$SUM_STOCK" ] || put "$SRC" "$COPY2" 0755 || { ro; refuse "Copying the stock driver to /mnt/ota failed." copy2; }
    put "$0" "$STATE/wifi_driver_patch.sh" 0755 || { ro; refuse "Saving the restore script failed." copy_self; }
    if [ "$CUR" != patched ]; then
        if ! put "$PAYLOAD" "$DRV" 0755; then
            # the rename either happened or not: make sure the stock file is live
            [ "$(sum_of "$DRV")" = "$SUM_STOCK" ] || put "$COPY1" "$DRV" 0755
            ro
            result FAILED "Writing the patched driver failed." "Live driver now: $(label "$(sum_of "$DRV")")."
            echo "WIFIDRV_INSTALL=FAILED reason=PUT"; exit 1
        fi
        ( : > "$ROOT/tmp/mmi_wifidrv_changed" ) 2>/dev/null
    fi
    ro
    result SUCCESS "Patched Wi-Fi driver installed. REBOOT the MMI to load it." \
        "Undo: 'Wi-Fi driver patch: RESTORE', or without the menu:" \
        "file MMI-Cockpit-Carplay-WIFIDRV-OFF on the SD + reboot twice."
    echo "WIFIDRV_INSTALL=DONE"
}

do_restore() {
    say "Wi-Fi driver patch - restore"
    CUR=$(label "$(sum_of "$DRV")")
    say "  live driver: $CUR"
    if [ "$CUR" = stock ]; then
        rw && { rm -f "$COPY1"; rmdir "$DLL/stock" 2>/dev/null; rm -rf "$STATE"; ro; }
        result "NOTHING TO DO" "The stock driver is in place."
        echo "WIFIDRV_RESTORE=NOT_PATCHED"; exit 0
    fi
    SRC=$(stock_copy)
    [ -n "$SRC" ] || { result FAILED "No verified stock copy (/mnt/app/armle/lib/dll/stock, /mnt/ota/mmi-wifidrv/stock)." \
                       "Copy MMI-Cockpit-Carplay/backup/wireless-stock/mnt_app_armle_lib_dll_$NAME.* from the SD by hand."
                       echo "WIFIDRV_RESTORE=FAILED reason=NO_STOCK_COPY"; exit 1; }
    rw || { result FAILED "Cannot make /mnt/app writable." "Nothing was changed."; echo "WIFIDRV_RESTORE=FAILED reason=MOUNT_RW"; exit 1; }
    if put "$SRC" "$DRV" 0755 && [ "$(sum_of "$DRV")" = "$SUM_STOCK" ]; then
        rm -f "$COPY1"; rmdir "$DLL/stock" 2>/dev/null
        rm -rf "$STATE"
        ( : > "$ROOT/tmp/mmi_wifidrv_changed" ) 2>/dev/null
        ro
        result SUCCESS "Stock Wi-Fi driver back. REBOOT the MMI to load it."
        echo "WIFIDRV_RESTORE=DONE"
    else
        ro
        result FAILED "Writing the stock driver failed." "Live driver now: $(label "$(sum_of "$DRV")")."
        echo "WIFIDRV_RESTORE=FAILED reason=PUT"; exit 1
    fi
}

case "$CMD" in
    status) do_status ;;
    install) do_install ;;
    restore) do_restore ;;
esac
exit 0
