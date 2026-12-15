# U1 Screen Tag Write

Write the filament you pick on the **Snapmaker U1** touchscreen straight to the spool's NFC tag in an **Anycubic ACE 2 Pro**. No extra app, no server.

Pick the material and colour for a channel on the U1 screen as usual. A few seconds later the tag on the spool in that ACE slot is rewritten as an OpenSpool tag with that material, colour and brand.

## Requirements

- Snapmaker U1 running [paxx12 Extended Firmware](https://github.com/paxx12-snapmaker-u1/SnapmakerU1-Extended-Firmware). It auto-includes `extended/klipper/*.cfg`.
- multiACE in **multi** mode with an ACE 2 Pro on ACE2-Open community firmware. You need tag write support, `ACE_TAG_WRITE`.
- NTAG213/215/216 tags on the spools.

## Install

1. In Fluidd or Mainsail, open the config files and go to `extended/klipper/`.
2. Upload `screen_tag_write.cfg` there.
3. Restart Klipper (`FIRMWARE_RESTART` or the restart button).

The watcher starts about 10 s after Klipper is ready.

## How it works

Every 2 s, a delayed G-code compares what the U1 screen holds for each channel (`print_task_config`: type, colour, vendor) with what it saw last time. When you change a channel and the change stays the same for about 6 s, it runs:

```
ACE_TAG_WRITE ACE=0 SLOT=<n> MATERIAL=<type> COLOR=<RRGGBB> BRAND="<vendor>"
```

Channel *n* on the screen maps to slot *n* on the first ACE.

It only writes when all of these are true:

- The printer is not printing or paused, and no swap, unload-all or tag job is running.
- The slot holds a spool **and is not feeding a toolhead**. Writing turns the spool to find the tag.
- The tag doesn't already carry that material and colour.

It never raises an error. A spool without a tag just logs a "no tag" result.

**Workflow:** insert the spool, set or confirm the filament on the screen, wait about 20 s for the spool to turn, write and turn back, then press **Load**.

## Visual confirmation

The stock U1 screen can't show custom text or icons from Klipper (`M117` is ignored), so the chamber light and the ACE LEDs are used instead. This applies to every tag read and write.

| Event | Light |
|---|---|
| Tag being read or written | Chamber light blinks once a second |
| Done OK | 3 quick chamber-light flashes, then the ACE LEDs blink (5 s after a write, 2 s after a read) |
| Failed or no tag | Chamber light stays on for 2.5 s |

Afterwards the chamber light goes back to how it was. Nothing lights up while printing.

multiACE reports some successful reads as `no tag read`. A read also counts as OK when the slot's tag data changed, or when that message comes back while a tagged spool is in the slot.

## Commands

| Command | What it does |
|---|---|
| `SCREEN_TAG_WRITE ENABLE=0\|1` | Turn the watcher off or on (default on) |
| `SCREEN_TAG_WRITE LIGHTS=0\|1` | Turn the light confirmation off or on (default on) |
| `SCREEN_TAG_WRITE_STATUS` | Show what it last saw for each channel |

## Notes

- The brand is written to the tag, but multiACE and the U1 screen show it as Generic. That comes from the firmware.
- Only the first ACE (`ACE=0`) is handled.
- Uninstall: delete the file from `extended/klipper/` and restart Klipper.
