#!/bin/sh
# Menu entry: Wi-Fi 5 GHz: try channel 36 until reboot.
TARGET="${0%/*}/wifi_5ghz.sh"
if [ ! -f "$TARGET" ]; then
    for candidate in /net/mmx/fs/sda0 /net/mmx/fs/sda1 /net/mmx/fs/sdb0 /net/mmx/fs/sdb1 /fs/sda0 /fs/sda1 /fs/sdb0 /fs/sdb1; do
        if [ -f "$candidate/Toolbox/scripts/wifi_5ghz.sh" ]; then TARGET="$candidate/Toolbox/scripts/wifi_5ghz.sh"; break; fi
    done
fi
exec /bin/sh "$TARGET" try
