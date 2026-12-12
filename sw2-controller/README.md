# switchpad — Xbox Bluetooth controller on the Switch 2, via Raspberry Pi

A Pi Zero W acts as a **wired Nintendo Switch Pro Controller** over USB
(the well-documented Switch 1 Pro Controller protocol, which the Switch 2
supports in wired mode) while reading input from an **Xbox controller
paired over Bluetooth**.

```
Xbox controller --BT--> Pi Zero W --USB--> Switch 2 dock (USB-A)
                          switchpad.py: evdev -> Pro Controller HID reports
```

Files:

| File | Purpose |
|---|---|
| `switchpad.py` | The daemon: reads evdev events, answers the Switch's USB handshake, streams 125 Hz input reports to `/dev/hidg0` (`sudo ./switchpad.py --selftest` to check the protocol logic without hardware) |
| `gadget.sh` | Creates the USB HID gadget (configfs) presenting the Pi as `057e:2009 Nintendo Pro Controller` |
| `pair-xbox.sh` | Pairs an Xbox controller over Bluetooth |
| `install.sh` | One-shot installer (run on the Pi as root) |
| `switchpad.service` | systemd unit, starts gadget + daemon at boot, auto-restarts |

## Install (on the Pi)

```sh
scp -r sw2-controller blaine@blaine:~
ssh blaine@blaine
cd ~/sw2-controller && sudo ./install.sh
sudo reboot
```

`install.sh` changes `/boot/firmware/config.txt` from
`dtoverlay=dwc2,dr_mode=host` to `dr_mode=peripheral` — **the Pi's USB port
stops being usable for host devices** (a USB stick/dongle plugged into it
will no longer work). Skip/adjust that edit if you need host mode back.

## Pair the controller

```sh
sudo /opt/switchpad/pair-xbox.sh
```

Hold the Xbox controller's **pairing button** (small circle on the top edge,
next to the USB-C port) until its light fast-flashes. After pairing it
reconnects automatically whenever it's switched on.

## Use

1. On the **Switch 2**: `System Settings → Controllers & Accessories →
   Nintendo Switch Pro Controller Wired Communication` → **ON**.
2. Plug the Pi into a **dock USB-A port** with a **micro-USB B ↔ USB-A data
   cable**, using the Pi's **middle micro-USB port (the one labeled "USB")** —
   the end "PWR IN" port has no data lines, and the dock port powers the Pi.
3. Turn the Xbox controller on. It appears as a Pro Controller (P1).

Button mapping (physical positions preserved, standard adapter convention):

| Xbox | Switch |
|---|---|
| A (bottom) / B (right) | B / A |
| X (left) / Y (top) | Y / X |
| LT / RT | ZL / ZR (digital, pressed past ~20%) |
| LB / RB | L / R |
| View (left of guide) | − (Minus) |
| Menu (right of guide) | + (Plus) |
| Xbox/Guide button | Home |
| D-pad | D-pad |
| Left/Right stick + clicks | same |

## Troubleshooting

- **No `/dev/hidg0` after reboot** — check `lsmod | grep -E 'dwc2|libcomposite'`
  and that `config.txt` has `dtoverlay=dwc2` with peripheral mode. If the Pi
  is plugged into the Switch's *PWR-only* port or a charger, the gadget can't
  enumerate (no USB data connection).
- **Controller not pairing** — make sure Bluetooth isn't rfkill-blocked
  (`rfkill list`); the pair script unblocks it. Re-run the script while the
  controller is flashing.
- **Switch doesn't see it** — the "Pro Controller Wired Communication"
  setting must be ON, and try a different dock USB-A port. Check
  `journalctl -u switchpad.service -f` on the Pi: after plug-in you should
  see the Switch's handshake requests being answered.
- **Logs**: `journalctl -u switchpad -f`.

## Limitations

- **No rumble** (Switch → Xbox) and **no gyro** — the Switch is told
  vibration/IMU are on but the axes are neutral; games that require gyro
  aiming won't work properly.
- **Analog triggers are digital** (Pro Controller reports ZL/ZR as buttons).
- Battery indicator in the Switch menu is a fake constant.
- Protocol data (calibration/colors/SPI) is copied from
  [omakoto/raspberry-switch-control](https://github.com/omakoto/raspberry-switch-control);
  button/report layouts cross-checked against
  [chromium's nintendo_controller.cc](https://source.chromium.org/chromium/chromium/+/main:device/gamepad/nintendo_controller.cc)
  and [dekuNukem's reverse-engineering notes](https://github.com/dekuNukem/Nintendo_Switch_Reverse_Engineering).
