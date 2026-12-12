#!/bin/bash
# Pair an Xbox controller over Bluetooth to this Pi.
# Hold the controller's pairing button (small circle on the top edge,
# next to the USB-C port) until the light starts fast-flashing.
set -e
[ "$(id -u)" = 0 ] || { echo "run as root: sudo ./pair-xbox.sh" >&2; exit 1; }

rfkill unblock bluetooth
bluetoothctl power on >/dev/null

# agent setup + start scanning
{ echo agent on; echo default-agent; echo scan on; sleep 1; } | bluetoothctl >/dev/null 2>&1 || true

echo "Hold the controller's pairing button until it shows up (30s)..."
MAC=""
for _ in $(seq 1 30); do
  MAC=$(bluetoothctl devices | grep -i xbox | awk '{print $2}' | head -1)
  [ -n "$MAC" ] && break
  sleep 1
done
[ -z "$MAC" ] && { echo "No Xbox controller found"; exit 1; }
echo "Found $MAC"

for _ in 1 2 3; do
  if bluetoothctl <<EOF
pair $MAC
trust $MAC
connect $MAC
EOF
  then
    if bluetoothctl info "$MAC" | grep -q "Connected: yes"; then
      echo "Paired and connected: $MAC"
      bluetoothctl scan off >/dev/null
      exit 0
    fi
  fi
  echo "Pair failed - is the controller still flashing? retrying..."
  sleep 3
done
echo "Could not connect to $MAC. Re-run this script."
exit 1
