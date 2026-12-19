#!/usr/bin/env python3
"""Check the item components Simply Light's block declarations carry.

Upstream's block items are `BaseBlockItem`, which implements `Equipable`
with the HEAD slot (`getEquipmentSlot` -> `EquipmentSlot.HEAD`), so every
one of the 160 block declarations must patch `minecraft:equippable` with
`slot = head`. The 16 lamp-post items are `LampPostItem`, which adds
`+4.0` attack damage and `-2.0` attack speed in the mainhand
(`createAttributes`), so exactly those declarations must also patch
`minecraft:attribute_modifiers` with those two entries.

Reads the declarations from the port root (the same files the package
build packs) and exits 1 on any mismatch. This is the unit-test analogue
for a content-only port: no crate exists, so the family rule is checked
against the declared data.

Usage: python3 tools/item_components_check.py
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
BLOCKS = PORT / "data/simplylight/horizon/block"

EQUIPPABLE_HEAD = {"slot": "head"}
LAMP_POST_ATTRIBUTES = [
    {
        "type": "minecraft:attack_damage",
        "id": "minecraft:base_attack_damage",
        "amount": 4.0,
        "operation": "add_value",
        "slot": "mainhand",
    },
    {
        "type": "minecraft:attack_speed",
        "id": "minecraft:base_attack_speed",
        "amount": -2.0,
        "operation": "add_value",
        "slot": "mainhand",
    },
]


def main() -> int:
    files = sorted(BLOCKS.glob("*.json"))
    if len(files) != 160:
        print(f"FAIL: {len(files)} block declarations, expected 160", file=sys.stderr)
        return 1
    failures: list[str] = []
    equipped = 0
    attributed = 0
    for path in files:
        decl = json.loads(path.read_text())
        ident = path.stem
        components = decl.get("components", {})
        if components.get("minecraft:equippable") != EQUIPPABLE_HEAD:
            failures.append(
                f"{ident}: minecraft:equippable is "
                f"{components.get('minecraft:equippable')!r}, expected {EQUIPPABLE_HEAD!r}"
            )
        else:
            equipped += 1
        attrs = components.get("minecraft:attribute_modifiers")
        if ident.startswith("lamp_post"):
            if attrs != LAMP_POST_ATTRIBUTES:
                failures.append(
                    f"{ident}: minecraft:attribute_modifiers is {attrs!r}, "
                    f"expected {LAMP_POST_ATTRIBUTES!r}"
                )
            else:
                attributed += 1
        elif attrs is not None:
            failures.append(f"{ident}: unexpected minecraft:attribute_modifiers {attrs!r}")
    for line in failures:
        print(f"FAIL: {line}", file=sys.stderr)
    if failures:
        return 1
    print(
        f"PASS: {equipped}/160 block items carry minecraft:equippable "
        f"slot=head, {attributed}/16 lamp-post items carry the +4.0 attack "
        f"damage and -2.0 attack speed modifiers, and no other item does"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
