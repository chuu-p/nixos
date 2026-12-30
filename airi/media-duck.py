#!/usr/bin/env python3
"""Pause playing media while AIRI is speaking, then resume it afterwards.

Watches PipeWire/PulseAudio sink inputs for streams owned by AIRI and drives
playerctl for anything that was actually playing when AIRI started talking.
"""

import os
import queue
import re
import signal
import subprocess
import sys
import threading
import time

PAUSE_DELAY = 0.15
RESUME_DELAY = 1.2
POLL_AFTER_EVENT = 0.25

stop = threading.Event()
paused_players = set()
speaking = False
resume_timer = None
refresh_timer = None


def log(message):
    print(f"[airi-media-duck] {message}", file=sys.stderr, flush=True)


def run(cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=5).stdout
    except Exception:
        return ""


def airi_pids():
    pids = set()
    all_pids = []
    try:
        all_pids = [int(name) for name in os.listdir("/proc") if name.isdigit()]
    except OSError:
        return pids

    children = {}
    for pid in all_pids:
        try:
            with open(f"/proc/{pid}/cmdline", "rb") as handle:
                cmdline = handle.read().replace(b"\x00", b" ").decode("utf-8", "ignore").lower()
            with open(f"/proc/{pid}/stat", "r") as handle:
                stat = handle.read()
            ppid = int(stat.rsplit(")", 1)[1].split()[1])
            children.setdefault(ppid, []).append(pid)
            if "airi" in cmdline and pid != os.getpid():
                pids.add(pid)
        except (OSError, ValueError, IndexError):
            continue

    queue_pids = list(pids)
    while queue_pids:
        parent = queue_pids.pop()
        for child in children.get(parent, []):
            if child not in pids:
                pids.add(child)
                queue_pids.append(child)
    return pids


def airi_sink_inputs():
    pids = airi_pids()
    output = run(["pactl", "list", "sink-inputs"])
    active = set()
    blocks = re.split(r"(?m)^Sink Input #", output)[1:]
    for block in blocks:
        match = re.match(r"(\d+)", block)
        if not match:
            continue
        index = int(match.group(1))
        is_airi = False
        for key in ("application.name", "application.process.name", "application.process.binary", "media.name"):
            value_match = re.search(rf'^\s*{re.escape(key)} = "?([^"\n]*)"?', block, re.M)
            if value_match and "airi" in value_match.group(1).lower():
                is_airi = True
        pid_match = re.search(r'^\s*application\.process\.id = "?(\d+)"?', block, re.M)
        if pid_match and int(pid_match.group(1)) in pids:
            is_airi = True
        if is_airi:
            active.add(index)
    return active


def list_players():
    output = run(["playerctl", "-l"])
    return [line.strip() for line in output.splitlines() if line.strip()]


def player_status(player):
    return run(["playerctl", "-p", player, "status"]).strip()


def pause_players():
    global paused_players
    for player in list_players():
        if player_status(player) == "Playing":
            run(["playerctl", "-p", player, "pause"])
            paused_players.add(player)
            log(f"paused {player}")


def resume_players():
    global paused_players
    for player in list(paused_players):
        if player_status(player) == "Paused":
            run(["playerctl", "-p", player, "play"])
            log(f"resumed {player}")
    paused_players.clear()


def on_airi_audio_changed(active):
    global speaking, resume_timer, refresh_timer
    has_audio = bool(active)
    if has_audio:
        if resume_timer:
            resume_timer.cancel()
            resume_timer = None
        if not speaking:
            speaking = True
            pause_players()
    elif speaking:
        speaking = False
        if resume_timer:
            resume_timer.cancel()
        resume_timer = threading.Timer(RESUME_DELAY, finish_speaking)
        resume_timer.daemon = True
        resume_timer.start()


def finish_speaking():
    global resume_timer
    resume_timer = None
    if speaking:
        return
    if airi_sink_inputs():
        on_airi_audio_changed({1})
        return
    resume_players()


def refresh():
    global refresh_timer
    refresh_timer = None
    on_airi_audio_changed(airi_sink_inputs())


def schedule_refresh():
    global refresh_timer
    if refresh_timer:
        refresh_timer.cancel()
    refresh_timer = threading.Timer(POLL_AFTER_EVENT, refresh)
    refresh_timer.daemon = True
    refresh_timer.start()


def on_signal(_signum, _frame):
    stop.set()


def main():
    global speaking
    signal.signal(signal.SIGTERM, on_signal)
    signal.signal(signal.SIGINT, on_signal)

    events = queue.Queue()

    def pactl_reader():
        proc = subprocess.Popen(
            ["pactl", "subscribe"],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            bufsize=1,
        )
        for line in proc.stdout:
            events.put(line)
            if stop.is_set():
                break
        proc.terminate()

    threading.Thread(target=pactl_reader, daemon=True).start()
    initial = airi_sink_inputs()
    if initial:
        speaking = True
        pause_players()

    while not stop.is_set():
        try:
            line = events.get(timeout=0.5)
        except queue.Empty:
            continue
        if "sink-input" in line and ("new" in line or "remove" in line):
            schedule_refresh()

    if resume_timer:
        resume_timer.cancel()
    if refresh_timer:
        refresh_timer.cancel()
    resume_players()


if __name__ == "__main__":
    main()
