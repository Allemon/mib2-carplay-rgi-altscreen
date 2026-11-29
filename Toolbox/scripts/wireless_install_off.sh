#!/bin/sh
# Menu entry: Wireless CarPlay: UNINSTALL (all files back to stock).
TARGET="${0%/*}/wireless_install.sh"
if [ ! -f "$TARGET" ]; then
    for candidate in /net/mmx/fs/sda0 /net/mmx/fs/sda1 /net/mmx/fs/sdb0 /net/mmx/fs/sdb1 /fs/sda0 /fs/sda1 /fs/sdb0 /fs/sdb1; do
        if [ -f "$candidate/Toolbox/scripts/wireless_install.sh" ]; then TARGET="$candidate/Toolbox/scripts/wireless_install.sh"; break; fi
    done
fi
exec /bin/sh "$TARGET" uninstall
