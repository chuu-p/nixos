#!/bin/bash
# Pair an Xbox controller over Bluetooth to this Pi.
# Hold the controller's pairing button (small circle on the top edge,
# next to the USB-C port) until the light starts fast-flashing.
#
# If the controller is already paired (check: bluetoothctl info), just tap
# the Xbox button to reconnect - no pairing needed.
set -e
[ "$(id -u)" = 0 ] || { echo "run as root: sudo ./pair-xbox.sh" >&2; exit 1; }

command -v rfkill >/dev/null 2>&1 && rfkill unblock bluetooth

# One long-lived bluetoothctl session driven through a FIFO: agent exists
# before pairing, and we react to fresh discovery events, not cached ones.
FIFO=/tmp/switchpad-bt-in
rm -f "$FIFO"; mkfifo "$FIFO"
bluetoothctl < "$FIFO" > /tmp/switchpad-bt-out 2>&1 &
BT=$!
exec 3>"$FIFO"
trap 'exec 3>&-; kill $BT 2>/dev/null; rm -f "$FIFO"' EXIT

echo "power on" >&3; sleep 1
echo "agent NoInputNoOutput" >&3; sleep 1
echo "default-agent" >&3; sleep 0.5

# Forget any previous bond first: entering pairing mode wipes the
# controller's stored key, so a stale bond here makes HID setup fail.
MAC=$(bluetoothctl devices 2>/dev/null | grep -i xbox | awk '{print $2}' | head -1)
if [ -n "$MAC" ]; then
  echo "removing stale bond for $MAC"
  echo "remove $MAC" >&3
  sleep 2
  bluetoothctl remove "$MAC" >/dev/null 2>&1 || true
fi

echo "scan on" >&3

echo "Hold the controller's pairing button until it shows up (up to 60s)..."
MAC=""
for _ in $(seq 1 60); do
  # after the remove above, this only matches a freshly discovered device
  MAC=$(bluetoothctl devices 2>/dev/null | grep -i xbox | awk '{print $2}' | head -1)
  [ -n "$MAC" ] && break
  sleep 1
done
[ -z "$MAC" ] && { echo "No Xbox controller found"; exit 1; }
echo "Found $MAC - pairing (keep the controller flashing)..."

echo "pair $MAC" >&3; sleep 12
echo "trust $MAC" >&3; sleep 2
echo "connect $MAC" >&3; sleep 12
echo "scan off" >&3
echo "quit" >&3 2>/dev/null || true

if bluetoothctl info "$MAC" 2>/dev/null | grep -q "Connected: yes"; then
  # real success = the HID channel came up, not just the radio link
  echo "radio connected - waiting for HID channel..."
  for _ in $(seq 1 20); do
    ls /dev/hidraw* >/dev/null 2>&1 && break
    sleep 1
  done
fi
if ls /dev/hidraw* >/dev/null 2>&1; then
  echo "SUCCESS: paired, connected, HID up: $MAC"
  bluetoothctl scan off >/dev/null 2>&1 || true
else
  echo "FAILED: no HID channel came up (light keeps flashing = not usable)."
  echo "Put the controller back in pairing mode (flashing) and re-run this script."
  exit 1
fi
