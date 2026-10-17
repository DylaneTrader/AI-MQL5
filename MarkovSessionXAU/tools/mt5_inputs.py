#!/usr/bin/env python3
"""
Lit les inputs d'un EA .mq5 et produit :
  - un fichier .set (Strategy Tester -> Paramètres -> Charger), avec plages d'optimisation ;
  - le bloc [TesterInputs] d'un fichier de configuration du testeur en ligne de commande.

Les énumérations (de l'EA et ENUM_TIMEFRAMES) sont converties en entiers, comme MT5 l'attend.

Usage :
    python tools/mt5_inputs.py Experts/MarkovSessionXAU.mq5 --set Presets/MarkovSessionXAU.set
    python tools/mt5_inputs.py Experts/MarkovSessionXAU.mq5 --tester-inputs --override InpUseDriftFilter=true
"""

import argparse
import re
import sys
from pathlib import Path

TIMEFRAMES = {
    "PERIOD_CURRENT": 0, "PERIOD_M1": 1, "PERIOD_M2": 2, "PERIOD_M3": 3, "PERIOD_M4": 4,
    "PERIOD_M5": 5, "PERIOD_M6": 6, "PERIOD_M10": 10, "PERIOD_M12": 12, "PERIOD_M15": 15,
    "PERIOD_M20": 20, "PERIOD_M30": 30, "PERIOD_H1": 16385, "PERIOD_H2": 16386,
    "PERIOD_H3": 16387, "PERIOD_H4": 16388, "PERIOD_H6": 16390, "PERIOD_H8": 16392,
    "PERIOD_H12": 16396, "PERIOD_D1": 16408, "PERIOD_W1": 32769, "PERIOD_MN1": 49153,
}

# Plages d'optimisation proposées dans le .set : nom -> (début, pas, fin, optimiser ?)
RANGES = {
    "InpMarkovOrder":    (1, 1, 3, True),
    "InpTrainBars":      (1000, 1000, 5000, False),
    "InpNeutralK":       (0.2, 0.1, 0.8, False),
    "InpMinStateObs":    (20, 10, 100, False),
    "InpProbMin":        (0.36, 0.02, 0.50, True),
    "InpEdgeMin":        (0.04, 0.02, 0.20, True),
    "InpDriftHorizon":   (4, 4, 48, False),
    "InpSessionLookbackDays": (2, 2, 20, False),
    "InpMinRR":          (0.5, 0.25, 2.0, False),
    "InpMaxTPAtrMult":   (0.0, 1.0, 8.0, False),
    "InpATRPeriod":      (7, 7, 28, False),
    "InpSLAtrMult":      (1.0, 0.25, 3.0, True),
    "InpRiskPercent":    (0.5, 0.25, 2.0, False),
    "InpEntryStartHour": (0, 1, 8, False),
    "InpEntryEndHour":   (14, 1, 20, False),
}

INPUT_RE = re.compile(r"^\s*s?input\s+([\w ]+?)\s+(Inp\w+)\s*=\s*([^;]+);", re.MULTILINE)
ENUM_RE = re.compile(r"\benum\s+(\w+)\s*\{(.*?)\}", re.DOTALL)


def strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    return re.sub(r"//[^\n]*", "", text)


def parse_enums(text: str) -> dict:
    values = dict(TIMEFRAMES)
    for _, body in ENUM_RE.findall(strip_comments(text)):
        current = -1
        for item in body.split(","):
            item = item.strip()
            if not item:
                continue
            if "=" in item:
                name, val = (s.strip() for s in item.split("=", 1))
                current = int(val, 0)
            else:
                name = item
                current += 1
            values[name] = current
    return values


def parse_inputs(text: str) -> list:
    inputs = []
    for type_str, name, value in INPUT_RE.findall(text):
        inputs.append({"name": name, "type": type_str.strip(), "value": value.strip()})
    return inputs


def normalize_value(inp: dict, enums: dict):
    """Renvoie (valeur texte, catégorie) ; catégorie dans int|double|bool|string|enum|color."""
    t, v = inp["type"], inp["value"]
    if t == "string":
        return v.strip('"'), "string"
    if t == "bool":
        return v.lower(), "bool"
    if t == "color":
        return v, "color"
    if t in ("double", "float"):
        return v, "double"
    if t in ("int", "long", "uint", "ulong", "short", "ushort", "char", "uchar"):
        return v, "int"
    if v in enums:
        return str(enums[v]), "enum"
    return v, "int"


def set_line(name: str, value: str, kind: str, with_ranges: bool) -> str:
    if kind == "string":
        return f"{name}={value}"
    if kind == "bool":
        return f"{name}={value}||false||0||true||N"
    if kind == "enum":
        return f"{name}={value}||{value}||0||{value}||N"
    if with_ranges and name in RANGES:
        start, step, stop, opt = RANGES[name]
        return f"{name}={value}||{start}||{step}||{stop}||{'Y' if opt else 'N'}"
    step = "1" if kind == "int" else "0.1"
    return f"{name}={value}||{value}||{step}||{value}||N"


def build_lines(ea_path: Path, overrides: dict, with_ranges: bool) -> list:
    text = ea_path.read_text(encoding="utf-8-sig", errors="replace")
    enums = parse_enums(text)
    names = set()
    lines = []
    for inp in parse_inputs(text):
        name = inp["name"]
        names.add(name)
        if name in overrides:
            inp = dict(inp, value=overrides[name])
        value, kind = normalize_value(inp, enums)
        if kind == "color":
            continue   # purement cosmétique : valeur par défaut de l'EA
        lines.append(set_line(name, value, kind, with_ranges))
    unknown = set(overrides) - names
    if unknown:
        sys.exit(f"Inputs inconnus : {', '.join(sorted(unknown))}")
    return lines


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("ea_file", type=Path)
    ap.add_argument("--set", dest="set_file", type=Path, help="écrit un fichier .set (ANSI, avec plages)")
    ap.add_argument("--tester-inputs", action="store_true", help="affiche le bloc [TesterInputs]")
    ap.add_argument("--override", action="append", default=[], metavar="NOM=VALEUR")
    args = ap.parse_args()

    overrides = {}
    for item in args.override:
        if "=" not in item:
            sys.exit(f"Surcharge invalide (attendu NOM=VALEUR) : {item}")
        k, v = item.split("=", 1)
        overrides[k.strip()] = v.strip()

    if args.set_file:
        lines = build_lines(args.ea_file, overrides, with_ranges=True)
        header = [f"; Preset {args.ea_file.stem} - Strategy Tester MT5",
                  "; Format : Nom=valeur||debut||pas||fin||Y/N (Y = parametre optimise)"]
        args.set_file.parent.mkdir(parents=True, exist_ok=True)
        # ANSI (lu par MT5) plutôt qu'UTF-16 : le fichier reste lisible dans les diffs git
        args.set_file.write_text("\r\n".join(header + lines) + "\r\n", encoding="cp1252")
        print(f"Fichier .set écrit : {args.set_file} ({len(lines)} inputs)")
    if args.tester_inputs:
        print("\n".join(build_lines(args.ea_file, overrides, with_ranges=False)))
    if not args.set_file and not args.tester_inputs:
        ap.print_help()


if __name__ == "__main__":
    main()
