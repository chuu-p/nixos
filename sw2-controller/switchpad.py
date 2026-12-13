#!/usr/bin/env python3
"""switchpad - Xbox Bluetooth controller -> Nintendo Switch 2 USB bridge.

The Pi presents itself to the dock as a wired Switch Pro Controller
(USB HID gadget 057e:2009); this daemon translates evdev input from a
Bluetooth-paired Xbox controller and answers the Switch's USB
handshake/initialization sequence.

Protocol reverse-engineering credits:
  dekuNukem/Nintendo_Switch_Reverse_Engineering, mzyy94/nscon,
  omakoto/raspberry-switch-control, chromium nintendo_controller.cc
"""

import os
import sys
import time
import threading

HIDG = "/dev/hidg0"
TICK = 0.008            # 125 Hz, matches the real Pro Controller's USB polling
DEADZONE = 0.09         # fraction of full stick range; raise if sticks drift
TRIGGER_FRACTION = 0.2  # analog trigger -> digital ZL/ZR threshold
SCAN_SECONDS = 2.0      # rescan interval while no controller is connected

MAC = bytes([0x00, 0x00, 0x5e, 0x00, 0x53, 0x5e])  # fake controller BT MAC

# SPI flash pages the Switch reads during init (factory cal + user cal).
# Values copied verbatim from omakoto/raspberry-switch-control.
SPI_ROM = {
    0x60: bytes([
        0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
        0xff, 0xff, 0x03, 0xa0, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x02, 0xff, 0xff, 0xff, 0xff,
        0xf0, 0xff, 0x89, 0x00, 0xf0, 0x01, 0x00, 0x40, 0x00, 0x40, 0x00, 0x40, 0xf9, 0xff, 0x06, 0x00,
        0x09, 0x00, 0xe7, 0x3b, 0xe7, 0x3b, 0xe7, 0x3b, 0xff, 0xff, 0xff, 0xff, 0xff, 0xba, 0x15, 0x62,
        0x11, 0xb8, 0x7f, 0x29, 0x06, 0x5b, 0xff, 0xe7, 0x7e, 0x0e, 0x36, 0x56, 0x9e, 0x85, 0x60, 0xff,
        0x32, 0x32, 0x32, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
        0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
        0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
        0x50, 0xfd, 0x00, 0x00, 0xc6, 0x0f, 0x0f, 0x30, 0x61, 0x96, 0x30, 0xf3, 0xd4, 0x14, 0x54, 0x41,
        0x15, 0x54, 0xc7, 0x79, 0x9c, 0x33, 0x36, 0x63, 0x0f, 0x30, 0x61, 0x96, 0x30, 0xf3, 0xd4, 0x14,
        0x54, 0x41, 0x15, 0x54, 0xc7, 0x79, 0x9c, 0x33, 0x36, 0x63, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    ]),
    0x80: bytes([
        0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
        0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
        0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xb2, 0xa1, 0xbe, 0xff, 0x3e, 0x00, 0xf0, 0x01, 0x00, 0x40,
        0x00, 0x40, 0x00, 0x40, 0xfe, 0xff, 0xfe, 0xff, 0x08, 0x00, 0xe7, 0x3b, 0xe7, 0x3b, 0xe7, 0x3b,
    ]),
}

EV_KEY, EV_ABS = 0x01, 0x03
BTN_A, BTN_B, BTN_X, BTN_Y = 0x130, 0x131, 0x133, 0x134
BTN_TL, BTN_TR = 0x136, 0x137
BTN_SELECT, BTN_START, BTN_MODE = 0x13a, 0x13b, 0x13c
BTN_THUMBL, BTN_THUMBR = 0x13d, 0x13e
ABS_X, ABS_Y, ABS_Z, ABS_RX, ABS_RY, ABS_RZ = 0x00, 0x01, 0x02, 0x03, 0x04, 0x05
ABS_HAT0X, ABS_HAT0Y = 0x10, 0x11

# evdev code -> (button byte, bit). A/B and X/Y are swapped so the physical
# positions match the Switch layout (Xbox A is bottom = Switch B, etc).
KEY_MAP = {
    BTN_A:      (0, 2),  # Xbox A (bottom) -> Switch B
    BTN_B:      (0, 3),  # Xbox B (right)  -> Switch A
    BTN_X:      (0, 0),  # Xbox X (left)   -> Switch Y
    BTN_Y:      (0, 1),  # Xbox Y (top)    -> Switch X
    BTN_TL:     (2, 6),  # -> L
    BTN_TR:     (0, 6),  # -> R
    BTN_SELECT: (1, 0),  # View   -> Minus
    BTN_START:  (1, 1),  # Menu   -> Plus
    BTN_MODE:   (1, 4),  # Guide  -> Home
    BTN_THUMBL: (1, 3),
    BTN_THUMBR: (1, 2),
    167:        (1, 5),  # Share (KEY_RECORD) -> Capture
}

# Axis codes: Bluetooth (hid-microsoft) exposes unsigned 0..65535 sticks and
# triggers, with the right stick on GAS/BRAKE; USB (xpad) uses the classic
# ABS_RX/ABS_RY. Handle both.
AXIS_LX, AXIS_LY, AXIS_LT, AXIS_RT = 0x00, 0x01, 0x02, 0x05
DEFAULT_RANGES = {0x00: (0, 65535), 0x01: (0, 65535), 0x02: (0, 65535), 0x05: (0, 65535)}


class Pad:
    """Shared input state, written by the evdev reader, read by the sender."""

    def __init__(self):
        self.btn = bytearray(3)                 # [right grp, center grp, left grp]
        self.sticks = [2048, 2048, 2048, 2048]  # lx ly rx ry, 0..4095
        self.ranges = dict(DEFAULT_RANGES)

    def reset(self):
        self.btn[:] = b"\x00\x00\x00"
        self.sticks = [2048, 2048, 2048, 2048]

    def setbit(self, idx, bit, on):
        if on:
            self.btn[idx] |= 1 << bit
        else:
            self.btn[idx] &= ~(1 << bit) & 0xff

    @staticmethod
    def pack(a, b):
        """Pack two 12-bit values into 3 bytes, Pro Controller format."""
        return bytes([a & 0xff, ((b << 4) & 0xf0) | ((a >> 8) & 0x0f), (b >> 4) & 0xff])

    def axis(self, code, v, invert=False):
        """evdev absolute value -> Switch stick position 0..4095 (center 2048).

        Y is inverted: evdev reports min at the top, the Switch wants max there.
        """
        mn, mx = self.ranges.get(code, (0, 65535))
        rng = max(1, mx - mn)
        n = max(0.0, min(1.0, (v - mn) / rng))
        if abs(n - 0.5) < DEADZONE:
            n = 0.5
        elif invert:
            n = 1.0 - n
        return round(n * 4095)

    def trigger(self, code, v):
        mn, mx = self.ranges.get(code, (0, 65535))
        return v > mn + (mx - mn) * TRIGGER_FRACTION

    def buf(self):
        """12 bytes of controller data as seen by the Switch (after report ID+count)."""
        lx, ly, rx, ry = self.sticks
        l, r = self.pack(lx, ly), self.pack(rx, ry)
        return bytes([0x81, self.btn[0], self.btn[1], self.btn[2],
                      l[0], l[1], l[2], r[0], r[1], r[2], 0x00])

    def on_event(self, etype, code, value):
        if etype == EV_KEY:
            m = KEY_MAP.get(code)
            if m:
                self.setbit(m[0], m[1], bool(value))
        elif etype == EV_ABS:
            if code == AXIS_LX:
                self.sticks[0] = self.axis(code, value)
            elif code == AXIS_LY:
                self.sticks[1] = self.axis(code, value, invert=True)
            elif code == ABS_RX:      # 3: USB xpad right stick X
                self.sticks[2] = self.axis(code, value)
            elif code == ABS_RY:      # 4: USB xpad right stick Y
                self.sticks[3] = self.axis(code, value, invert=True)
            elif code == 0x09:        # GAS: BLE right stick X
                self.sticks[2] = self.axis(code, value)
            elif code == 0x0a:        # BRAKE: BLE right stick Y
                self.sticks[3] = self.axis(code, value, invert=True)
            elif code == AXIS_LT:
                self.setbit(2, 7, self.trigger(code, value))  # LT -> ZL
            elif code == AXIS_RT:
                self.setbit(0, 7, self.trigger(code, value))  # RT -> ZR
            elif code == ABS_HAT0X:
                self.setbit(2, 3, value < 0)
                self.setbit(2, 2, value > 0)
            elif code == ABS_HAT0Y:
                self.setbit(2, 1, value < 0)
                self.setbit(2, 0, value > 0)


def spi_payload(p):
    """Build SPI-read reply data for a UART request p, or None if unknown."""
    addrl, addrh, length = p[11], p[12], p[15]
    page = SPI_ROM.get(addrh)
    if page is None or addrl + length > len(page):
        return None
    return list(p[11:16]) + list(page[addrl:addrl + length])


def uart_frame(pad, sub, count, ack, data):
    """Full 64-byte 0x21 UART response frame."""
    ackb = 0x00
    if ack:
        ackb = 0x80
        if data:
            ackb |= sub
    frame = bytes([0x21, count]) + pad.buf() + bytes([ackb, sub]) + bytes(data)
    return frame + b"\x00" * (64 - len(frame))


def input_frame(pad, count):
    """Full 64-byte 0x30 input report frame."""
    frame = bytes([0x30, count]) + pad.buf()
    return frame + b"\x00" * (64 - len(frame))


def on_uart(pad, p):
    """Handle a 0x01 UART command from the Switch; returns (count, ack, sub, data)."""
    sub, count = p[10], p[1]
    if sub == 0x01:    # bluetooth manual pairing
        return count, True, sub, [0x03, 0x01]
    if sub == 0x02:    # device info
        return count, True, sub, [0x03, 0x48, 0x03, 0x02] + list(reversed(MAC)) + [0x03, 0x01]
    if sub == 0x10:    # SPI flash read
        data = spi_payload(p)
        return count, data is not None, sub, data or []
    if sub == 0x21:    # NFC/IR MCU config
        return count, True, sub, [0x01, 0x00, 0xff, 0x00, 0x03, 0x00, 0x05, 0x01]
    # 0x03 input mode, 0x04 trigger times, 0x08 shipment, 0x30 lights,
    # 0x38 home light, 0x40/0x41 IMU, 0x48 vibration: empty ack.
    return count, True, sub, []


class Bridge:
    def __init__(self, pad):
        self.pad = pad
        self.fd = os.open(HIDG, os.O_RDWR | os.O_SYNC)
        self.lock = threading.Lock()
        self.count = 0
        self.running = threading.Event()   # 0x30 stream enabled by the Switch
        self.stop = threading.Event()

    def write(self, report_id, count, payload=b""):
        frame = bytes([report_id, count]) + bytes(payload)
        frame += b"\x00" * (64 - len(frame))
        with self.lock:
            try:
                os.write(self.fd, frame)
            except OSError as e:
                print("write failed:", e, file=sys.stderr)

    def sender(self):
        while not self.stop.is_set():
            if self.running.is_set():
                self.write(0x30, self.count, self.pad.buf())
                self.count = (self.count + 1) & 0xff
            self.stop.wait(TICK)

    def responder(self):
        while not self.stop.is_set():
            try:
                p = os.read(self.fd, 64)
            except OSError:
                break
            if not p:
                break
            if p[0] == 0x01:
                count, ack, sub, data = on_uart(self.pad, p)
                self.uart(ack, sub, count, data)
            elif p[0] in (0x80, 0x08):
                self.on_hid(p)

    def on_hid(self, p):
        sub = p[1]
        if sub == 0x01:    # mac address request
            self.write(0x81, sub, bytes([0x00, 0x03]) + MAC)
        elif sub == 0x04:  # enable USB HID joystick reports
            self.running.set()
            self.write(0x81, sub)
        elif sub == 0x05:  # disable (revert to Bluetooth)
            self.running.clear()
            self.write(0x81, sub)
        else:              # 0x02 handshake, 0x03 baudrate
            self.write(0x81, sub)

    def uart(self, ack, sub, count, data):
        ackb = 0x00
        if ack:
            ackb = 0x80
            if data:
                ackb |= sub
        self.write(0x21, count, self.pad.buf() + bytes([ackb, sub]) + bytes(data))

    def close(self):
        self.stop.set()
        os.close(self.fd)


def abs_axes(caps):
    """EV_ABS entries as {code: (min, max)} across python-evdev versions."""
    abss = caps.get(EV_ABS, {})
    if not hasattr(abss, "keys"):        # (code, AbsInfo) pairs
        abss = {c: a for c, a in abss}
    out = {}
    for code, a in abss.items():
        if hasattr(a, "min"):
            out[code] = (a.min, a.max)
        else:
            out[code] = (a[0], a[1])
    return out


def find_controller():
    from evdev import ecodes, list_devices, InputDevice
    for path in list_devices():
        try:
            dev = InputDevice(path)
            caps = dev.capabilities()
            keys = caps.get(ecodes.EV_KEY, [])
            if ecodes.BTN_A in keys and ecodes.ABS_X in abs_axes(caps):
                return dev
            dev.close()
        except OSError:
            pass
    return None


def reader(pad, stop):
    from evdev import ecodes
    while not stop.is_set():
        dev = find_controller()
        if dev is None:
            pad.reset()
            stop.wait(SCAN_SECONDS)
            continue
        pad.ranges.update(abs_axes(dev.capabilities()))
        print("controller:", dev.name, dev.path, flush=True)
        try:
            for ev in dev.read_loop():
                if stop.is_set():
                    break
                pad.on_event(ev.type, ev.code, ev.value)
        except OSError:
            pass
        print("controller disconnected")
        pad.reset()


def selftest():
    pad = Pad()
    pad.on_event(EV_KEY, BTN_B, 1)          # Xbox B -> Switch A
    assert pad.btn[0] == 0x08, hex(pad.btn[0])
    pad.on_event(EV_ABS, ABS_HAT0X, -1)     # dpad left
    assert pad.btn[2] == 0x08, hex(pad.btn[2])
    assert pad.buf()[1] == 0x08 and pad.buf()[3] == 0x08
    pad.on_event(EV_KEY, BTN_B, 0)
    pad.on_event(EV_ABS, ABS_HAT0X, 0)
    assert pad.btn == bytearray(3)

    assert pad.axis(0x00, 32768) == 2048    # center
    assert pad.axis(0x00, 0) == 0           # left
    assert pad.axis(0x00, 65535) == 4095    # right
    assert pad.axis(0x01, 0, invert=True) == 4095     # stick up
    assert pad.axis(0x01, 65535, invert=True) == 0    # stick down
    pad.on_event(EV_ABS, AXIS_LT, 65535)
    assert pad.btn[2] == 0x80               # LT -> ZL
    pad.on_event(EV_ABS, AXIS_LT, 0)

    assert Pad.pack(2048, 2048) == bytes([0x00, 0x08, 0x80])
    frame = input_frame(pad, 0x42)
    assert len(frame) == 64 and frame[0] == 0x30 and frame[1] == 0x42 and frame[2] == 0x81

    # SPI read of the colors at 0x6050: reply echoes addr+len then the data
    req = bytearray(64)
    req[1], req[10], req[11], req[12], req[15] = 7, 0x10, 0x50, 0x60, 0x0d
    payload = spi_payload(req)
    assert payload[:5] == [0x50, 0x60, 0x00, 0x00, 0x0d]
    assert len(payload) == 5 + 13

    reply = uart_frame(pad, 0x10, 7, True, payload)
    assert len(reply) == 64 and reply[0] == 0x21 and reply[1] == 7
    # controller data is indices 1..12 (count doubles as the timestamp byte),
    # then ack, subcmd echo, addr, padding, len, data at index 20
    assert reply[13] == 0x80 | 0x10 and reply[14] == 0x10 and reply[19] == 0x0d
    assert reply[20] == 0x32 and reply[21] == 0x32 and reply[22] == 0x32  # body color

    print("selftest OK")


def main():
    if "--selftest" in sys.argv:
        selftest()
        return
    pad = Pad()
    if not os.path.exists(HIDG):
        sys.exit(f"{HIDG} not found - run gadget.sh first (as root)")
    bridge = Bridge(pad)
    print("switchpad: talking over", HIDG)
    threading.Thread(target=bridge.responder, daemon=True).start()
    threading.Thread(target=bridge.sender, daemon=True).start()
    try:
        reader(pad, bridge.stop)
    except KeyboardInterrupt:
        pass
    finally:
        bridge.close()


if __name__ == "__main__":
    main()
