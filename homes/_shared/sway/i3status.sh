#!/bin/sh

# Authors:
# - Moritz Warning <moritzwarning@web.de> (2016)
# - Zhong Jianxin <azuwis@gmail.com> (2014)
#
# See file LICENSE at the project root directory for license information.
#
# i3status.conf should contain:
# general {
#   output_format = i3bar
# }
#
# i3 config looks like this:
# bar {
#   status_command exec /usr/share/doc/i3status/contrib/net-speed.sh
# }
#
# Single interface:
# ifaces="eth0"
#
# Multiple interfaces:
# ifaces="eth0 wlan0"
#

# Auto detect interfaces
ifaces=$(ls /sys/class/net | grep -E '^(eno|enp|ens|enx|eth|wlan|wlp)')

last_time=0
last_rx=0
last_tx=0
rate=""
bt_block=""
hyperx_block=""

readable() {
  local bytes=$1
  local kib=$(( bytes >> 10 ))
  if [ $kib -lt 0 ]; then
    echo "? K"
  elif [ $kib -gt 1024 ]; then
    local mib_int=$(( kib >> 10 ))
    local mib_dec=$(( kib % 1024 * 976 / 10000 ))
    if [ "$mib_dec" -lt 10 ]; then
      mib_dec="0${mib_dec}"
    fi
    echo "${mib_int}.${mib_dec} M"
  else
    echo "${kib} K"
  fi
}

update_rate() {
  local time=$(date +%s)
  local rx=0 tx=0 tmp_rx tmp_tx

  for iface in $ifaces; do
    read tmp_rx < "/sys/class/net/${iface}/statistics/rx_bytes"
    read tmp_tx < "/sys/class/net/${iface}/statistics/tx_bytes"
    rx=$(( rx + tmp_rx ))
    tx=$(( tx + tmp_tx ))
  done

  local interval=$(( $time - $last_time ))
  if [ $interval -gt 0 ]; then
    rate="$(readable $(( (rx - last_rx) / interval )))↓ $(readable $(( (tx - last_tx) / interval )))↑"
  else
    rate=""
  fi

  last_time=$time
  last_rx=$rx
  last_tx=$tx
}

update_hyperx() {
  # HyperX Cloud Stinger 2 Wireless (USB dongle 03f0:0d93): output report 06 FF BB 02,
  # 20-byte reply, battery % at byte 7. Empty reply or >100 means headset is off.
  hyperx_block=""
  local hid_output pct
  hid_output=$(hidapitester --usagePage 0xFF90 --usage 0x0303 -t 1000 -l 20 -q \
    --open --send-output 6,255,187,2 --read-input 2>/dev/null)
  pct=$(printf '%s\n' "$hid_output" | awk '{
    if ($8 ~ /^[0-9A-Fa-f]{2}$/) { p = strtonum("0x" $8); if (p <= 100) printf "%d", p }
  }')
  if [ -n "$pct" ]; then
    hyperx_block="{\"full_text\":\"HX ${pct}%\"},"
  fi
}

update_bt() {
  bt_block=""
  local bt_output
  local name
  local short_name
  
  # Fetch MAC addresses of all currently connected Bluetooth devices
  local connected_macs=$(bluetoothctl devices Connected | awk '{print $2}')

  # Loop through each connected MAC address
  for mac in $connected_macs; do
    # Get device name
    name=$(bluetoothctl info "$mac" | awk -F': ' '/Name:/ {print $2; exit}')
    
    # First 2 characters
    short_name=$(printf "%.2s" "$name")

    # Pass the MAC address to your D-Bus script
    bt_output=$(~/git/nixos/homes/_shared/sway/bt-battery-dbus.sh "$mac" 2>/dev/null)
    
    # If the script returns data, append it to the bt_block string
    if [ -n "$bt_output" ]; then
      bt_block="${bt_block}{\"full_text\":\"${short_name} ${bt_output}\"},"
    fi
  done
}

i3status -c ~/git/nixos/homes/_shared/sway/i3status.conf | (read line && echo "$line" && read line && echo "$line" && read line && echo "$line" && update_rate && update_hyperx && update_bt && while :
do
  read line
  update_rate
  update_hyperx
  update_bt
  # Inject the headset block, aggregated bluetooth blocks and the rate block into the JSON array
  echo ",[${hyperx_block}${bt_block}{\"full_text\":\"${rate}\" },${line#,\[}" || exit 1
done)
