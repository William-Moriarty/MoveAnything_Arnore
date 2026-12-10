# MoveAnything (Arnore)

A fork of MoveAnything (Wagthaa, Resike and others) for **WoW Forever** (Interface 16001).
Move, scale, hide and change the transparency of almost any part of the interface. `/move` opens it.

## What's different from the fork it came from

- **Frame list rebuilt for Forever.** Every entry is a frame the Forever client really has
  (`MainActionBar`, `BuffFrame`, `BagsBar`, `MicroMenuContainer`, `PartyFrame`, `PlayerSpellsFrame`...).
  The old list was largely pre-10.0 names that don't exist any more. Anything else can still be
  added by name with `/move FrameName`.
- **The old "virtual movers" are gone** (separate action buttons, buff buttons, bag placeholders, pet
  battle pieces, loot alerts...). On this client those are single frames, listed directly. Only the
  three tooltip anchors remain.
- **No bag re-layout, no "UI panel" movers, no replaced Blizzard functions.**
- **Options** are in the game's Options window (AddOns > MoveAnything); the `O` button opens them.
- **Locks hook the frame itself**, never the shared widget metatable, so other addons' frames are untouched.
- Removed options: "Disable bag container hook" (bags are ordinary frames now).

Settings are saved separately from the original MoveAnything, so nothing carries over from it.
Don't run both at once: they share the same global names.

The original addon is All Rights Reserved; this fork is for personal use.
