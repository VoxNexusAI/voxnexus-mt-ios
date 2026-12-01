#!/usr/bin/env python3
"""Prints the UDID of an available simulator with the given name on the newest iOS runtime.

  xcrun simctl list devices available -j | scripts/pick-simulator.py "iPhone 17"
"""
import json
import re
import sys


def version(runtime):
    m = re.search(r"iOS-(\d+)-(\d+)", runtime)
    return (int(m.group(1)), int(m.group(2))) if m else (0, 0)


def main():
    name = sys.argv[1]
    devices = json.load(sys.stdin)["devices"]
    found = [(version(runtime), d["udid"]) for runtime, ds in devices.items() if "iOS" in runtime
             for d in ds if d["name"] == name and d.get("isAvailable", True)]
    if not found:
        sys.exit(f"no available simulator named {name!r}")
    print(max(found)[1])


if __name__ == "__main__":
    main()
