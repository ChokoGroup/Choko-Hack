# Keep native labels unless this is the supported Capcom executable.
CHA_BADGES=0
if echo '6c949a00d328c0fdd509b50aaa59d7845e8f2772e6060bfff9a1bf150f8f5a75  /opt/capcom/capcom' | sha256sum -c - >/dev/null 2>&1; then
 CHA_BADGES=1
fi
export CHA_BADGES
