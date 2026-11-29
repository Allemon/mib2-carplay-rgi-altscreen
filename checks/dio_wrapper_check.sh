#!/bin/bash
# Host check of the wireless dio_manager wrapper (Toolbox/carplay_alt_screen/wireless/
# dio_manager.wrapper.sh) in testing mode: device root under /tmp, exec replaced by a
# printed line (DIO_WRAPPER_DRYRUN=1). Run by scripts/run_checks.sh.
set -u
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
W="${DIO_WRAPPER:-$PROJECT_DIR/Toolbox/carplay_alt_screen/wireless/dio_manager.wrapper.sh}"
SH="${DIO_WRAPPER_SHELL:-sh}"   # QNX runs it with pdksh; ksh is the nearest on a host
ROOT=$(mktemp -d /tmp/mmi-dio-wrapper.XXXXXX)
SLEEPER=""
trap '[ -n "$SLEEPER" ] && kill "$SLEEPER" 2>/dev/null; rm -rf "$ROOT"' EXIT
export ALTSCREEN_CHAIN_TESTING=1 ALTSCREEN_CHAIN_ROOT="$ROOT" DIO_WRAPPER_DRYRUN=1
fails=0
V38=/mnt/app/root/carplay-altscreen/lib

run() {   # run <expected rc> <expected output (substring)> [env assignments...]
    local want_rc=$1 want=$2; shift 2
    out=$(env "$@" "$SH" "$W" -x 2>&1); rc=$?
    if [ "$rc" != "$want_rc" ] || ! printf '%s\n' "$out" | grep -Fq -- "$want"; then
        echo "FAIL: [$*] -> rc=$rc (want $want_rc), missing '$want'"; printf '%s\n' "$out" | sed 's/^/    /'
        fails=$((fails + 1))
    fi
}
mode_is() { [ "$(cat "$ROOT/tmp/wcp_dio_mode" 2>/dev/null | cut -d' ' -f1)" = "$1" ] ||
    { echo "FAIL: wcp_dio_mode = '$(cat "$ROOT/tmp/wcp_dio_mode" 2>/dev/null)', want $1"; fails=$((fails + 1)); }; }

mkdir -p "$ROOT/tmp" "$ROOT/mnt/app/eso/bin/apps/stock" "$ROOT$V38" "$ROOT/mnt/ota/wcp" \
         "$ROOT/mnt/system/etc/eso/production" "$ROOT/mnt/app/root/carplay-altscreen/state"
STOCK="$ROOT/mnt/app/eso/bin/apps/stock/dio_manager"

# No stock binary, or a wrapper in its place: refuse.
run 1 "" WCP_DIO_WIRELESS=1
grep -q 'missing or not the stock binary' "$ROOT/tmp/mmi_cockpit_dio_wrapper.log" ||
    { echo "FAIL: refusal not logged"; fails=$((fails + 1)); }
printf '#!/bin/sh\n# some wrapper\n' > "$STOCK"
run 1 "" WCP_DIO_WIRELESS=1
printf '\177ELF stock dio_manager\n' > "$STOCK"

# smartphone_integrator.json as V3.8 leaves it (format of the car's file).
cat > "$ROOT/mnt/system/etc/eso/production/smartphone_integrator.json" <<EOF
        "mirrorlink":{
            "envs":["LIBIMG_CFGFILE=/etc/imgprocessing.cfg", "LD_PRELOAD=/eso/lib/libsystemtime_hack.so"],
        },
        "carplay":{
            "exec":"dio_manager",
            "path":"/mnt/app/eso/bin/apps",
            "envs":["LD_LIBRARY_PATH=/eso/lib", "IPL_CONFIG_DIR_DIO_MANAGER=/etc/eso/production","LD_PRELOAD=$V38/libcarplay_altscreen.so:$V38/libcarplay_rgi_meta.so"],
            "startupTimeout":10000,
        },
EOF
: > "$ROOT$V38/libcarplay_altscreen.so"; : > "$ROOT$V38/libcarplay_rgi_meta.so"
: > "$ROOT/mnt/ota/wcp/librgi_hook.so"; : > "$ROOT/mnt/ota/wcp/libwcpstart.so"

# USB: V3.8's list from smartphone_integrator.json (the hook strips it from the shell's
# LD_PRELOAD on the car), then whatever else smartphone_integrator passed; args unchanged.
run 0 "DIO_WRAPPER mode=usb real=$STOCK LD_PRELOAD=$V38/libcarplay_altscreen.so:$V38/libcarplay_rgi_meta.so RGI_MODULES= args=-x" \
    LD_PRELOAD=$V38/libcarplay_altscreen.so
mode_is usb
run 0 "mode=usb real=$STOCK LD_PRELOAD=$V38/libcarplay_altscreen.so:$V38/libcarplay_rgi_meta.so RGI_MODULES=" LD_PRELOAD=
run 0 "mode=usb real=$STOCK LD_PRELOAD=$V38/libcarplay_altscreen.so:$V38/libcarplay_rgi_meta.so:/eso/lib/other.so RGI_MODULES=" \
    LD_PRELOAD=/eso/lib/other.so

# QNX's sh stops on an empty "$@" under set -u (car, 2026-11-29: dio_manager never started);
# host shells do not, so this is a text check: only ${1+"$@"} in the on-unit wrappers.
if grep -n '"\$@"' "$W" "$PROJECT_DIR"/Toolbox/carplay_alt_screen/wireless/btstack.wrapper.sh | grep -v '\${1+"\$@"}'; then
    echo "FAIL: bare \"\$@\" in a set -u wrapper (use \${1+\"\$@\"})"; fails=$((fails + 1))
fi

# Wireless: ours first, then congobg's librgi_hook (wcp only), libwcpstart last.
run 0 "mode=wireless real=$STOCK LD_PRELOAD=$V38/libcarplay_altscreen.so:$V38/libcarplay_rgi_meta.so:/mnt/ota/wcp/librgi_hook.so:/mnt/ota/wcp/libwcpstart.so RGI_MODULES=wcp" \
    WCP_DIO_WIRELESS=1 LD_PRELOAD=/inherited/should/go.so
mode_is wireless

# A V3.8 library missing on disk is left out (no empty or dangling entry).
rm -f "$ROOT$V38/libcarplay_rgi_meta.so"
run 0 "LD_PRELOAD=$V38/libcarplay_altscreen.so:/mnt/ota/wcp/librgi_hook.so:/mnt/ota/wcp/libwcpstart.so " WCP_DIO_WIRELESS=1
: > "$ROOT$V38/libcarplay_rgi_meta.so"

# Switch: wireless without V3.8's libraries.
: > "$ROOT/mnt/app/root/carplay-altscreen/state/wireless-cluster.off"
run 0 "LD_PRELOAD=/mnt/ota/wcp/librgi_hook.so:/mnt/ota/wcp/libwcpstart.so RGI_MODULES=wcp" WCP_DIO_WIRELESS=1
rm -f "$ROOT/mnt/app/root/carplay-altscreen/state/wireless-cluster.off"

# No V3.8 at all: wireless still starts with congobg's libraries only.
mv "$ROOT/mnt/system/etc/eso/production/smartphone_integrator.json" "$ROOT/si.json"
run 0 "LD_PRELOAD=/mnt/ota/wcp/librgi_hook.so:/mnt/ota/wcp/libwcpstart.so " WCP_DIO_WIRELESS=1
mv "$ROOT/si.json" "$ROOT/mnt/system/etc/eso/production/smartphone_integrator.json"

# USB wins: a wireless instance that is still running is stopped first.
SLEEPER=$(sh -c 'sleep 30 >/dev/null 2>&1 & echo $!')   # not our job: no "Terminated" line
echo "wireless $SLEEPER" > "$ROOT/tmp/wcp_dio_mode"
: > "$ROOT/tmp/wcp_go"
run 0 "mode=usb" LD_PRELOAD=$V38/libcarplay_altscreen.so
if kill -0 "$SLEEPER" 2>/dev/null; then echo "FAIL: wireless instance not stopped"; fails=$((fails + 1)); fi
SLEEPER=""
[ ! -e "$ROOT/tmp/wcp_go" ] || { echo "FAIL: /tmp/wcp_go not removed"; fails=$((fails + 1)); }
grep -q '^state=DISCONNECTED$' "$ROOT/tmp/wcp_session" 2>/dev/null || { echo "FAIL: wcp_session not reset"; fails=$((fails + 1)); }
mode_is usb

# A stale wireless entry (process gone) is just replaced.
echo "wireless 999999" > "$ROOT/tmp/wcp_dio_mode"; rm -f "$ROOT/tmp/wcp_session"
run 0 "mode=usb" LD_PRELOAD=$V38/libcarplay_altscreen.so
[ ! -e "$ROOT/tmp/wcp_session" ] || { echo "FAIL: stale entry touched wcp_session"; fails=$((fails + 1)); }

[ "$fails" = 0 ] || { echo "DIO_WRAPPER_CHECK=FAIL ($fails)"; exit 1; }
echo "DIO_WRAPPER_CHECK=PASS"
