#!/usr/bin/env python3
"""Generate model-specific, conservative display labels for GTA IV vehicle Extras."""
from __future__ import annotations

import argparse
import json
from pathlib import Path

PARENT_CONTEXT = {
    "bonnet": "капот",
    "boot": "багажник",
    "bumper_f": "передний бампер",
    "bumper_r": "задний бампер",
    "windscreen": "лобовое стекло",
    "windscreen_r": "лобовое стекло",
    "door_dside_f": "левая передняя дверь",
    "door_pside_f": "правая передняя дверь",
    "forks_u": "верхняя передняя вилка",
    "chassis": "кузовной элемент",
    "bodyshell": "элемент кузова",
}
CHILD_CONTEXT = {
    "exhaust": "выхлопная система",
    "exhaust_2": "дополнительная выхлопная система",
    "windscreen_r": "лобовое стекло",
    "windscreen": "лобовое стекло",
    "window_lr": "заднее левое стекло",
    "window_rr": "заднее правое стекло",
    "door_dside_f": "левая передняя дверь",
    "door_pside_f": "правая передняя дверь",
}
CONTEXTS = [
    "кузовной элемент", "элемент кузова", "багажник", "передний бампер",
    "капот", "выхлопная система", "дополнительная выхлопная система",
    "задний бампер", "лобовое стекло", "элемент Extra 1",
    "элемент Extra 9", "заднее левое стекло", "верхняя передняя вилка",
    "левая передняя дверь", "правая передняя дверь", "заднее правое стекло",
    "элемент Extra 2", "элемент Extra 7",
]
CONTEXT_ID = {value: index for index, value in enumerate(CONTEXTS)}


def context_for(model: str, info: dict) -> str:
    labels: list[str] = []
    for node in info.get("bone_hierarchy", []):
        children = [child.get("name", "").lower() for child in node.get("children", [])]
        child_label = next((CHILD_CONTEXT[name] for name in children if name in CHILD_CONTEXT), None)
        chain = [part.get("name", "").lower() for part in node.get("parent_chain", [])[:-1]]
        direct_parent = chain[-1] if chain else ""
        parent = next(
            (name for name in reversed(chain)
             if name and not name.startswith("extra_") and name != model.lower()),
            "",
        )
        if child_label:
            labels.append(child_label)
        elif direct_parent.startswith("extra_"):
            labels.append("элемент Extra " + direct_parent.split("_", 1)[1])
        else:
            labels.append(PARENT_CONTEXT.get(parent, "кузовной элемент"))
    if not labels:
        return "кузовной элемент"
    # If multiple WFT nodes exist for one slot, prefer the most specific context.
    unique = list(dict.fromkeys(labels))
    if len(unique) == 1:
        return unique[0]
    return next((label for label in unique if label != "кузовной элемент"), unique[0])


def generate(source: Path, destination: Path) -> None:
    data = json.loads(source.read_text(encoding="utf-8"))
    rows: dict[tuple[int, int], str] = {}
    for vehicle in data.get("vehicles", []):
        model = str(vehicle.get("model", ""))
        try:
            model_hash = int(str(vehicle.get("model_hash", "0")), 16)
        except ValueError:
            continue
        for slot, info in vehicle.get("extras", {}).items():
            try:
                extra = int(slot.rsplit("_", 1)[1])
            except (ValueError, IndexError):
                continue
            if not 1 <= extra <= 9:
                continue
            has_geometry = (
                int(info.get("weighted_vertices", 0)) > 0
                or bool(info.get("separate_part_meshes"))
                or bool(info.get("part_instances"))
            )
            if has_geometry:
                rows[(model_hash, extra)] = context_for(model, info)

    lines = [
        "// Generated from GTA IV 1.0.8.0 vehicles.img WFT hierarchy audit.",
        "// Context labels are structural hints, not universal aftermarket part names.",
        "#pragma once", "", "#include <cstddef>", "#include <cstdint>", "",
        "namespace recomp::gen::trainer {", "",
        "struct VehicleExtraLabelInfo { uint32_t model_hash; uint8_t extra; uint8_t context; };",
        "inline constexpr VehicleExtraLabelInfo kVehicleExtraLabels[] = {",
    ]
    for (model_hash, extra), context in sorted(rows.items()):
        context_id = CONTEXT_ID.get(context, CONTEXT_ID["кузовной элемент"])
        lines.append(f"    {{0x{model_hash:08X}u, {extra}u, {context_id}u}},")
    lines += [
        "};",
        "inline constexpr size_t kVehicleExtraLabelCount =",
        "    sizeof(kVehicleExtraLabels) / sizeof(kVehicleExtraLabels[0]);", "",
        "inline constexpr const char* VehicleExtraContext(uint32_t model_hash, unsigned extra) {",
        "  for (const auto& entry : kVehicleExtraLabels) {",
        "    if (entry.model_hash != model_hash || entry.extra != extra) continue;",
        "    switch (entry.context) {",
    ]
    for index, context in enumerate(CONTEXTS):
        escaped = context.replace("\\", "\\\\").replace('"', '\\"')
        lines.append(f'      case {index}: return "{escaped}";')
    lines += [
        "      default: break;", "    }", "  }",
        '  return "кузовной элемент";', "}", "",
        "}  // namespace recomp::gen::trainer", "",
    ]
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text("\n".join(lines), encoding="utf-8")
    print(f"Generated {len(rows)} model-specific Extra labels: {destination}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("audit_json", type=Path)
    parser.add_argument("output_header", type=Path)
    args = parser.parse_args()
    generate(args.audit_json, args.output_header)


if __name__ == "__main__":
    main()
