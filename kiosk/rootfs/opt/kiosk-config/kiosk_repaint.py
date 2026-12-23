#!/usr/bin/python3
import subprocess
import sys

from Xlib import display


def get_luakit_window(display_obj):
    try:
        output = subprocess.check_output(
            ['xdotool', 'search', '--onlyvisible', '--class', 'luakit'],
            stderr=subprocess.DEVNULL,
            timeout=2,
        )
        windows = output.decode('utf-8', 'replace').strip().splitlines()
        if windows:
            return display_obj.create_resource_object('window', int(windows[0].strip()))
    except Exception:
        pass
    return None


def main():
    display_obj = display.Display(':0')
    args = sys.argv[1:]

    if len(args) >= 5 and args[0] == 'rect':
        try:
            x, y, width, height = map(int, args[1:5])
        except Exception:
            return 1
        window = get_luakit_window(display_obj)
        if window is None:
            return 1
        window.clear_area(x, y, width, height, True)
        display_obj.sync()
        return 0

    window = None
    if args:
        try:
            window = display_obj.create_resource_object('window', int(args[0]))
        except Exception:
            window = None
    if window is None:
        window = get_luakit_window(display_obj)
    if window is None:
        return 1

    geometry = window.get_geometry()
    window.clear_area(0, 0, geometry.width, geometry.height, True)
    display_obj.sync()
    return 0


if __name__ == '__main__':
    sys.exit(main())
