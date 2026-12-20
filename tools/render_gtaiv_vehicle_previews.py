#!/usr/bin/env python3
"""Render the trainer's GTA IV vehicle catalog from the user's own vehicles.img."""

from __future__ import annotations

import argparse
import concurrent.futures
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image


ENTRY = re.compile(r'\{"([^"]+)",\s*0x([0-9a-fA-F]+)u\}')


def joaat(value: str) -> int:
    h = 0
    for byte in value.lower().encode("ascii"):
        h = (h + byte) & 0xFFFFFFFF
        h = (h + (h << 10)) & 0xFFFFFFFF
        h ^= h >> 6
    h = (h + (h << 3)) & 0xFFFFFFFF
    h ^= h >> 11
    h = (h + (h << 15)) & 0xFFFFFFFF
    return h


def read_catalog(path: Path) -> list[tuple[str, int]]:
    rows = [(label, int(hash_text, 16)) for label, hash_text in ENTRY.findall(path.read_text())]
    if not rows:
        raise RuntimeError(f"No VehicleModel entries found in {path}")
    if len({model_hash for _, model_hash in rows}) != len(rows):
        raise RuntimeError("The trainer catalog contains duplicate model hashes")
    return rows


def prepare_preview(source: Path, destination: Path) -> None:
    with Image.open(source) as opened:
        image = opened.convert("RGBA")
        bbox = image.getbbox()
        if bbox is None:
            raise RuntimeError(f"Rendered image is fully transparent: {source}")
        image = image.crop(bbox)
        image.thumbnail((600, 340), Image.Resampling.LANCZOS)
        canvas = Image.new("RGBA", (640, 380), (0, 0, 0, 0))
        canvas.alpha_composite(image, ((640 - image.width) // 2, (380 - image.height) // 2))
        canvas.save(destination, format="PNG", optimize=True)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--openrage", required=True, type=Path)
    parser.add_argument("--game-dir", required=True, type=Path)
    parser.add_argument("--catalog", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()

    for required in (args.openrage, args.game_dir / "GTAIV.exe", args.game_dir / "pc" / "vehicles.img", args.catalog):
        if not required.exists():
            raise FileNotFoundError(required)

    catalog = read_catalog(args.catalog)
    args.output.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="gtaiv-vehicles-") as temp:
        extracted = Path(temp)
        command = [
            str(args.openrage), "--game", str(args.game_dir),
            "extract", "pc/vehicles.img", "--out", str(extracted),
        ]
        result = subprocess.run(command, text=True, capture_output=True)
        if result.returncode:
            raise RuntimeError("OpenRAGE could not extract vehicles.img:\n" + result.stdout + result.stderr)

        models: dict[int, Path] = {}
        for file in extracted.rglob("*"):
            if file.is_file() and file.suffix.lower() == ".wft":
                model_hash = joaat(file.stem)
                models.setdefault(model_hash, file)

        missing = [(label, model_hash) for label, model_hash in catalog if model_hash not in models]
        if missing:
            details = ", ".join(f"{label} (0x{model_hash:08X})" for label, model_hash in missing)
            raise RuntimeError(f"{len(missing)} catalog models have no matching .wft in vehicles.img: {details}")

        def render(item: tuple[str, int]) -> tuple[str, int, str]:
            label, model_hash = item
            model_file = models[model_hash]
            relative = model_file.relative_to(extracted).as_posix()
            virtual_path = f"pc/vehicles.img/{relative}"
            raw = args.output / f".{model_hash:08X}.raw.png"
            final = args.output / f"{model_hash:08X}.png"
            run = subprocess.run(
                [str(args.openrage), "--game", str(args.game_dir), "model", virtual_path, "--render", str(raw)],
                text=True, capture_output=True,
            )
            if run.returncode:
                raise RuntimeError(f"{label} ({virtual_path}) failed:\n{run.stdout}\n{run.stderr}")
            prepare_preview(raw, final)
            raw.unlink(missing_ok=True)
            return label, model_hash, model_file.name

        completed: list[tuple[str, int, str]] = []
        with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
            futures = [pool.submit(render, item) for item in catalog]
            for future in concurrent.futures.as_completed(futures):
                completed.append(future.result())
                if len(completed) % 10 == 0 or len(completed) == len(catalog):
                    print(f"Rendered {len(completed)}/{len(catalog)} vehicles", flush=True)

    completed.sort(key=lambda row: next(i for i, item in enumerate(catalog) if item[1] == row[1]))
    manifest = [
        {"label": label, "model_hash": f"{model_hash:08X}", "image": f"{model_hash:08X}.png", "source_model": source}
        for label, model_hash, source in completed
    ]
    (args.output / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    pngs = list(args.output.glob("*.png"))
    if len(pngs) != len(catalog):
        raise RuntimeError(f"Expected {len(catalog)} PNG previews, found {len(pngs)}")
    print(f"SUCCESS: {len(pngs)} local vehicle previews generated in {args.output}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:
        print(f"ERROR: {error}", file=sys.stderr)
        raise SystemExit(1)
