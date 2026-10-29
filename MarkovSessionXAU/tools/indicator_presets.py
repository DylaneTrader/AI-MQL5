#!/usr/bin/env python3
"""
Presets de l'indicateur MarkovSessionXAU_Signal pour des serveurs en UTC+0, UTC+2 et UTC+3.

Les heures de l'EA (sessions, plage d'entrée, fermeture forcée, jours fériés US) sont en heure serveur et ont été
réglées pour Exness (UTC+0). Sur un serveur décalé, chacune est décalée d'autant, et InpServerGMTOffset est renseigné
(Kill Zones, annonces de 8h30 New York). Les directives de l'analyste sont désactivées hors UTC+0 : leurs dates et
fenêtres sont écrites en heure Exness.

Usage :
    python tools/indicator_presets.py --out Presets
"""

import argparse
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HOURS = ["InpAsiaStartHour", "InpLondonStartHour", "InpNYStartHour", "InpEntryStartHour", "InpEntryEndHour",
         "InpDailyCloseHour", "InpHolidayLastEntryHour", "InpHolidayCloseHour"]
DEFAULTS = {"InpAsiaStartHour": 22, "InpLondonStartHour": 7, "InpNYStartHour": 12, "InpEntryStartHour": 1,
            "InpEntryEndHour": 19, "InpDailyCloseHour": 20, "InpHolidayLastEntryHour": 14, "InpHolidayCloseHour": 16}


def set_lines(source: Path, overrides: list[str]) -> list[str]:
    tmp = ROOT / "build" / f"_{source.stem}.set"
    tmp.parent.mkdir(exist_ok=True)
    cmd = [sys.executable, "-X", "utf8", str(ROOT / "tools" / "mt5_inputs.py"), str(source), "--set", str(tmp)]
    for o in overrides:
        cmd += ["--override", o]
    subprocess.run(cmd, check=True, capture_output=True)
    lines = tmp.read_text(encoding="cp1252").splitlines()
    tmp.unlink()
    return lines


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=Path, default=ROOT / "Presets")
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    for offset in (0, 2, 3):
        over = [f"{k}={(v + offset) % 24}" for k, v in DEFAULTS.items()]
        assert all((v + offset) < 24 or k == "InpAsiaStartHour" for k, v in DEFAULTS.items()), offset
        over += [f"InpServerGMTOffset={offset}", f"InpUseDirectives={'true' if offset == 0 else 'false'}"]
        ea = set_lines(ROOT / "Experts" / "MarkovSessionXAU.mq5", over)
        ind = set_lines(ROOT / "Indicators" / "MarkovSessionXAU_Signal.mq5", [])
        path = a.out / f"MarkovSessionXAU_Signal_UTC+{offset}.set"
        header = [f"; MarkovSessionXAU_Signal : serveur en UTC+{offset} (heures de session et de fermeture décalées)"]
        path.write_text("\r\n".join(header + ea + [l for l in ind if not l.startswith(";")]) + "\r\n", encoding="cp1252")
        print(f"Preset écrit : {path}")


if __name__ == "__main__":
    main()
