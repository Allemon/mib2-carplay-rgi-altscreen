#!/bin/sh
PATH=${PATH:+$PATH:}/proc/boot:/armle/bin:/armle/scripts:/bin:/usr/bin:/usr/sbin:/sbin:/mnt/app/armle/bin:/mnt/app/armle/sbin:/mnt/app/armle/usr/bin:/mnt/app/armle/usr/sbin:/eso/bin:/eso/bin/apps
export PATH
# GEM (MMI-Cockpit-Carplay fork): "Wireless CarPlay: readiness check (read-only)".
# Answers, before anything is installed, whether this unit matches what the native
# wireless CarPlay of congobg/MHI2Q_WiFi_CarPlay and the Wi-Fi driver patch of
# luka-dev/mib2q-carplay-rgi were built for:
#   - checksums of the Wi-Fi driver, io-pkt, dio_manager, btstack, libairplay, gal
#     against the values both projects publish (POSIX cksum: "crc size")
#   - whether a file is a stock binary or a shell wrapper of some mod
#   - Wi-Fi access point, Bluetooth, MFi bus, sshd, free space, mods already present
# It changes NOTHING on the unit: no mount -uw, no writes outside the SD card.
# On the SD it writes the report to MMI-Cockpit-Carplay/logs/wireless/ and copies the
# stock files to MMI-Cockpit-Carplay/backup/wireless-stock/<name>.<crc> (a copy that
# is already there is kept), so a later install always has the originals on hand.
set -u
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

result(){
    echo "=============================================="
    echo " RESULT: $1"
    shift
    for line in "$@"; do echo " $line"; done
    echo "=============================================="
}

[ -n "$VOLUME" ] && [ -d "$VOLUME" ] || {
    result FAILED "No SD card with a Toolbox folder was found." "Insert the card and try again."
    echo "WIRELESS_CHECK=FAILED reason=NO_SD"
    exit 1
}
LOG_DIR="$VOLUME/MMI-Cockpit-Carplay/logs/wireless"
BAK_DIR="$VOLUME/MMI-Cockpit-Carplay/backup/wireless-stock"
for d in "$LOG_DIR" "$BAK_DIR"; do
    [ -d "$d" ] || mkdir -p "$d" 2>/dev/null || {
        result FAILED "Cannot create ${d#$VOLUME/} on the SD." "Check that the card is not write-protected."
        echo "WIRELESS_CHECK=FAILED reason=MKDIR"
        exit 1
    }
done
n=1
while [ -e "$LOG_DIR/check_$n.txt" ]; do n=$((n + 1)); done
REPORT="$LOG_DIR/check_$n.txt"
: > "$REPORT" || { result FAILED "Cannot write the report to the SD."; echo "WIRELESS_CHECK=FAILED reason=WRITE"; exit 1; }

say() { echo "$*" >> "$REPORT"; }
section() { say ""; say "== $*"; }

# Known checksums ("crc size"), published by congobg (AltScreen.sh WIFI_KNOWN, docs)
# and luka-dev (deploy/wifi/runtime), plus this owner's own 5092 backup.
known_label() {   # known_label <what> "<crc> <size>"
    case "$1:$2" in
        wifi:"3675690355 418361") echo "STOCK_5092 (luka/congobg patch is built for it)" ;;
        wifi:"521950619 484052")  echo "PATCHED_FULL (luka-dev latency driver, = congobg 5092-full)" ;;
        wifi:"662303204 421788")  echo "STOCK_3638" ;;
        wifi:"836483370 483956"|wifi:"2413324127 421788") echo "PATCHED_3638 (congobg)" ;;
        iopkt:"3318228940 1299484") echo "IOPKT_5092 (patch target)" ;;
        iopkt:"550038311 1293819")  echo "IOPKT_3638" ;;
        dio:"1446556070 691203")  echo "STOCK_5092 (in congobg's table)" ;;
        dio:2268931283\ *)        echo "STOCK_3638 (in congobg's table)" ;;
        airplay:"3791488696 763420") echo "STOCK_5092 (owner backup)" ;;
        airplay:"2295309441 753372") echo "STOCK_3638" ;;
        gal:"2839327272 1405891") echo "STOCK_5092" ;;
        gal:"3670834165 1389617") echo "STOCK_3638" ;;
        *) echo "UNKNOWN" ;;
    esac
}

sum_of() {   # "crc size" of a file, empty if missing
    [ -f "$1" ] || return 0
    set -- $(cksum < "$1" 2>/dev/null)
    [ -n "${2:-}" ] && echo "$1 $2"
}

kind_of() {   # ELF | SCRIPT(<first line>) | DATA
    first=""
    IFS= read -r first < "$1" 2>/dev/null || true
    case "$first" in
        "#!"*) echo "SCRIPT" ;;
        ?ELF*) echo "ELF" ;;
        *) echo "DATA" ;;
    esac
}

backup() {   # backup <file> <crc> : copy to the SD once per checksum
    _b="$BAK_DIR/$(echo "${1#$ROOT}" | sed 's:^/::; s:/:_:g').$2"
    if [ -f "$_b" ]; then
        say "   backup: kept ${_b#$VOLUME/}"
    elif cp "$1" "$_b.part" 2>/dev/null && mv -f "$_b.part" "$_b"; then
        say "   backup: ${_b#$VOLUME/}"
    else
        rm -f "$_b.part" 2>/dev/null
        say "   backup: FAILED"
        BACKUP_FAIL=$((BACKUP_FAIL + 1))
    fi
}

BACKUP_FAIL=0
check_file() {   # check_file <what> <path> ; sets LAST_LABEL
    LAST_LABEL=MISSING
    f="$ROOT$2"
    if [ ! -f "$f" ]; then
        say "$1 $2: MISSING"
        echo "WCHECK $1 path=$2 state=MISSING" >> "$REPORT"
        return 0
    fi
    s=$(sum_of "$f"); k=$(kind_of "$f")
    LAST_LABEL=$(known_label "$1" "$s")
    say "$1 $2: cksum=\"$s\" kind=$k known=$LAST_LABEL"
    echo "WCHECK $1 path=$2 cksum=${s% *} size=${s#* } kind=$k known=${LAST_LABEL%% *}" >> "$REPORT"
    if [ "$k" = SCRIPT ]; then
        say "   wrapper of a mod, first lines:"
        sed -n '1,6p' "$f" 2>/dev/null | sed 's/^/   | /' >> "$REPORT"
    fi
    backup "$f" "${s% *}"
}

say "MMI-Cockpit-Carplay wireless CarPlay readiness check (read-only)"
say "date: $(date 2>/dev/null)"
for v in /dev/shmem/version.txt /net/mmx/dev/shmem/version.txt /net/rcc/dev/shmem/version.txt; do
    if [ -f "$ROOT$v" ]; then
        section "version ($v)"
        sed -n '1,25p' "$ROOT$v" >> "$REPORT" 2>/dev/null
        break
    fi
done

section "files"
check_file wifi /mnt/app/armle/lib/dll/devnp-mrvl_wlan-sdiorm.so;  WIFI=$LAST_LABEL
check_file iopkt /sbin/io-pkt-v6-hc;                              IOPKT=$LAST_LABEL
check_file dio /eso/bin/apps/dio_manager;                         DIO=$LAST_LABEL
[ "$ROOT/eso/bin/apps/dio_manager" -ef "$ROOT/mnt/app/eso/bin/apps/dio_manager" ] 2>/dev/null ||
    check_file dio /mnt/app/eso/bin/apps/dio_manager
check_file btstack /eso/bin/apps/btstack
check_file airplay /eso/lib/libairplay.so
check_file gal /eso/bin/apps/gal
check_file si /eso/bin/apps/smartphone_integrator
check_file servicemgr /mnt/app/eso/bin/servicemgrmibhigh
check_file startap /eso/telephone/start-ap.sh
check_file lsd /mnt/app/eso/hmi/lsd/lsd.sh
check_file usblauncher /etc/usblauncher.lua
check_file connectivity /etc/eso/production/connectivity.json
check_file sijson /mnt/system/etc/eso/production/smartphone_integrator.json
check_file diojson /mnt/system/etc/eso/production/dio_manager.json
for pf in "$ROOT"/mnt/system/etc/pf.conf "$ROOT"/mnt/system/etc/pf.*.conf; do
    [ -f "$pf" ] && check_file pf "${pf#$ROOT}"
done
for t in mdnsd uaputl; do
    p="/mnt/app/armle/usr/sbin/$t"; [ "$t" = uaputl ] && p="/mnt/app/armle/sbin/$t"
    if [ -f "$ROOT$p" ]; then say "tool $p: present"; else say "tool $p: MISSING"; fi
done

section "mods already on the unit"
MODS=""
mod() { if [ -e "$ROOT$2" ]; then say "$1: PRESENT ($2)"; MODS="$MODS $1"; else say "$1: none"; fi; }
mod congobg_tree /mnt/ota/altscreen
mod congobg_wcp /mnt/ota/wcp
mod congobg_hook /mnt/app/eso/bin/servicemgrmibhigh.orig
mod congobg_stock_copies /mnt/app/eso/bin/apps/stock
mod luka_wifi_backup /mnt/app/armle/lib/dll/devnp-mrvl_wlan-sdiorm.so.carplay-stock
mod wifi_stock_copy /mnt/app/armle/lib/dll/stock/devnp-mrvl_wlan-sdiorm.so
mod v38_runtime /mnt/app/root/carplay-altscreen
mod v38_jar /mnt/app/eso/hmi/lsd/jars/carplay_hook.jar
if grep -q 'LD_PRELOAD=' "$ROOT/mnt/system/etc/eso/production/smartphone_integrator.json" 2>/dev/null; then
    say "smartphone_integrator.json LD_PRELOAD lines:"
    # (QNX grep has no -o: cut each LD_PRELOAD value out with sed)
    grep 'LD_PRELOAD=' "$ROOT/mnt/system/etc/eso/production/smartphone_integrator.json" |
        sed 's/.*"LD_PRELOAD=\([^"]*\)".*/   LD_PRELOAD=\1/' >> "$REPORT"
fi
SSHD=no
[ -f "$ROOT/mnt/app/eso/hmi/engdefs/scripts/ssh/usr/sbin/sshd" ] && SSHD=installed
# MIB Toolbox's sshd_install.sh starts sshd from inetd: no sshd process until someone connects
grep -q '^ssh .*start_sshd' "$ROOT/mnt/system/etc/inetd.conf" 2>/dev/null && SSHD="$SSHD,inetd"
say "sshd: $SSHD"
MFI=no
ls "$ROOT"/dev/i2c8 >/dev/null 2>&1 && MFI=yes
say "MFi bus /dev/i2c8 (wcp-boot waits for it): $MFI"

if [ "$TESTING" = 1 ]; then
    section "live probes: skipped (testing mode)"
else
    probe() {   # probe <title> <command...>: read-only commands only
        section "$1"; shift
        if command -v "$1" >/dev/null 2>&1 || [ -x "$1" ]; then
            # secrets stay off the card: Wi-Fi passphrase / keys are masked
            "$@" 2>&1 | sed -e 's/\(passphrase *= *\).*/\1(masked)/' -e 's/\(WEP KEY_[0-9] *= *\).*/\1(masked)/' >> "$REPORT"
        else
            say "(no $1)"
        fi
    }
    probe "interfaces" ifconfig -a
    probe "access point (uaputl sys_config)" /mnt/app/armle/sbin/uaputl sys_config
    probe "free space" df -k /mnt/app /mnt/ota /mnt/system
    section "processes"
    pidin arg 2>/dev/null | grep -E 'io-pkt|btstack|dio_manager|smartphone_integrator|mdnsd|connectionmanager|sshd|wcpd|wcppaird|aawd|servicemgr' >> "$REPORT" 2>&1
    case " $(pidin arg 2>/dev/null | grep -c '[s]shd') " in " 0 ") ;; *) SSHD="$SSHD,running" ;; esac
    section "driver mapped by io-pkt"
    pidin -p io-pkt-v6-hc mem 2>/dev/null | grep -i -E 'devnp|mrvl' >> "$REPORT" 2>&1
    section "sloginfo (Wi-Fi / Bluetooth, last lines)"
    sloginfo 2>/dev/null | grep -i -E 'uap0|mlan|mrvl|wlan|btstack|rfcomm' | tail -40 >> "$REPORT" 2>&1
fi

# Verdict
DRIVER_OK=NO
case "$WIFI" in STOCK_5092*|PATCHED_FULL*) DRIVER_OK=YES ;; esac
case "$IOPKT" in IOPKT_5092*) ;; *) DRIVER_OK=NO ;; esac
DIO_OK=NO
case "$DIO" in STOCK_5092*|STOCK_3638*) DIO_OK=YES ;; esac

section "summary"
say "wifi_driver=$WIFI"
say "io_pkt=$IOPKT"
say "dio_manager=$DIO"
say "driver_patch_fits=$DRIVER_OK dio_manager_in_congobg_table=$DIO_OK sshd=$SSHD mfi_bus=$MFI mods=$(echo ${MODS:-none} | sed 's/ /,/g') backup_failures=$BACKUP_FAIL"
echo "WIRELESS_CHECK=DONE driver_patch_fits=$DRIVER_OK dio_known=$DIO_OK sshd=$SSHD mods=$(echo ${MODS:-none} | sed 's/ /,/g') report=${REPORT#$VOLUME/}" >> "$REPORT"

if [ "$BACKUP_FAIL" -gt 0 ]; then
    result "DONE, BACKUP INCOMPLETE" "Report: ${REPORT#$VOLUME/}" "$BACKUP_FAIL stock file(s) were not copied to the SD." "Free space on the card and run it again."
else
    result DONE "Report: ${REPORT#$VOLUME/}" "Wi-Fi driver: ${WIFI%% *}" "Driver patch fits: $DRIVER_OK" "dio_manager known: $DIO_OK" "SSH: $SSHD" "Nothing on the unit was changed."
fi
echo "WIRELESS_CHECK=DONE driver_patch_fits=$DRIVER_OK dio_known=$DIO_OK sshd=$SSHD report=${REPORT#$VOLUME/}"
exit 0
