#!/bin/bash
# Stage the native wireless CarPlay payload into an SD tree (called by build_sd.sh).
#
#   scripts/stage_wireless.sh <sd tree> <cache dir>
#
# Puts into <sd tree>/Toolbox/carplay_alt_screen/wireless/:
#   dio_manager.wrapper.sh, btstack.wrapper.sh   this fork's wrappers (from the repo)
#   payload/...                                  the wireless part of congobg's
#                                                MHI2Q_WiFi_CarPlay Release 1.0, at the
#                                                paths it gets on the unit
#   payload.cksum                                "crc size path" (POSIX cksum, as QNX prints
#                                                it): wireless_install.sh checks every file
#   LICENSE-congobg.md, NOTICE-congobg.txt        their PolyForm Noncommercial 1.0.0 terms
#                                                and Required Notice (distribution condition)
# congobg's files are never committed to this repo: they are downloaded at a pinned commit
# and checked by SHA-256. Prints the staged paths (relative to <sd tree>) for the SD sums.
set -euo pipefail
OUT=$1; CACHE=$2
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
COMMIT=223b42f90bf7c15fbbbef23259da36caa9bd4994          # congobg "Release 1.0"
BASE=https://raw.githubusercontent.com/congobg/MHI2Q_WiFi_CarPlay/$COMMIT
PACK_SHA=447a27a080e4f7b3729bbf47de211827d0169e8234d7324ac2f204a252857eb2
LIC_SHA=e84f2bca086b5d71433d12c26a10d286fe31d965ded4ac5941d3b666aca06ccb
DST=Toolbox/carplay_alt_screen/wireless
SRC="$PROJECT_DIR/$DST"

if command -v sha256sum >/dev/null 2>&1; then SHA="sha256sum"; else SHA="shasum -a 256"; fi
sha_of() { $SHA "$1" | cut -d' ' -f1; }
fetch() {   # fetch <url> <file> <sha256>
    if [ ! -f "$2" ] || [ "$(sha_of "$2")" != "$3" ]; then
        mkdir -p "$(dirname "$2")"
        echo "=== downloading $1 ===" >&2
        curl -fsSL --retry 3 -o "$2.part" "$1" && mv -f "$2.part" "$2"
    fi
    [ "$(sha_of "$2")" = "$3" ] || { echo "ERROR: $2 does not match its pinned SHA-256" >&2; exit 1; }
}
fetch "$BASE/MHI2QC_3638/wcp.tar.gz" "$CACHE/congobg/wcp.tar.gz" "$PACK_SHA"
fetch "$BASE/docs/LICENSE" "$CACHE/congobg/LICENSE" "$LIC_SHA"

X="$CACHE/congobg/extract"
rm -rf "$X"; mkdir -p "$X"
tar -xzf "$CACHE/congobg/wcp.tar.gz" -C "$X"

# The wireless part only: no Android Auto (aawd, smartphone_integrator/gal wrappers),
# no test script, no Wi-Fi driver (drv/: a separate, later step), no AltScreen/RGI.
WCP_FILES="libwcpstart.so libbthook.so wcpd wcppaird wcp-boot.sh dio-up.sh wcp-logcheck.sh
libwcpshim.so libcpp-ne.so.5 libesoiap2.so libnvstubs.so nv/libairplay.so nv/libnvmedia.so
nv/libnvparser.so nv/libnvstubs.so nv/libopus.so nv/libscreen.so.1"
P="$OUT/$DST/payload"
rm -rf "$OUT/$DST"; mkdir -p "$P/mnt/ota/wcp/nv" "$P/mnt/app/eso/telephone" "$P/mnt/app/eso/hmi/lsd/jars"
for f in $WCP_FILES; do cp "$X/mnt/ota/wcp/$f" "$P/mnt/ota/wcp/$f"; done
cp "$X/mnt/app/eso/hmi/lib/rgi/librgi_hook.so" "$P/mnt/ota/wcp/librgi_hook.so"
cp "$X/mnt/app/eso/telephone/start-ap.sh" "$P/mnt/app/eso/telephone/start-ap.sh"
cp "$X/mnt/app/eso/hmi/lsd/jars/WCP.jar" "$P/mnt/app/eso/hmi/lsd/jars/WCP.jar"
for w in dio_manager.wrapper.sh btstack.wrapper.sh; do
    sh -n "$SRC/$w"
    cp "$SRC/$w" "$OUT/$DST/$w"; chmod 755 "$OUT/$DST/$w"
done
cp "$CACHE/congobg/LICENSE" "$OUT/$DST/LICENSE-congobg.md"
cat > "$OUT/$DST/NOTICE-congobg.txt" <<'EOF'
The files under payload/ are the wireless CarPlay part of MHI2Q WiFi CarPlay by Congo,
https://github.com/congobg/MHI2Q_WiFi_CarPlay (Release 1.0, commit 223b42f9), unchanged,
licensed under the PolyForm Noncommercial License 1.0.0 (LICENSE-congobg.md,
https://polyformproject.org/licenses/noncommercial/1.0.0). Noncommercial use only.

Required Notice: Copyright (c) 2026 MHI2Q WiFi CarPlay by Congo
EOF
(cd "$P" && find . -type f | sed 's|^\./||' | LC_ALL=C sort | while read -r f; do
    set -- $(cksum < "$f"); echo "$1 $2 $f"
done) > "$OUT/$DST/payload.cksum"

# Wi-Fi driver latency patch: luka-dev/mib2q-carplay-rgi deploy/wifi/runtime/driver.so
# (GPL-3.0), the same bytes congobg's installer knows as "5092-full".
LUKA_COMMIT=a4df69644d4c6c09e048d3bafabd84a848cba1fa
LUKA=https://raw.githubusercontent.com/luka-dev/mib2q-carplay-rgi/$LUKA_COMMIT
fetch "$LUKA/deploy/wifi/runtime/driver.so" "$CACHE/luka/driver.so" 47a370bc30ca1b038fa5baee1c3eb6f3ef567788a70f57aed3957e98a35a1f05
fetch "$LUKA/LICENSE" "$CACHE/luka/LICENSE" 3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986
WD=Toolbox/carplay_alt_screen/wifi_driver
rm -rf "$OUT/$WD"; mkdir -p "$OUT/$WD"
cp "$CACHE/luka/driver.so" "$OUT/$WD/devnp-mrvl_wlan-sdiorm.so"
cp "$CACHE/luka/LICENSE" "$OUT/$WD/LICENSE-GPL-3.0.txt"
cat > "$OUT/$WD/NOTICE-luka.txt" <<'EOF'
devnp-mrvl_wlan-sdiorm.so here is deploy/wifi/runtime/driver.so of
https://github.com/luka-dev/mib2q-carplay-rgi (commit a4df6964), unchanged, GPL-3.0
(LICENSE-GPL-3.0.txt). Corresponding source: wireless/driver_re/ in that repository
(build_patched_so.py and the payload sources), applied to the stock MHI2Q driver.
EOF

(cd "$OUT" && find "$DST" "$WD" -type f | LC_ALL=C sort)
