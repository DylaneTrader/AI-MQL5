#!/usr/bin/env python3
"""
Résume un backtest MT5 : statistiques du rapport HTML du testeur + analyse du journal CSV de l'EA
(sorties par motif, par sens, par année, par session ciblée, en multiples de R).

Usage :
    python tools/parse_report.py --report build/runs/baseline/report.htm \
                                 --trades build/runs/baseline/trades.csv \
                                 --out build/runs/baseline/summary.md
"""

import argparse
import csv
import html
import re
from collections import defaultdict
from datetime import datetime
from pathlib import Path

CONTRACT_SIZE = 100.0   # XAUUSD : 100 onces par lot (journaux antérieurs à la v1.20, sans risk_money)

# (libellé du rapport en français, libellé en anglais, libellé affiché) : le rapport suit la langue du terminal
KEYS = [
    ("Dépôt initial", "Initial Deposit", "Dépôt initial"),
    ("Profit Total Net", "Total Net Profit", "Profit net total"),
    ("Profit brut", "Gross Profit", "Profit brut"),
    ("Perte brut", "Gross Loss", "Perte brute"),
    ("Facteur de profit", "Profit Factor", "Facteur de profit"),
    ("Remboursement attendu", "Expected Payoff", "Espérance par trade"),
    ("Facteur de récupération", "Recovery Factor", "Facteur de récupération"),
    ("Ratio de Sharpe", "Sharpe Ratio", "Ratio de Sharpe"),
    ("Solde Drawdown Maximal", "Balance Drawdown Maximal", "DD max (solde)"),
    ("Fond Drawdown Maximal", "Equity Drawdown Maximal", "DD max (equity)"),
    ("Nb trades", "Total Trades", "Trades"),
    ("Positions Longues (gagnées %)", "Long Trades (won %)", "Achats (gagnés %)"),
    ("Positions Courtes (gagnées %)", "Short Trades (won %)", "Ventes (gagnées %)"),
    ("Positions gagnantes (% du total)", "Profit Trades (% of total)", "Trades gagnants"),
    ("Moyenne position gagnante", "Average profit trade", "Gain moyen"),
    ("Moyenne position perdante", "Average loss trade", "Perte moyenne"),
    ("Durée maximale de tenue de position", "Maximal position holding time", "Durée max d'une position"),
    ("Qualité de l'Historique", "History Quality", "Qualité de l'historique"),
]


def decode(raw: bytes) -> str:
    if raw[:2] in (b"\xff\xfe", b"\xfe\xff"):
        return raw.decode("utf-16")
    for enc in ("utf-8-sig", "cp1252"):
        try:
            return raw.decode(enc)
        except UnicodeDecodeError:
            continue
    return raw.decode("latin-1")


def read_report(path: Path) -> dict:
    text = decode(path.read_bytes())
    stats = {}
    for row in re.findall(r"<tr[^>]*>(.*?)</tr>", text, flags=re.S | re.I):
        cells = [html.unescape(re.sub(r"<[^>]+>", "", c)).strip()
                 for c in re.findall(r"<td[^>]*>(.*?)</td>", row, flags=re.S | re.I)]
        cells = [c for c in cells if c]
        i = 0
        while i < len(cells) - 1:
            if cells[i].endswith(":"):
                label = cells[i][:-1].strip()
                stats.setdefault(label, cells[i + 1])
                i += 2
            else:
                i += 1
    return stats


def to_dt(s: str) -> datetime:
    return datetime.strptime(s, "%Y.%m.%d %H:%M:%S")


def num(s, default=None):
    try:
        return float(s)
    except (TypeError, ValueError):
        return default


def detail_value(detail: str, key: str):
    m = re.search(rf"\b{key} ([0-9.]+)", detail or "")
    return float(m.group(1)) if m else None


def analyse_trades(path: Path) -> dict:
    """Une entrée par position : les sorties partielles sont additionnées, le motif de sortie est la
    suite des motifs (ex. PARTIEL+SL_PROTEGE), les excursions sont celles de la dernière sortie."""
    with path.open(encoding="cp1252", newline="") as f:
        rows = list(csv.DictReader(f))
    opened = {}
    exits = defaultdict(list)
    orders = {"limits": 0, "cancels": {}}
    for r in rows:
        action = r["action"]
        if action == "LIMIT":
            orders["limits"] += 1
        elif action == "CANCEL":
            orders["cancels"][r["reason"]] = orders["cancels"].get(r["reason"], 0) + 1
        elif action in ("BUY", "SELL"):
            opened[r["ticket"]] = r
        elif action == "EXIT" and r["ticket"] in opened:
            exits[r["ticket"]].append(r)

    trades = []
    for ticket, e in opened.items():
        outs = exits.get(ticket)
        if not outs:
            continue   # position encore ouverte à la fin du test
        last = outs[-1]
        price, sl, lot = float(e["price"]), float(e["sl"]), float(e["lot"])
        # Risque en devise du compte journalisé depuis la v1.20 ; journaux plus anciens : or (100 onces par lot)
        risk_money = num(e.get("risk_money")) or abs(price - sl) * lot * CONTRACT_SIZE
        profit = sum(float(x["profit"]) for x in outs)
        reason = "+".join(dict.fromkeys(x["reason"] for x in outs))
        planned_rr = num(e["reason"].split()[-1], float("nan")) if e["reason"].startswith("RR") else float("nan")
        detail = e.get("detail") or ""
        trades.append({
            "side": e["side"], "open": to_dt(e["datetime"]), "close": to_dt(last["datetime"]),
            "profit": profit, "r": profit / risk_money if risk_money > 0 else 0.0,
            "reason": reason, "target": e["target"], "planned_rr": planned_rr,
            "p_up": float(e["p_up"] or 0), "p_down": float(e["p_down"] or 0),
            "strategy": e.get("strategy") or "MARKOV",
            "score": int(e["score"]) if (e.get("score") or "").strip() else None,
            "conf": [c for c in (e.get("confluences") or "").split("+") if c],
            "entry_type": e.get("entry_type") or "",
            "p_sess": detail_value(detail, "pSess"),
            "sess_rr": detail_value(detail, "sessRR"),
            "runup": detail_value(detail, "runup"),
            "mfe": num(last.get("mfe_r")),
            "mae": num(last.get("mae_r")),
        })
    return {"trades": trades, "orders": orders}


def excursion_table(trades) -> str:
    """Excursions maximales (en R) par motif de sortie, et part des trades ayant atteint x R."""
    groups = defaultdict(list)
    for t in trades:
        groups[t["reason"]].append(t)
    groups["Tous"] = list(trades)
    levels = (0.5, 1.0, 1.5, 2.0, 3.0)
    lines = ["| Sortie | Trades | MFE moyen | MFE médian | MAE moyen | " + " | ".join(f"≥ {x:g} R" for x in levels) + " |",
             "|---|---:|---:|---:|---:|" + "---:|" * len(levels)]
    for k in sorted(groups, key=lambda s: (s == "Tous", s)):
        g = groups[k]
        mfe = sorted(t["mfe"] for t in g)
        med = mfe[len(mfe) // 2] if len(mfe) % 2 else (mfe[len(mfe) // 2 - 1] + mfe[len(mfe) // 2]) / 2
        cells = [str(len(g)), f"{sum(mfe) / len(g):.2f}", f"{med:.2f}", f"{sum(t['mae'] for t in g) / len(g):.2f}"]
        cells += [f"{sum(1 for v in mfe if v >= x) / len(g):.0%}" for x in levels]
        lines.append(f"| {k} | " + " | ".join(cells) + " |")
    return "\n".join(lines)


def confluence_table(trades) -> str:
    """Pour chaque confluence : résultats des trades où elle est présente, puis absente."""
    names = sorted({c for t in trades for c in t["conf"]})
    lines = ["| Confluence | Présente : trades | gagnants | R moyen | Absente : trades | gagnants | R moyen |",
             "|---|---:|---:|---:|---:|---:|---:|"]
    for name in names:
        cells = []
        for present in (True, False):
            g = [t for t in trades if (name in t["conf"]) == present]
            if g:
                wins = sum(1 for t in g if t["profit"] > 0) / len(g)
                cells += [str(len(g)), f"{wins:.0%}", f"{sum(t['r'] for t in g) / len(g):+.2f}"]
            else:
                cells += ["0", "-", "-"]
        lines.append(f"| {name} | " + " | ".join(cells) + " |")
    return "\n".join(lines)


def p_sess_bucket(p):
    if p is None:
        return "n/d"
    if p >= 1.0:
        return "1.00 (déjà prise)"
    for lo, hi in ((0.0, 0.3), (0.3, 0.4), (0.4, 0.5), (0.5, 0.6), (0.6, 1.0)):
        if lo <= p < hi:
            return f"{lo:.1f}-{hi:.1f}"
    return "n/d"


def group_table(trades, key_fn, title):
    groups = defaultdict(list)
    for t in trades:
        groups[key_fn(t)].append(t)
    lines = [f"| {title} | Trades | Gagnants | P&L ($) | R moyen |", "|---|---:|---:|---:|---:|"]
    for k in sorted(groups):
        g = groups[k]
        wins = sum(1 for t in g if t["profit"] > 0)
        pnl = sum(t["profit"] for t in g)
        avg_r = sum(t["r"] for t in g) / len(g)
        lines.append(f"| {k} | {len(g)} | {wins / len(g):.0%} | {pnl:,.2f} | {avg_r:+.2f} |")
    return "\n".join(lines)


def summarize(report: Path, trades_csv: Path, title: str) -> str:
    out = [f"# {title}", ""]
    if report and report.exists():
        stats = read_report(report)
        out += ["## Statistiques du testeur", "", "| Indicateur | Valeur |", "|---|---|"]
        for fr, en, label in KEYS:
            value = stats.get(fr, stats.get(en))
            if value is not None:
                out.append(f"| {label} | {value} |")
        out.append("")
    if trades_csv and trades_csv.exists():
        analysis = analyse_trades(trades_csv)
        trades, orders = analysis["trades"], analysis["orders"]
        if trades:
            n = len(trades)
            wins = [t for t in trades if t["profit"] > 0]
            hold = sum((t["close"] - t["open"]).total_seconds() for t in trades) / n / 3600
            rr = [t["planned_rr"] for t in trades if t["planned_rr"] == t["planned_rr"]]
            out += ["## Journal de l'EA", "",
                    f"- Trades : {n} ; gagnants : {len(wins) / n:.1%} ; "
                    f"R moyen : {sum(t['r'] for t in trades) / n:+.3f}",
                    f"- R:R visé moyen (TP / SL) : {sum(rr) / len(rr):.2f}" if rr else "",
                    f"- Durée moyenne : {hold:.1f} h", "",
                    group_table(trades, lambda t: t["reason"], "Sortie"), "",
                    group_table(trades, lambda t: t["side"], "Sens"), "",
                    group_table(trades, lambda t: t["open"].year, "Année"), "",
                    group_table(trades, lambda t: " ".join(t["target"].split()[:2]), "Cible"), ""]
            with_exc = [t for t in trades if t["mfe"] is not None and t["mae"] is not None]
            if with_exc:
                out += ["## Excursions maximales (multiples du risque initial)", "",
                        "MFE : plus grand gain latent atteint ; MAE : plus grande perte latente.", "",
                        excursion_table(with_exc), ""]
            smc = [t for t in trades if t["strategy"] == "SMC"]
            if smc:
                cancels = ", ".join(f"{k} {v}" for k, v in sorted(orders["cancels"].items()))
                filled_limits = sum(1 for t in smc if t["entry_type"] != "MARCHE")
                out += ["## Détail SMC", "",
                        f"- Ordres limites posés : {orders['limits']} ; exécutés : {filled_limits} ; "
                        f"annulés : {sum(orders['cancels'].values())} ({cancels or 'aucun'})",
                        "",
                        group_table(smc, lambda t: t["score"], "Confluences (sur 7)"), "",
                        group_table(smc, lambda t: t["entry_type"], "Entrée"), "",
                        confluence_table(smc), "",
                        group_table(smc, lambda t: p_sess_bucket(t["p_sess"]),
                                    "P(chaîne de sessions) dans le sens du trade"), ""]
        else:
            out += ["Aucun trade dans le journal.", ""]
    return "\n".join(line for line in out if line is not None)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--report", type=Path)
    ap.add_argument("--trades", type=Path)
    ap.add_argument("--out", type=Path)
    ap.add_argument("--title", default="Résumé du backtest")
    args = ap.parse_args()
    text = summarize(args.report, args.trades, args.title)
    print(text)
    if args.out:
        args.out.write_text(text + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
