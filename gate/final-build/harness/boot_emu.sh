#!/usr/bin/env bash
# Emulator launch used by every gate/final-build/harness/f_*.sh as ~/boot_emu.sh.
# The emulator boots the system-qemu.img that 'm' builds in $ANDROID_PRODUCT_OUT (see NOTES item 6).
# Boot the freshly-built PCAF-patched emulator image, headless, KVM-accelerated.
cd ~/aosp || exit 1
source build/envsetup.sh >/dev/null 2>&1
lunch sdk_phone64_x86_64-trunk_staging-userdebug >/dev/null 2>&1
echo "=== EMULATOR BOOT START $(date -Iseconds) ==="
echo "ANDROID_PRODUCT_OUT=$ANDROID_PRODUCT_OUT"
exec emulator -no-window -no-audio -no-snapshot -no-boot-anim \
     -memory 6144 -gpu swiftshader_indirect -wipe-data -verbose
