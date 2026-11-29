# Sourced by the Capcom launchers; Off unless explicitly selected.
CHA_QUICK_BOOT=0
if [ -f /.choko/quick-boot ] || [ "${CHA_LIST_RELOAD:-}" = 1 ]; then
 if echo '6c949a00d328c0fdd509b50aaa59d7845e8f2772e6060bfff9a1bf150f8f5a75  /opt/capcom/capcom' | sha256sum -c - >/dev/null 2>&1; then
  CHA_QUICK_BOOT=1
 else
  echo '[CHA quick boot] unsupported Capcom executable; using normal startup'
 fi
fi
export CHA_QUICK_BOOT
