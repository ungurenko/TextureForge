"""Verify the shipped translations and ensure metadata choices never affect pixels."""
import json
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "bin/textureforge"
LABELS = json.loads((ROOT / "locales/en.json").read_text())


def export(folder, op, *args):
    subprocess.run([CLI, op, *args, "--size", "64", "--backend", "cpu", "--out", folder],
                   check=True, stdout=subprocess.DEVNULL)
    return json.loads((folder / ("family.json" if op == "family" else "recipe.json")).read_text())


def check(tmp):
    presets = {p.stem for p in (ROOT / "presets").glob("*.json")}
    assert presets == set(LABELS["presets"])
    assert {p.stem for p in (ROOT / "families").glob("*.json")} == set(LABELS["families"])
    assert not re.search("[А-Яа-яЁё]", json.dumps(LABELS, ensure_ascii=False))
    pairs = 0
    for key in sorted(presets):
        preset = json.loads((ROOT / f"presets/{key}.json").read_text())
        en, ru = tmp / (key+"-en"), tmp / (key+"-ru")
        a = export(en, "generate", "--material", key, "--language", "en")
        b = export(ru, "generate", "--material", key, "--language", "ru")
        assert b["name"] == preset["name"] and b["description"] == preset["description"]
        assert a == {**b, **LABELS["presets"][key]}
        expected = 19 if key.startswith("studio_") else 17
        pairs += expected
        assert len(list(en.glob("*.png"))) == len(list(ru.glob("*.png"))) == expected
        for image in en.glob("*.png"):
            assert image.read_bytes() == (ru / image.name).read_bytes(), (key, image.name)
    for key, labels in LABELS["families"].items():
        out = tmp / ("family-"+key)
        family = export(out, "family", "--family", key, "--language", "en")
        assert family["name"] == labels["name"] and family["motif"] == labels["motif"]
        for member in family["presets"]:
            recipe = json.loads((out / member / "recipe.json").read_text())
            assert recipe["name"] == LABELS["presets"][member]["name"]
    source = tmp / "custom.json"
    source.write_text(json.dumps({"extends":"silver","name":"Свой материал","description":"My description"}))
    custom = export(tmp / "custom", "render", "--recipe", source, "--language", "en")
    assert custom["name"] == "Свой материал" and custom["description"] == "My description"
    bad = subprocess.run([CLI, "generate", "--language", "invalid", "--out", tmp/"invalid"], capture_output=True)
    assert bad.returncode != 0 and not (tmp/"invalid").exists()
    print(f"PASS {len(presets)} bilingual presets, {pairs} identical PNG pairs, families, user text and invalid language")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as work:
        check(Path(work))
