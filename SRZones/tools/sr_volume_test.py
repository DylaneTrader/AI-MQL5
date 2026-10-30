"""Les nœuds de volume améliorent-ils la tenue des zones ? Test regroupé sur plusieurs marchés.

Lit les fichiers evenements.parquet de sr_study.py (un par marché) et compare, sur les contacts :
  - zones avec nœud de volume (POC, VAH, VAL ou HVN dans la zone) contre zones sans nœud ;
  - le même écart à largeur de zone égale (quartiles de largeur) : une zone large rebondit
    plus souvent par simple géométrie, et les zones larges contiennent plus souvent un nœud ;
  - zones avec nœud contre témoins avec nœud (le nœud seul, sans support / résistance).
Intervalles à 95 % par bootstrap des semaines.

Usage : python -X utf8 sr_volume_test.py --events <parquet,...> --out <json>
"""
import argparse
import json

import numpy as np
import pandas as pd


def width_matched(d):
    """Écart nœud - sans nœud des zones réelles, moyenne pondérée sur les quartiles de largeur."""
    r = d[d.grp == "reel"]
    out, w = [], []
    for _, g in r.groupby("wq"):
        a, b = g[g.vnode == True].win, g[g.vnode == False].win
        if len(a) > 5 and len(b) > 5:
            out.append(a.mean() - b.mean())
            w.append(len(a))
    return float(np.average(out, weights=w)) if w else float("nan")


def stats(d):
    def m(g, n):
        return d[(d.grp == g) & (d.vnode == n)].win.mean()
    return {"zone avec nœud - zone sans nœud": m("reel", True) - m("reel", False),
            "zone avec nœud - zone sans nœud, à largeur égale": width_matched(d),
            "zone avec nœud - témoin avec nœud": m("reel", True) - m("temoin", True),
            "témoin avec nœud - témoin sans nœud": m("temoin", True) - m("temoin", False)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--events", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--boot", type=int, default=1000)
    args = ap.parse_args()
    ev = pd.concat([pd.read_parquet(p) for p in args.events.split(",")], ignore_index=True)
    c = ev[ev.kind == "contact"].copy()
    c["wk"] = c["t"] // (7 * 86400)
    c["wq"] = pd.qcut(c["width"], 4, labels=False, duplicates="drop")
    est = stats(c)
    rng = np.random.default_rng(11)
    weeks = c["wk"].unique()
    by_week = dict(tuple(c.groupby("wk")))
    boots = {k: [] for k in est}
    for _ in range(args.boot):
        d = pd.concat([by_week[w] for w in rng.choice(weeks, len(weeks))])
        for k, v in stats(d).items():
            boots[k].append(v)
    res = {"marches": sorted(ev["marche"].unique().tolist()) if "marche" in ev else [],
           "taux": {f"{g} {'avec' if n else 'sans'} nœud": dict(rebond=float(c[(c.grp == g) & (c.vnode == n)].win.mean()),
                                                              n=int(((c.grp == g) & (c.vnode == n)).sum()),
                                                              largeur_atr=float(c[(c.grp == g) & (c.vnode == n)].width.mean()))
                    for g in ("reel", "temoin") for n in (True, False)},
           "ecarts": {k: dict(ecart=float(v), ic_bas=float(np.percentile(boots[k], 2.5)),
                              ic_haut=float(np.percentile(boots[k], 97.5))) for k, v in est.items()}}
    for k, v in res["taux"].items():
        print(f"  {k:18s} rebond {v['rebond']:.3f}  n={v['n']:6d}  largeur {v['largeur_atr']:.2f} ATR")
    for k, v in res["ecarts"].items():
        print(f"  {k:50s} {v['ecart']:+.3f} [{v['ic_bas']:+.3f} ; {v['ic_haut']:+.3f}]")
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(res, f, ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
