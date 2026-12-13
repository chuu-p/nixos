#!/bin/bash
# Install switchpad on the Raspberry Pi. Run as root, ON the Pi.
set -e
[ "$(id -u)" = 0 ] || { echo "run as root: sudo ./install.sh" >&2; exit 1; }

apt-get update -qq
apt-get install -y -qq python3-evdev xxd rfkill

# The USB controller must be in device (gadget) mode for the Pro Controller
# emulation. dwc2 must go in the [all] section - config.txt conditional
# sections like [cm4]/[cm5] only apply to those boards.
CFG=/boot/firmware/config.txt
# restore the stock [cm5] line if a previous install clobbered it
sed -i 's/^dtoverlay=dwc2,dr_mode=peripheral$/dtoverlay=dwc2,dr_mode=host/' "$CFG"
if ! grep -q '^dtoverlay=dwc2$' "$CFG"; then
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
