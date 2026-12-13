#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.9"
# dependencies = ["jeepney"]
# ///
"""
Disable the virtual headless monitor and make RDP display primary.
Run when RDP connection is detected.
"""
import fcntl
import os
import sys

from jeepney import DBusAddress, new_method_call
from jeepney.io.blocking import open_dbus_connection
from jeepney.wrappers import unwrap_msg

IFACE = 'org.gnome.Mutter.DisplayConfig'
DISPLAY_CONFIG = DBusAddress('/org/gnome/Mutter/DisplayConfig', bus_name=IFACE, interface=IFACE)
LOCKFILE = '/tmp/fix-rdp.lock'

def call(bus, method, signature=None, body=()):
    """Call a DisplayConfig method; an error reply or 25 s without one raises."""
    message = new_method_call(DISPLAY_CONFIG, method, signature, body)
    return unwrap_msg(bus.send_and_get_reply(message, timeout=25))

def get_state():
    # jeepney needs the address in the environment; libdbus used to fall back to this socket.
    os.environ.setdefault('DBUS_SESSION_BUS_ADDRESS',
                          f"unix:path={os.environ.get('XDG_RUNTIME_DIR', f'/run/user/{os.getuid()}')}/bus")
    bus = open_dbus_connection(bus='SESSION')
    state = call(bus, 'GetCurrentState')
    return bus, state[0], state[1], state[2]

def fix_rdp_displays():
    bus, serial, monitors, logical_monitors = get_state()

    rdp = None
    others = []
    for m in monitors:
        conn = m[0][0]
        if conn.startswith('Meta-'):
            rdp = m
        else:
            others.append(m)

    if not rdp:
        print("No RDP display found")
        return

    connector = rdp[0][0]
    modes = rdp[1]
    if not modes:
        print("No modes available")
        return

    selected_mode_info = modes[0]
    selected_mode = selected_mode_info[0]
    supported_scales = [float(s) for s in selected_mode_info[5]]

    # Pick best scale: 2.0 if supported, else highest scale <= 2.0, else 1.0
    if 2.0 in supported_scales:
        target_scale = 2.0
    else:
        candidates = [s for s in supported_scales if s <= 2.0]
        target_scale = max(candidates) if candidates else 1.0

    # Check if RDP is already the only logical monitor at correct scale
    if len(logical_monitors) == 1:
        lm = logical_monitors[0]
        lm_connectors = [mon[0] for mon in lm[5]]
        current_scale = float(lm[2])
        if lm_connectors == [connector] and current_scale == target_scale:
            print(f"{connector} is already the only display at {target_scale}x")
            return
    print(f"Found RDP display: {connector}")
    print(f"Using mode: {selected_mode}")
    if others:
        print(f"Disabling: {', '.join(m[0][0] for m in others)}")

    # Remove monitors.xml before reconfiguring to prevent stale mode crashes
    monitors_xml = os.path.expanduser('~/.config/monitors.xml')
    if os.path.exists(monitors_xml):
        os.remove(monitors_xml)
        print(f"Removed stale {monitors_xml}")

    new_logical_monitors = [(
        0,      # x
        0,      # y
        target_scale,
        0,      # transform
        True,   # primary
        [(connector, selected_mode, {})],
    )]

    try:
        call(bus, 'ApplyMonitorsConfig', 'uua(iiduba(ssa{sv}))a{sv}', (
            serial,
            1,  # method 1 = temporary, no prompt, reverts on logout
            new_logical_monitors,
            {},
        ))
        print(f"Success: {connector} is now the only display")
    except Exception as e:
        print(f"ApplyMonitorsConfig failed: {e}")

if __name__ == "__main__":
    lock = open(LOCKFILE, 'w')
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        print("Another instance is running, exiting")
        sys.exit(0)
    try:
        fix_rdp_displays()
    finally:
        fcntl.flock(lock, fcntl.LOCK_UN)
        lock.close()
