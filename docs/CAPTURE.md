# Capturing the real thing from a Windows VM

Everything marked DECOMPILE in `PROTOCOL.md` is a reading of a disassembled
binary. Some of it will be wrong — the reference project has already corrected
two byte transpositions in this exact protocol. One good capture converts the
whole document from "probably" to "yes".

You have a Windows VM, which is enough.

## What you need

- The AJAZZ configuration software for the AK980 V2, installed in the VM.
- [Wireshark](https://www.wireshark.org/download.html) for Windows, installing
  **USBPcap** when the installer offers it. USBPcap is the component that
  actually captures; Wireshark just reads it.
- USB passthrough from the host to the VM.

## Passthrough, per hypervisor

**Parallels** — Devices → USB & Bluetooth → select the AJAZZ keyboard. Parallels
sometimes claims HID devices for the host; if the keyboard does not appear inside
Windows, set Preferences → Devices → "When a new external device is plugged in"
to "Ask me what to do", then replug.

**VMware Fusion** — Virtual Machine → USB & Bluetooth → Connect. Fusion's default
of routing keyboards to the host is the usual reason this fails; check
`usb.generic.allowHID = "TRUE"` in the `.vmx` file.

**UTM** — USB device passthrough only works with the QEMU backend, not Apple
Virtualization. If you are on the Apple backend you will need to switch.

A composite HID device is the awkward case here: the keyboard exposes several
interfaces and the host may keep the boot keyboard while passing the rest. That
is actually fine — the vendor collection is the one we need, and losing typing
into the VM is survivable when the config app is doing the work.

## Capturing

1. Start Wireshark, choose the USBPcap interface the keyboard sits on
   (USBPcap1, USBPcap2 — try each; the right one shows traffic when you type).
2. Filter to just this device once you know its address:
   `usb.device_address == N`
3. Start the capture **before** opening the AJAZZ software.
4. In the app, do exactly one thing, then stop. One capture per feature is far
   easier to read than one long session.

## The captures worth taking, in priority order

1. **Upload a still image to the screen.** This is the big one — it settles the
   header-offset question, the byte order, and output-vs-feature reports all at
   once. Use a deliberately asymmetric image (text works well) so orientation is
   unambiguous.
2. **Upload a short GIF, 3–4 frames.** Shows how frame count and per-frame
   delays are actually encoded.
3. **Set a per-key colour on exactly one key**, over USB and again over 2.4 GHz.
   Settles the mode-byte offset contradiction and the LED index map.
4. **Remap one key.** Gives us the row/column numbering for the 98-key layout,
   which no published source has for the V2.
5. **Record a two-keystroke macro.**
6. **Change one setting** (sleep timer is easy to isolate).

Save each as a separate `.pcapng`.

## Reading a capture

`Tools/parse_capture.py` in this repo turns a pcapng into annotated hex, labels
known opcodes, and flags anything that does not match `PROTOCOL.md`:

```bash
pip3 install pyshark
python3 Tools/parse_capture.py ~/Desktop/screen-upload.pcapng
```

Send me the output, or the `.pcapng` itself, and I will fold the corrections into
the Swift builders.

## If passthrough refuses to work

There is a fallback that needs no VM at all: point Chrome at a WebHID page and
drive the keyboard from the browser, logging every packet. It cannot observe the
official Windows app, so it proves nothing about what the vendor *does* — but it
is a fast way to test whether a hypothesis *works*, which for our purposes is
most of the value. Ask and I will build it.
