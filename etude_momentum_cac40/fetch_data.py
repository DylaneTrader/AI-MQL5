#!/usr/bin/env python3
"""
Télécharge les cours quotidiens des valeurs du CAC 40 depuis Yahoo Finance, et l'indice CAC 40 (^FCHI).
Cache : data/close_split.parquet (ajusté des divisions), data/close_adj.parquet, data/index.parquet.

Deux univers :
  - "actuel" : les 40 membres de la composition de décembre 2025 (biais du survivant) ;
  - "élargi" : les 40 actuels plus d'anciens membres encore cotés (Alstom, Atos, Vivendi, Sodexo, Worldline,
    Teleperformance, Valeo, Edenred, Technip Energies, Arkema), pour mesurer ce biais.

Usage : python fetch_data.py
"""

from pathlib import Path

import pandas as pd
import yfinance as yf

CURRENT = {
    "AC.PA": "Accor", "AI.PA": "Air Liquide", "AIR.PA": "Airbus", "MT.AS": "ArcelorMittal", "CS.PA": "Axa",
    "BNP.PA": "BNP Paribas", "EN.PA": "Bouygues", "BVI.PA": "Bureau Veritas", "CAP.PA": "Capgemini",
    "CA.PA": "Carrefour", "ACA.PA": "Crédit Agricole", "BN.PA": "Danone", "DSY.PA": "Dassault Systèmes",
    "FGR.PA": "Eiffage", "ENGI.PA": "Engie", "EL.PA": "EssilorLuxottica", "ERF.PA": "Eurofins Scientific",
    "ENX.PA": "Euronext", "RMS.PA": "Hermès", "KER.PA": "Kering", "OR.PA": "L'Oréal", "LR.PA": "Legrand",
    "MC.PA": "LVMH", "ML.PA": "Michelin", "ORA.PA": "Orange", "RI.PA": "Pernod Ricard", "PUB.PA": "Publicis",
    "RNO.PA": "Renault", "SAF.PA": "Safran", "SGO.PA": "Saint-Gobain", "SAN.PA": "Sanofi",
    "SU.PA": "Schneider Electric", "GLE.PA": "Société Générale", "STLAP.PA": "Stellantis",
    "STMPA.PA": "STMicroelectronics", "HO.PA": "Thales", "TTE.PA": "TotalEnergies",
    "URW.PA": "Unibail-Rodamco-Westfield", "VIE.PA": "Veolia", "DG.PA": "Vinci",
}
FORMER = {
    "ALO.PA": "Alstom", "ATO.PA": "Atos", "VIV.PA": "Vivendi", "SW.PA": "Sodexo", "WLN.PA": "Worldline",
    "TEP.PA": "Teleperformance", "FR.PA": "Valeo", "EDEN.PA": "Edenred", "TE.PA": "Technip Energies",
    "AKE.PA": "Arkema",
}
START, END = "2000-01-01", "2026-10-17"


def main():
    out = Path(__file__).parent / "data"
    out.mkdir(exist_ok=True)
    tickers = list(CURRENT) + list(FORMER)
    # Close : ajusté des divisions seulement ; Adj Close : dividendes compris, mais faux avant 2008 chez Yahoo
    # (prix négatifs sur Crédit Agricole, sauts de +130 % sur Accor) : l'étude utilise Close.
    raw = yf.download(tickers, start=START, end=END, auto_adjust=False, progress=False, threads=True)
    close = raw["Close"].dropna(how="all")
    close.to_parquet(out / "close_split.parquet")
    raw["Adj Close"].dropna(how="all").to_parquet(out / "close_adj.parquet")
    idx = yf.download("^FCHI", start=START, end=END, auto_adjust=True, progress=False)["Close"]
    idx.to_parquet(out / "index.parquet")
    first = close.apply(lambda s: s.first_valid_index())
    last = close.apply(lambda s: s.last_valid_index())
    print(f"{close.shape[0]} jours, {close.shape[1]} titres ; indice : {len(idx)} jours")
    for t in tickers:
        print(f"{t:10} {(CURRENT | FORMER)[t]:28} {first.get(t)} -> {last.get(t)}")


if __name__ == "__main__":
    main()
