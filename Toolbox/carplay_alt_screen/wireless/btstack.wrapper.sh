#!/bin/sh
# MMI-Cockpit-Carplay wireless btstack wrapper
#
# Sits at /mnt/app/eso/bin/apps/btstack; the stock binary is kept as
# /mnt/app/eso/bin/apps/stock/btstack (same file name: the process is still called
# btstack for pidin / slay / reset_bt.sh). The connectivity launcher starts it; exec
# keeps the pid, so its health checks talk to btstack itself.
#
# It runs the STOCK btstack with libbthook.so (congobg/MHI2Q_WiFi_CarPlay) preloaded:
# iAP2 RFCOMM channel, iAP2 + CarPlay SDP records, bridge to wcpd. libbthook leaves an
# unknown btstack build stock by itself. The library is taken from /mnt/app/eso/lib
# (= /eso/lib) first: btstack starts early, possibly before /mnt/ota is mounted.
#
# Once per boot, in the background (btstack itself starts at once):
#   - /tmp/.sf_features = "v3 wcp" for congobg's WCP.jar / librgi_hook (only the
#     wireless part of their mod is installed here)
#   - EMERGENCY UNINSTALL: a file named MMI-Cockpit-Carplay-WIRELESS-OFF in the root of
#     the SD card or USB stick (looked for during the first 3 minutes) runs
#     "wireless_install.sh uninstall" from /mnt/ota/mmi-wireless and renames the file
#     to ...-WIRELESS-OFF.done. Works without the HMI (no green menu needed).
#   - EMERGENCY DRIVER RESTORE: a file MMI-Cockpit-Carplay-WIFIDRV-OFF (same places, same
#     time) runs "wifi_driver_patch.sh restore" from /mnt/ota/mmi-wifidrv (stock Wi-Fi
#     driver from the next boot on) and renames the file to ...-WIFIDRV-OFF.done
#   - the wireless CarPlay daemons (wcp-boot.sh start) once /mnt/ota is mounted
#
# Switches (/mnt/ota/app, same names as congobg's):
#   bthook_off   btstack runs stock (library not loaded), daemons not started
#   wcp_noboot   library loaded, daemons not started at boot
# Log: /tmp/mmi_cockpit_btstack_wrapper.log (RAM).
#
# Host test: ALTSCREEN_CHAIN_TESTING=1 ALTSCREEN_CHAIN_ROOT=/tmp/... maps the paths,
# BTSTACK_WRAPPER_DRYRUN=1 prints the exec line, BTSTACK_WRAPPER_FOREGROUND=1 runs the
# boot part in the foreground, BTSTACK_WRAPPER_WAIT=<s> shortens its waits.
set -u
ROOT=""
if [ "${ALTSCREEN_CHAIN_TESTING:-0}" = 1 ]; then
    ROOT=${ALTSCREEN_CHAIN_ROOT:-}
    case "$ROOT" in /tmp/*|/var/tmp/*) ;; *) echo "btstack wrapper: invalid ALTSCREEN_CHAIN_ROOT" >&2; exit 2 ;; esac
fi
STOCK=$ROOT/mnt/app/eso/bin/apps/stock/btstack
LIB=/mnt/app/eso/lib/libbthook.so      # = /eso/lib; /mnt/app holds btstack itself, so it is mounted
[ -f "$ROOT$LIB" ] || LIB=/mnt/ota/wcp/libbthook.so
STATE=$ROOT/mnt/ota/mmi-wireless
APP=$ROOT/mnt/ota/app
L=$ROOT/tmp/mmi_cockpit_btstack_wrapper.log
WAIT=${BTSTACK_WRAPPER_WAIT:-180}
TRIGGER=MMI-Cockpit-Carplay-WIRELESS-OFF
TRIGGER_WD=MMI-Cockpit-Carplay-WIFIDRV-OFF

log() { echo "`date` $*" >> "$L" 2>/dev/null; }

first=""
[ -f "$STOCK" ] && { IFS= read -r first < "$STOCK" 2>/dev/null || true; }
case "$first" in
    ?ELF*) ;;
    *) log "!! $STOCK is missing or not the stock binary"
       # never leave the car without Bluetooth: the saved copy of the installer state
       [ -f "$STATE/stock/btstack" ] && STOCK=$STATE/stock/btstack && log "using $STOCK" ;;
esac

sd_roots() {
    for r in /net/mmx/fs/sda0 /net/mmx/fs/sda1 /net/mmx/fs/sdb0 /net/mmx/fs/sdb1 \
             /fs/sda0 /fs/sda1 /fs/sdb0 /fs/sdb1 /fs/usb0 /fs/usb1; do
        echo "$ROOT$r"
    done
}

boot_part() {
    unset LD_PRELOAD                      # (an empty LD_PRELOAD would stop programs)
    echo "v3 wcp" > "$ROOT/tmp/.sf_features" 2>/dev/null
    i=0; off=""; offwd=""; wd_done=""
    while [ $i -lt "$WAIT" ]; do
        for r in $(sd_roots); do
            [ -z "$offwd" ] && [ -f "$r/$TRIGGER_WD" ] && offwd=$r
            if [ -f "$r/$TRIGGER" ]; then off=$r; break; fi
        done
        if [ -n "$offwd" ] && [ -z "$wd_done" ]; then
            wd_done=1
            log "EMERGENCY: $offwd/$TRIGGER_WD found - stock Wi-Fi driver back"
            D=$ROOT/mnt/ota/mmi-wifidrv/wifi_driver_patch.sh
            if [ -f "$D" ]; then
                WIRELESS_LOG_DIR="$offwd" /bin/sh "$D" restore > "$offwd/$TRIGGER_WD.log" 2>&1
                log "driver restore finished rc=$? (log on the card: $TRIGGER_WD.log)"
            else
                echo "wifi_driver_patch.sh not found in /mnt/ota/mmi-wifidrv" > "$offwd/$TRIGGER_WD.log"
            fi
            mv -f "$offwd/$TRIGGER_WD" "$offwd/$TRIGGER_WD.done" 2>/dev/null
        fi
        [ -n "$off" ] && break
        # the daemons start as soon as /mnt/ota is there; the trigger is still
        # looked for until $WAIT (an SD card may be mounted later)
        if [ ! -f "$ROOT/tmp/wcp_boot_started" ] && [ -f "$ROOT/mnt/ota/wcp/wcp-boot.sh" ] &&
           [ ! -f "$APP/bthook_off" ] && [ ! -f "$APP/wcp_noboot" ]; then
            : > "$ROOT/tmp/wcp_boot_started"
            log "starting the wireless CarPlay daemons"
            # in the background: wcp-boot.sh waits up to 90 s for the MFi bus
            if [ -n "$ROOT" ]; then echo "WCP_BOOT start" >> "$L"; else ( /bin/sh /mnt/ota/wcp/wcp-boot.sh start ) & fi
        fi
        sleep 1; i=$((i + 1))
    done
    [ -n "$off" ] || return 0
    log "EMERGENCY: $off/$TRIGGER found - uninstalling wireless CarPlay"
    [ -n "$ROOT" ] || /bin/sh /mnt/ota/wcp/wcp-boot.sh stop > /dev/null 2>&1
    U=$STATE/wireless_install.sh
    if [ -f "$U" ]; then
        WIRELESS_LOG_DIR="$off" /bin/sh "$U" uninstall > "$off/$TRIGGER.log" 2>&1
        log "uninstall finished rc=$? (log on the card: $TRIGGER.log)"
    else
        log "!! $U missing - nothing uninstalled"
        echo "wireless_install.sh not found in /mnt/ota/mmi-wireless" > "$off/$TRIGGER.log"
    fi
    mv -f "$off/$TRIGGER" "$off/$TRIGGER.done" 2>/dev/null
}

if [ ! -f "$ROOT/tmp/mmi_wireless_boot_once" ]; then
    : > "$ROOT/tmp/mmi_wireless_boot_once"
    if [ "${BTSTACK_WRAPPER_FOREGROUND:-0}" = 1 ]; then
        boot_part
    else
        ( boot_part ) < /dev/null > /dev/null 2>&1 &
    fi
fi

PRE=""
if [ -f "$ROOT$LIB" ] && [ ! -f "$APP/bthook_off" ] && [ ! -f "$ROOT/tmp/bthook_off" ]; then
    PRE="$LIB${LD_PRELOAD:+:$LD_PRELOAD}"
fi
log "pid=$$ exec $STOCK LD_PRELOAD=${PRE:-${LD_PRELOAD:-}}"
if [ "${BTSTACK_WRAPPER_DRYRUN:-0}" = 1 ]; then
    echo "BTSTACK_WRAPPER real=$STOCK LD_PRELOAD=${PRE:-${LD_PRELOAD:-}} args=$*"
    exit 0
fi
if [ -n "$PRE" ]; then
    LD_PRELOAD=$PRE exec "$STOCK" ${1+"$@"}
fi
exec "$STOCK" ${1+"$@"}
