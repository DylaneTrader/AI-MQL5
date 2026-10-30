"""Écrit les presets .set de SRZones (valeurs par défaut lues dans SRZones.mq5, puis surcharges).

Usage : python -X utf8 make_presets.py [--install]
  --install : copie aussi les presets dans MQL5\\Presets des terminaux Exness et FundedNext.
"""
import os
import re
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SRC = os.path.join(ROOT, "SRZones.mq5")
OUT = os.path.join(ROOT, "Presets")
TERMINALS = ["53785E099C927DB68A545C249CDBCE06", "89FE26BBBAB28C077BBF5FA8C1B4DF1C"]   # Exness, FundedNext

# Valeurs des énumérations MQL5 utilisées dans les presets
ENUMS = {"PERIOD_CURRENT": 0, "PERIOD_M5": 5, "PERIOD_M15": 15, "PERIOD_M30": 30, "PERIOD_H1": 16385,
         "PERIOD_H4": 16388, "PERIOD_D1": 16408, "PERIOD_W1": 32769,
         "DISPLAY_CHART_ONLY": 0, "DISPLAY_PANEL_ONLY": 1, "DISPLAY_BOTH": 2,
         "true": "true", "false": "false"}
COLORS = {"clrCrimson": 3937500, "clrSeaGreen": 5737262, "clrGoldenrod": 2139610, "clrSlateGray": 9470064,
          "clrSteelBlue": 11829830, "clrDarkOrange": 36095}

PRESETS = {
    # Graphique M15 ou M5, or et paires majeures : les réglages par défaut
    "SRZones_Intraday_M15": {},
    # Scalping M5 : pivots M5, M15, H1, H4 ; ATR M15 ; zones plus serrées
    "SRZones_Scalping_M5": {"InpTF2": "PERIOD_M15", "InpTF3": "PERIOD_H1", "InpTF4": "PERIOD_H4",
                            "InpATRTimeframe": "PERIOD_M15", "InpMaxDistanceATR": "15", "InpVPDays": "2",
                            "InpContextTF1": "PERIOD_H1", "InpContextTF2": "PERIOD_M15"},
    # Swing H1 / H4 : pivots H1, H4, D1, W1 ; ATR H4
    "SRZones_Swing_H1": {"InpTF2": "PERIOD_H4", "InpTF3": "PERIOD_D1", "InpTF4": "PERIOD_W1",
                         "InpATRTimeframe": "PERIOD_H4", "InpLookbackBars": "300", "InpExtendBars": "15",
                         "InpVPDays": "20", "InpContextTF1": "PERIOD_D1", "InpContextTF2": "PERIOD_H4"},
    # Compte de prop firm : peu de zones, seulement les fortes, alertes sur le mobile
    "SRZones_Prop_Alertes": {"InpZonesPerSide": "2", "InpMinStrength": "40", "InpAlertMinStrength": "70",
                             "InpAlertPopup": "false", "InpAlertPush": "true", "InpShowRoundLevels": "false"},
}


def read_inputs():
    inputs = []
    pat = re.compile(r"^\s*input\s+(?!group)\S+\s+(\w+)\s*=\s*([^;]+);")
    with open(SRC, encoding="utf-8") as f:
        for line in f:
            m = pat.match(line)
            if m:
                inputs.append((m.group(1), m.group(2).strip()))
    return inputs


def to_set_value(v):
    v = v.strip().strip('"')
    if v in ENUMS:
        return str(ENUMS[v])
    if v in COLORS:
        return str(COLORS[v])
    return v


def main():
    os.makedirs(OUT, exist_ok=True)
    inputs = read_inputs()
    for name, over in PRESETS.items():
        lines = [f"; {name} - SRZones"]
        for key, default in inputs:
            lines.append(f"{key}={to_set_value(over.get(key, default))}")
        path = os.path.join(OUT, name + ".set")
        with open(path, "w", encoding="utf-16") as f:   # UTF-16 avec BOM, comme les presets écrits par MT5
            f.write("\r\n".join(lines) + "\r\n")
        print("preset :", path)
        if "--install" in sys.argv:
            for t in TERMINALS:
                dst = os.path.join(os.environ["APPDATA"], "MetaQuotes", "Terminal", t, "MQL5", "Presets")
                if os.path.isdir(dst):
                    shutil.copy2(path, dst)


if __name__ == "__main__":
    main()
