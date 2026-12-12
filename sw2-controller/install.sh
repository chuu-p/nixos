#!/bin/bash
# Install switchpad on the Raspberry Pi. Run as root, ON the Pi.
set -e
[ "$(id -u)" = 0 ] || { echo "run as root: sudo ./install.sh" >&2; exit 1; }

apt-get update -qq
apt-get install -y -qq python3-evdev xxd

# The USB controller must be in peripheral (gadget) mode.
CFG=/boot/firmware/config.txt
if grep -q '^dtoverlay=dwc2,dr_mode=host' "$CFG"; then
  sed -i 's/^dtoverlay=dwc2,dr_mode=host$/dtoverlay=dwc2,dr_mode=peripheral/' "$CFG"
  echo "NOTE: config.txt dwc2 changed from host to peripheral mode (reboot needed)."
  echo "      The Pi's USB port can no longer host other USB devices."
elif ! grep -q '^dtoverlay=dwc2' "$CFG"; then
  echo 'dtoverlay=dwc2' >> "$CFG"
fi

printf 'dwc2\nlibcomposite\n' > /etc/modules-load.d/switchpad.conf

install -d /opt/switchpad
install -m 755 gadget.sh pair-xbox.sh /opt/switchpad/
install -m 644 switchpad.py /opt/switchpad/
install -m 644 switchpad.service /etc/systemd/system/

systemctl daemon-reload
systemctl enable switchpad.service

echo
echo "Done. Now:"
echo "  1. sudo reboot"
echo "  2. sudo /opt/switchpad/pair-xbox.sh   (hold the controller's pairing button)"
echo "  3. On the Switch 2: System Settings -> Controllers & Accessories ->"
echo "     'Nintendo Switch Pro Controller Wired Communication' = ON"
echo "  4. Cable: Pi's middle micro-USB port (the one labeled USB) -> Switch dock USB-A"
