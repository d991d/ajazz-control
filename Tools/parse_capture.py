#!/usr/bin/env python3
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
"""Annotate a USBPcap capture of the AJAZZ Windows software.

    pip3 install pyshark
    python3 parse_capture.py capture.pcapng [--all] [--csv out.csv]

Prints one line per host->device control transfer, labels the opcode against
docs/PROTOCOL.md, and flags anything the documentation does not explain. The
unexplained lines are the interesting ones.
"""
import argparse
import csv
import sys
from collections import Counter

OPCODES = {
    0x01: "GET_FIRMWARE_VERSION",
    0x02: "SAVE (rtc/screen)",
    0x05: "SET_KEYCODE",
    0x07: "SETTINGS_BATCH",
    0x08: "RGB_STATIC_ZONE",
    0x09: "RGB_EFFECT_ZONE",
    0x0A: "RGB_BUFFER",
    0x0B: "RGB_BRIGHTNESS",
    0x0C: "SET_LAYER",
    0x0D: "MACRO_UPLOAD",
    0x0E: "COMMIT_EEPROM",
    0x13: "RGB_MODE",
    0x18: "ENVELOPE_START",
    0x20: "PERKEY_RGB / BATTERY",
    0x28: "SET_TIME",
    0x72: "SCREEN_BULK_BEGIN",
    0x7F: "SCREEN_CHUNKED_BEGIN",
    0xF0: "ENVELOPE_FINISH",
    0xF5: "PERKEY_READBACK",
}


def classify(payload):
    """Return (label, detail) for a 64- or 65-byte control payload."""
    if not payload:
        return "EMPTY", ""
    # Wire byte 0 is the report id; the vendor buffer usually starts 00 04 <op>.
    body = payload[1:] if payload[0] == 0x00 else payload
    if not body:
        return "EMPTY", ""

    if body[0] == 0x04 and len(body) > 1:
        op = body[1]
        label = OPCODES.get(op, "UNKNOWN op 0x%02X" % op)
        return label, describe(op, body)

    if body[0] == 0x00 and len(body) > 2:
        if body[2] == 0x5A:
            year = 2000 + body[3]
            return "TIME_DATA", "%04d-%02d-%02d %02d:%02d:%02d dow=%d" % (
                year, body[4], body[5], body[6], body[7], body[8], body[10])
        if body[1] == 0x20:
            return "BATTERY_QUERY" if body[2] == 0x01 else "PERKEY 0x20 sub 0x%02X" % body[2], ""

    if body[0] == 0x7F:
        total = body[4] | (body[5] << 8) | (body[6] << 16)
        return "SCREEN_HEADER", "lcd=%d total_chunks=%d" % (body[3], total)

    if body[0] & 0x80:
        index = body[1] | (body[2] << 8) | ((body[0] & 0x7F) << 16)
        return "SCREEN_CHUNK", "index=%d" % index

    return "RAW", ""


def describe(op, body):
    if op == 0x28:
        return "preamble, byte8=0x%02X" % (body[8] if len(body) > 8 else 0)
    if op == 0x13:
        return "mode envelope begin"
    if op == 0x05 and len(body) > 6:
        return "layer=%d row=%d col=%d code=0x%02X%02X" % (
            body[2], body[3], body[4], body[5], body[6])
    if op == 0x0B and len(body) > 2:
        return "brightness=%d" % body[2]
    if op == 0x20 and len(body) > 8:
        return "sub=0x%02X mode_byte8=0x%02X mode_byte9=0x%02X" % (
            body[2], body[8], body[9] if len(body) > 9 else 0)
    if op == 0x72 and len(body) > 9:
        return "lcd=%d blocks=%d" % (body[2], body[8] | (body[9] << 8))
    if op == 0x07 and len(body) > 12:
        return ("sub=0x%02X win=%d altf4=%d alttab=%d fn=%d sleep=%d resp=%d"
                % (body[2], body[5], body[6], body[7], body[8], body[9], body[11]))
    return ""


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("capture")
    parser.add_argument("--all", action="store_true",
                        help="include screen chunks (there are thousands)")
    parser.add_argument("--csv", help="also write a CSV")
    options = parser.parse_args()

    try:
        import pyshark
    except ImportError:
        sys.exit("pyshark is not installed:  pip3 install pyshark")

    capture = pyshark.FileCapture(options.capture, include_raw=True, use_json=True)
    rows = []
    counts = Counter()
    chunk_indices = []

    for number, packet in enumerate(capture):
        try:
            raw = bytes.fromhex(packet.usb.capdata.replace(":", ""))
        except AttributeError:
            try:
                raw = bytes(packet.get_raw_packet())[27:]
            except Exception:
                continue
        if not raw:
            continue
        label, detail = classify(list(raw))
        counts[label] += 1
        if label == "SCREEN_CHUNK":
            chunk_indices.append(int(detail.split("=")[1]))
            if not options.all:
                continue
        rows.append((number, label, detail, raw.hex(" ")))

    width = max((len(r[1]) for r in rows), default=10)
    for number, label, detail, hexed in rows:
        print("#%-6d %-*s %-42s %s" % (number, width, label, detail, hexed[:96]))

    print("\n--- summary ---")
    for label, count in counts.most_common():
        print("  %-28s %d" % (label, count))

    if chunk_indices:
        print("\n--- screen chunks ---")
        print("  count      : %d" % len(chunk_indices))
        print("  index range: %d..%d" % (min(chunk_indices), max(chunk_indices)))
        gaps = [b - a for a, b in zip(chunk_indices, chunk_indices[1:]) if b - a != 1]
        print("  gaps       : %s" % ("none (contiguous)" if not gaps else gaps[:20]))
        print("\n  If the count is 2315, the stream has no 256-byte header.")
        print("  If it is 2324, it does. That single number settles open question 1.")

    if options.csv:
        with open(options.csv, "w", newline="") as handle:
            writer = csv.writer(handle)
            writer.writerow(["packet", "label", "detail", "hex"])
            writer.writerows(rows)
        print("\nwrote %s" % options.csv)


if __name__ == "__main__":
    main()
