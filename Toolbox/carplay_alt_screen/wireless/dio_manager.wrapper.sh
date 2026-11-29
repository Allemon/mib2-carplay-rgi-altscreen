#!/bin/sh
# MMI-Cockpit-Carplay wireless dio_manager wrapper
#
# Sits at /mnt/app/eso/bin/apps/dio_manager (the stock binary is kept as
# /mnt/app/eso/bin/apps/stock/dio_manager: same file name, so the process is still
# called dio_manager for pidin / slay and for our hook's process check). Two callers:
#
#   smartphone_integrator  a USB iPhone. It passes the "carplay" envs of
#                          smartphone_integrator.json, including V3.8's LD_PRELOAD;
#                          the hook strips that from this shell, so V3.8's list is read
#                          from the json again (see MODE=usb): USB CarPlay runs as
#                          without wireless.
#   dio-up.sh (wcpd)       a Bluetooth iPhone, WCP_DIO_WIRELESS=1. LD_PRELOAD is built
#                          here, in this order:
#                            1. V3.8's libraries (the same list smartphone_integrator.json
#                               gives the USB instance): libcarplay_altscreen.so (cluster
#                               map, stream 111), libcarplay_rgi_meta.so (route guidance)
#                            2. librgi_hook.so of congobg/MHI2Q_WiFi_CarPlay with only
#                               its "wcp" module (Identify of the iAP2 session inside
#                               CarPlay, the phone's Wi-Fi requests)
#                            3. libwcpstart.so (congobg): encryption, audio, keep-alive
#                          Ours must come first: libcarplay_altscreen.so and libwcpstart.so
#                          both export AirPlayReceiverSession{Setup,Start,TearDown,
#                          PlatformControl} and send/recv/write/close; ours calls the
#                          next definition (RTLD_NEXT), so libwcpstart still sees every
#                          call and the plaintext before it encrypts. The other order
#                          would make our libairplay redirects refuse to install.
#
# One dio_manager at a time, USB wins (as congobg's wrapper and a factory unit do): a
# wireless instance still running when a USB phone comes is stopped first.
# /tmp/wcp_dio_mode tells wcpd which kind runs ("usb <pid>" / "wireless <pid>"; exec
# keeps the pid).
#
# Switches:
#   /mnt/app/root/carplay-altscreen/state/wireless-cluster.off
#        wireless session without V3.8's libraries (no cluster map / RGI over
#        Wi-Fi), to tell a chain problem from a wireless problem
#   /tmp/wcp_dio_off, /mnt/ota/app/wcp_off are honoured by dio-up.sh / wcpd
# Log: /tmp/mmi_cockpit_dio_wrapper.log (RAM).
#
# Host test: ALTSCREEN_CHAIN_TESTING=1 ALTSCREEN_CHAIN_ROOT=/tmp/... maps every path
# under that root, and DIO_WRAPPER_DRYRUN=1 prints the exec line instead of running it.
set -u
ROOT=""
if [ "${ALTSCREEN_CHAIN_TESTING:-0}" = 1 ]; then
    ROOT=${ALTSCREEN_CHAIN_ROOT:-}
    case "$ROOT" in /tmp/*|/var/tmp/*) ;; *) echo "dio wrapper: invalid ALTSCREEN_CHAIN_ROOT" >&2; exit 2 ;; esac
fi
REAL=${DIO_WRAPPER_REAL:-$ROOT/mnt/app/eso/bin/apps/stock/dio_manager}
SI_JSON=$ROOT/mnt/system/etc/eso/production/smartphone_integrator.json
V38=/mnt/app/root/carplay-altscreen
WCP_DIR=${WCP_DIR:-/mnt/ota/wcp}
RGI_HOOK=$WCP_DIR/librgi_hook.so
WCPSTART=$WCP_DIR/libwcpstart.so
L=$ROOT/tmp/mmi_cockpit_dio_wrapper.log

log() { echo "`date` $*" >> "$L" 2>/dev/null; }

# Never exec ourselves or another wrapper: the stock binary must be an ELF file.
first=""
[ -f "$REAL" ] && { IFS= read -r first < "$REAL" 2>/dev/null || true; }
case "$first" in
    ?ELF*) ;;
    *) log "!! $REAL is missing or not the stock binary - not starting"; exit 1 ;;
esac

# V3.8's preload list, as smartphone_integrator.json gives it to the USB instance:
# the first LD_PRELOAD in the "carplay" block. Empty if V3.8 is not installed.
v38_preload() {
    [ -f "$SI_JSON" ] || return 0
    awk '
        /"carplay"[ \t]*:[ \t]*\{/ { inblk = 1 }
        inblk && /LD_PRELOAD=/ {
            s = $0; sub(/.*LD_PRELOAD=/, "", s); sub(/".*/, "", s); print s; exit
        }
        inblk && /^[ \t]*\}/ { exit }
    ' "$SI_JSON" 2>/dev/null
}

# keep only entries whose file exists (an empty LD_PRELOAD entry stops programs)
existing() {
    _out=""
    _old_ifs=$IFS; IFS=:
    for _p in $1; do
        [ -n "$_p" ] && [ -f "$ROOT$_p" ] && _out=${_out:+$_out:}$_p
    done
    IFS=$_old_ifs
    echo "$_out"
}

if [ "${WCP_DIO_WIRELESS:-0}" = 1 ]; then
    MODE=wireless
    PRE=""
    if [ -f "$ROOT$V38/state/wireless-cluster.off" ]; then
        log "wireless: V3.8 libraries left out (wireless-cluster.off)"
    else
        PRE=$(existing "$(v38_preload)")
        [ -n "$PRE" ] || log "wireless: no V3.8 preload in smartphone_integrator.json - starting without the cluster map"
    fi
    if [ -f "$ROOT$RGI_HOOK" ]; then
        PRE=${PRE:+$PRE:}$RGI_HOOK
        RGI_MODULES=wcp
        export RGI_MODULES
    else
        log "!! wireless: $RGI_HOOK missing - the iPhone will not accept the in-session iAP2"
    fi
    if [ -f "$ROOT$WCPSTART" ]; then
        PRE=${PRE:+$PRE:}$WCPSTART
    else
        log "!! wireless: $WCPSTART missing - no wireless session possible"
    fi
    if [ -n "$PRE" ]; then LD_PRELOAD=$PRE; export LD_PRELOAD; else unset LD_PRELOAD; fi
else
    MODE=usb
    # USB: smartphone_integrator's LD_PRELOAD, but taken again from its json. V3.8's hook is
    # loaded into this /bin/sh by that LD_PRELOAD and removes its own libraries from the
    # variable in every process it lands in (so the helpers it spawns do not inherit it) -
    # this shell included: the car started dio_manager with "LD_PRELOAD=" (2026-11-29).
    PRE=$(existing "$(v38_preload)")
    _old_ifs=$IFS; IFS=:
    for _p in ${LD_PRELOAD:-}; do
        case ":$PRE:" in *":$_p:"*) ;; *) [ -n "$_p" ] && PRE=${PRE:+$PRE:}$_p ;; esac
    done
    IFS=$_old_ifs
    if [ -n "$PRE" ]; then LD_PRELOAD=$PRE; export LD_PRELOAD; else unset LD_PRELOAD; fi
    if [ -f "$ROOT/tmp/wcp_dio_mode" ]; then
        read WCP_OLD WCP_OLDPID < "$ROOT/tmp/wcp_dio_mode"
        if [ "$WCP_OLD" = wireless ] && [ -n "${WCP_OLDPID:-}" ] && kill -0 "$WCP_OLDPID" 2>/dev/null; then
            log "USB phone: stopping the wireless dio_manager (pid $WCP_OLDPID)"
            kill "$WCP_OLDPID" 2>/dev/null
            # at most 3 s, then SIGKILL: smartphone_integrator gives the whole start 10 s
            i=0
            while kill -0 "$WCP_OLDPID" 2>/dev/null && [ $i -lt 3 ]; do sleep 1; i=$((i + 1)); done
            kill -9 "$WCP_OLDPID" 2>/dev/null
            kill -0 "$WCP_OLDPID" 2>/dev/null && sleep 1
            rm -f "$ROOT/tmp/wcp_dio_ready" "$ROOT/tmp/wcp_go"
            printf 'state=DISCONNECTED\nname=iPhone\nmac=\nip=\nsince=0\n' > "$ROOT/tmp/wcp_session"
        fi
    fi
fi
echo "$MODE $$" > "$ROOT/tmp/wcp_dio_mode" 2>/dev/null
log "pid=$$ mode=$MODE exec $REAL LD_PRELOAD=${LD_PRELOAD:-} RGI_MODULES=${RGI_MODULES:-}"

if [ "${DIO_WRAPPER_DRYRUN:-0}" = 1 ]; then
    echo "DIO_WRAPPER mode=$MODE real=$REAL LD_PRELOAD=${LD_PRELOAD:-} RGI_MODULES=${RGI_MODULES:-} args=$*"
    exit 0
fi
cd /mnt/app/eso/bin/apps 2>/dev/null
# ${1+"$@"}, not "$@": with set -u, QNX's sh stops at an empty "$@" ("@: parameter not
# set") - dio_manager never started, wired or wireless (car, 2026-11-29)
exec "$REAL" ${1+"$@"}
