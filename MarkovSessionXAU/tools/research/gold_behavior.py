#!/usr/bin/env python3
"""
Comportement intraday de l'or, à partir des barres M1 en cache (fetch_rates.py).

Par défaut, seul l'échantillon d'apprentissage (01/03/2022 -> 31/12/2024) est étudié : les périodes de
validation (2021 -> 02/2022 et 2025 -> 2026) restent intactes pour tester ce qui sera tiré de cette étude.

Questions :
  1. Volatilité et dérive par heure (UTC = heure serveur Exness) et par jour de la semaine.
  2. Tendance ou retour à la moyenne : autocorrélation et ratios de variance (M5, M15, H1).
  3. Une session prédit-elle la suivante ? (Asie 22h-7h, Londres 7h-12h, New York 12h-21h)
  4. Prise de liquidité : quand une session prend le haut ou le bas de la précédente, le prix continue-t-il
     ou se retourne-t-il ?
  5. Les niveaux de session non liquidés (TP de la v1.10) attirent-ils le prix ? Taux d'atteinte réel
     comparé au taux attendu pour un niveau quelconque à la même distance.
  6. Heure du plus haut et du plus bas du jour ; journées de tendance.
  7. Persistance de la volatilité ; minutes des annonces économiques.

Usage :
    python tools/research/gold_behavior.py --data build/data/XAUUSDm_M1.parquet --out reports/etude_or
"""

import argparse
from pathlib import Path

import matplotlib
import numpy as np
import pandas as pd

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

DAY_SHIFT = pd.Timedelta(hours=2)   # jour de trading = [J-1 22h ; J 22h) : ouverture de l'Asie à 22h
EOD_LAST_BAR = 20 * 60 + 30          # dernière bougie M15 avant la fermeture forcée de 20h45 (minutes)
ENTRY_FROM, ENTRY_TO = 1 * 60, 19 * 60   # fenêtre d'entrée de l'EA (heure de clôture de la bougie)
LOOKBACK = pd.Timedelta(days=10)     # profondeur de recherche des sessions (InpSessionLookbackDays)


# ---------------------------------------------------------------------------------------------------
# Données
# ---------------------------------------------------------------------------------------------------
def load_m1(path: Path, start: str, end: str) -> pd.DataFrame:
    df = pd.read_parquet(path).set_index("time").sort_index()
    return df.loc[start:end]


def resample(m1: pd.DataFrame, rule: str) -> pd.DataFrame:
    out = m1.resample(rule, label="left", closed="left").agg(
        {"open": "first", "high": "max", "low": "min", "close": "last", "spread": "mean"})
    return out.dropna(subset=["open"])


def session_of(hours: np.ndarray) -> np.ndarray:
    return np.where((hours >= 22) | (hours < 7), 0, np.where(hours < 12, 1, 2))   # 0 Asie, 1 Londres, 2 NY


def tstat(x) -> float:
    x = np.asarray(x, dtype=float)
    x = x[np.isfinite(x)]
    if len(x) < 3 or x.std(ddof=1) == 0:
        return float("nan")
    return x.mean() / (x.std(ddof=1) / np.sqrt(len(x)))


def md_table(df: pd.DataFrame, floatfmt: dict = None) -> str:
    floatfmt = floatfmt or {}
    cols = list(df.columns)
    lines = ["| " + " | ".join([df.index.name or ""] + cols) + " |",
             "|---|" + "---:|" * len(cols)]
    for idx, row in df.iterrows():
        cells = []
        for c in cols:
            v = row[c]
            fmt = floatfmt.get(c, "{:.2f}")
            cells.append(fmt.format(v) if isinstance(v, (float, np.floating)) and np.isfinite(v) else str(v))
        lines.append(f"| {idx} | " + " | ".join(cells) + " |")
    return "\n".join(lines)


# ---------------------------------------------------------------------------------------------------
# 1. Profil horaire et hebdomadaire
# ---------------------------------------------------------------------------------------------------
def hourly_profile(m1: pd.DataFrame):
    h1 = resample(m1, "1h")
    h1 = h1[(h1.index.dayofweek < 5) | (h1.index.hour >= 22)]
    r = np.log(h1["close"] / h1["open"]) * 1e4            # rendement intra-horaire (pb), sans les écarts
    rng = (h1["high"] - h1["low"]) / h1["open"] * 1e4
    g = pd.DataFrame({"r": r, "rng": rng, "hour": h1.index.hour, "year": h1.index.year})
    rows = []
    for hour, x in g.groupby("hour"):
        rows.append({"heure UTC": hour, "bougies": len(x), "amplitude moy. (pb)": x.rng.mean(),
                     "écart-type (pb)": x.r.std(), "dérive moy. (pb)": x.r.mean(), "t": tstat(x.r),
                     **{f"dérive {y}": x[x.year == y].r.mean() for y in sorted(g.year.unique())}})
    tab = pd.DataFrame(rows).set_index("heure UTC")
    return tab, g


def weekday_profile(m1: pd.DataFrame) -> pd.DataFrame:
    d = daily_bars(m1)
    names = ["lundi", "mardi", "mercredi", "jeudi", "vendredi"]
    rows = []
    for wd, x in d.groupby(d.index.dayofweek):
        if wd > 4:
            continue
        rows.append({"jour": names[wd], "jours": len(x), "rendement moy. (pb)": x.r.mean(), "t": tstat(x.r),
                     "amplitude moy. (pb)": x.rng.mean()})
    return pd.DataFrame(rows).set_index("jour")


def daily_bars(m1: pd.DataFrame) -> pd.DataFrame:
    td = (m1.index + DAY_SHIFT).normalize()
    g = m1.groupby(td)
    d = pd.DataFrame({"open": g["open"].first(), "high": g["high"].max(), "low": g["low"].min(),
                      "close": g["close"].last(), "n": g["close"].size()})
    d = d[d.n > 600]                       # jours complets seulement (au moins 10 h de cotation)
    d["r"] = np.log(d.close / d.open) * 1e4
    d["rng"] = (d.high - d.low) / d.open * 1e4
    return d


# ---------------------------------------------------------------------------------------------------
# 2. Tendance ou retour à la moyenne
# ---------------------------------------------------------------------------------------------------
def returns_without_gaps(bars: pd.DataFrame, minutes: int) -> np.ndarray:
    c = np.log(bars["close"].to_numpy())
    dt = np.diff(bars.index.to_numpy()).astype("timedelta64[m]").astype(int)
    r = np.diff(c)
    return r[dt == minutes]                 # rendements entre bougies consécutives (pas d'écart de cotation)


def variance_ratio(r: np.ndarray, q: int):
    """Ratio de variance de Lo-MacKinlay (chevauchant) et z robuste à l'hétéroscédasticité."""
    r = r - r.mean()
    n = len(r)
    var1 = (r ** 2).sum() / n
    rq = np.convolve(r, np.ones(q), mode="valid")
    varq = (rq ** 2).sum() / (len(rq) * q)
    vr = varq / var1
    r2 = r ** 2
    theta = 0.0
    for j in range(1, q):
        delta = (r2[j:] * r2[:-j]).sum() / (r2.sum() ** 2)
        theta += (2.0 * (q - j) / q) ** 2 * delta
    return vr, (vr - 1.0) / np.sqrt(theta)


def trend_or_reversion(m1: pd.DataFrame) -> pd.DataFrame:
    rows = []
    for rule, minutes, qs in (("5min", 5, (2, 4, 12, 48)), ("15min", 15, (2, 4, 16)), ("1h", 60, (2, 4, 8))):
        r = returns_without_gaps(resample(m1, rule), minutes)
        ac1 = np.corrcoef(r[1:], r[:-1])[0, 1]
        row = {"TF": rule, "rendements": len(r), "autocorr. lag 1": ac1, "t (autocorr.)": ac1 * np.sqrt(len(r))}
        for q in qs:
            vr, z = variance_ratio(r, q)
            row[f"VR({q})"] = f"{vr:.3f} (z {z:+.1f})"
        rows.append(row)
    return pd.DataFrame(rows).set_index("TF")


# ---------------------------------------------------------------------------------------------------
# 3 et 4. Sessions : prédictibilité et prises de liquidité
# ---------------------------------------------------------------------------------------------------
def price_at(m1_close: pd.Series, times: pd.DatetimeIndex) -> np.ndarray:
    """Dernière clôture M1 strictement avant chaque instant."""
    idx = m1_close.index.searchsorted(times, side="left") - 1
    vals = m1_close.to_numpy()
    out = np.where(idx >= 0, vals[np.clip(idx, 0, None)], np.nan)
    return out


def session_table(m1: pd.DataFrame) -> pd.DataFrame:
    """Une ligne par jour de trading : bornes et extrêmes des sessions Asie, Londres, New York."""
    td = (m1.index + DAY_SHIFT).normalize()
    hours = m1.index.hour
    sess = session_of(hours)
    frame = pd.DataFrame({"td": td, "s": sess, "high": m1["high"].to_numpy(), "low": m1["low"].to_numpy()},
                         index=m1.index)
    agg = frame.groupby(["td", "s"]).agg(high=("high", "max"), low=("low", "min"), n=("high", "size"))
    t = agg.unstack("s")
    days = pd.DataFrame(index=t.index)
    for s, name in ((0, "A"), (1, "L"), (2, "N")):
        days[f"{name}h"] = t[("high", s)]
        days[f"{name}l"] = t[("low", s)]
        days[f"{name}n"] = t[("n", s)]
    days = days[(days.An > 300) & (days.Ln > 250) & (days.Nn > 400)]   # sessions (presque) complètes
    day0 = days.index
    close = m1["close"]
    days["p22"] = price_at(close, day0 - pd.Timedelta(hours=2))   # ouverture de l'Asie (approx. : dernière clôture)
    days["p07"] = price_at(close, day0 + pd.Timedelta(hours=7))
    days["p08"] = price_at(close, day0 + pd.Timedelta(hours=8))
    days["p12"] = price_at(close, day0 + pd.Timedelta(hours=12))
    days["p13"] = price_at(close, day0 + pd.Timedelta(hours=13))
    days["p21"] = price_at(close, day0 + pd.Timedelta(hours=20, minutes=45))
    first_open = m1["open"].groupby(td).first()
    days["p22"] = days["p22"].fillna(first_open.reindex(days.index))
    return days.dropna(subset=["p07", "p12", "p21"])


def corr_row(x, y, label):
    m = np.isfinite(x) & np.isfinite(y)
    c = np.corrcoef(x[m], y[m])[0, 1]
    n = m.sum()
    agree = np.mean(np.sign(x[m]) == np.sign(y[m]))
    return {"relation": label, "jours": int(n), "corrélation": c, "t": c * np.sqrt((n - 2) / (1 - c * c)),
            "même signe": agree}


def session_predictability(days: pd.DataFrame) -> pd.DataFrame:
    lr = lambda a, b: np.log(days[b] / days[a]).to_numpy() * 1e4   # noqa: E731
    rA, rL, rN = lr("p22", "p07"), lr("p07", "p12"), lr("p12", "p21")
    rL1, rL2 = lr("p07", "p08"), lr("p08", "p12")
    rN1, rN2 = lr("p12", "p13"), lr("p13", "p21")
    rows = [corr_row(rA, rL, "Asie -> Londres"), corr_row(rA, rN, "Asie -> New York"),
            corr_row(rL, rN, "Londres -> New York"), corr_row(rA + rL, rN, "Asie + Londres -> New York"),
            corr_row(rL1, rL2, "Londres 7h-8h -> Londres 8h-12h"),
            corr_row(rN1, rN2, "New York 12h-13h -> 13h-20h45")]
    return pd.DataFrame(rows).set_index("relation")


def sweep_study(m1: pd.DataFrame, days: pd.DataFrame) -> pd.DataFrame:
    """Après la première prise du haut (bas) de la session précédente, rendement dans le sens de la prise
    (positif = continuation, négatif = retour) à +30 min, +2 h et jusqu'à 20h45, et probabilité que la
    session prenne aussi l'autre extrême. Seuls comptent les niveaux encore intacts à l'ouverture de la
    session ; les rendements partent de la clôture de la minute qui prend le niveau (prix réellement
    disponible pour un trader), pas du niveau lui-même."""
    hi = m1["high"].to_numpy()
    lo = m1["low"].to_numpy()
    cl = m1["close"].to_numpy()
    tix = m1.index
    rows = []
    cases = (("Londres prend l'Asie", "A", 7, 12), ("New York prend Londres", "L", 12, 21),
             ("New York prend l'Asie", "A", 12, 21))
    for label, prev, h0, h1 in cases:
        prev_end = 7 if prev == "A" else 12
        for side in ("haut", "bas"):
            res = {"30 min": [], "2 h": [], "20h45": [], "autre côté": [], "heure": []}
            n_days = 0
            for day, row in days.iterrows():
                level = row[f"{prev}h"] if side == "haut" else row[f"{prev}l"]
                other = row[f"{prev}l"] if side == "haut" else row[f"{prev}h"]
                a = tix.searchsorted(day + pd.Timedelta(hours=h0))
                b = tix.searchsorted(day + pd.Timedelta(hours=h1))
                if b - a < 30:
                    continue
                p = tix.searchsorted(day + pd.Timedelta(hours=prev_end))
                taken_before = (hi[p:a] > level).any() if side == "haut" else (lo[p:a] < level).any()
                if taken_before:
                    continue                                  # niveau déjà liquidé avant l'ouverture de la session
                n_days += 1
                seg = hi[a:b] > level if side == "haut" else lo[a:b] < level
                if not seg.any():
                    continue
                k = a + int(np.argmax(seg))
                sgn = 1.0 if side == "haut" else -1.0
                entry = cl[k]
                end = tix.searchsorted(day + pd.Timedelta(hours=20, minutes=45)) - 1
                if end <= k:
                    continue
                for name, mins in (("30 min", 30), ("2 h", 120)):
                    j = min(tix.searchsorted(tix[k] + pd.Timedelta(minutes=mins)) - 1, end)
                    res[name].append(sgn * np.log(cl[j] / entry) * 1e4)
                res["20h45"].append(sgn * np.log(cl[end] / entry) * 1e4)
                took_other = (lo[k:b] < other).any() if side == "haut" else (hi[k:b] > other).any()
                res["autre côté"].append(took_other)
                res["heure"].append(tix[k].hour + tix[k].minute / 60)
            n = len(res["20h45"])
            rows.append({"cas": f"{label} : {side}", "jours": n_days, "prise": n / max(n_days, 1),
                         "+30 min (pb)": np.mean(res["30 min"]), "t 30": tstat(res["30 min"]),
                         "+2 h (pb)": np.mean(res["2 h"]), "t 2h": tstat(res["2 h"]),
                         "à 20h45 (pb)": np.mean(res["20h45"]), "t 20h45": tstat(res["20h45"]),
                         "continuation à 20h45": np.mean(np.array(res["20h45"]) > 0),
                         "prend aussi l'autre côté": np.mean(res["autre côté"]),
                         "heure médiane": np.median(res["heure"])})
    return pd.DataFrame(rows).set_index("cas")


# ---------------------------------------------------------------------------------------------------
# 5. Niveaux de session non liquidés : aimant ou non ?
# ---------------------------------------------------------------------------------------------------
def magnet_study(m1: pd.DataFrame):
    m15 = resample(m1, "15min")
    t = m15.index
    hi, lo, cl = (m15[c].to_numpy() for c in ("high", "low", "close"))
    prev_cl = np.r_[cl[0], cl[:-1]]
    tr = np.maximum(hi - lo, np.maximum(np.abs(hi - prev_cl), np.abs(lo - prev_cl)))
    atr = pd.Series(tr).rolling(14).mean().to_numpy()
    td = (t + DAY_SHIFT).normalize()
    minute = t.hour * 60 + t.minute

    # Sessions : extrêmes et fin
    sess = session_of(t.hour.to_numpy())
    key = pd.Series(td.astype("int64") // 10 ** 9 // 86400 * 3 + sess, index=t)
    grp = pd.DataFrame({"key": key.to_numpy(), "hi": hi, "lo": lo, "i": np.arange(len(t))})
    s = grp.groupby("key").agg(hi=("hi", "max"), lo=("lo", "min"), first=("i", "min"), last=("i", "max"))
    s = s.iloc[1:]   # la première session peut être tronquée

    n = len(t)
    near_hi = np.full(n, np.inf)
    near_lo = np.full(n, -np.inf)
    look = pd.Timedelta(LOOKBACK).value
    tv = t.asi8
    for _, row in s.iterrows():
        e = int(row["last"]) + 1              # première bougie après la session
        if e >= n:
            continue
        stop = tv.searchsorted(tv[e - 1] + look)
        # Haut : liquidé à la première bougie postérieure qui le dépasse
        above = np.nonzero(hi[e:stop] > row.hi)[0]
        liq = e + above[0] if len(above) else stop
        near_hi[e:liq] = np.minimum(near_hi[e:liq], row.hi)
        below = np.nonzero(lo[e:stop] < row.lo)[0]
        liq = e + below[0] if len(below) else stop
        near_lo[e:liq] = np.maximum(near_lo[e:liq], row.lo)

    # Excursion jusqu'à 20h45 : plus haut / plus bas des bougies suivantes du même jour
    df = pd.DataFrame({"td": td, "hi": hi, "lo": lo, "m": minute})
    df.loc[df.m > EOD_LAST_BAR, ["hi", "lo"]] = np.nan          # bougies après la fermeture forcée exclues
    fut_hi = df.iloc[::-1].groupby("td")["hi"].transform(lambda x: x.cummax().shift(1)).iloc[::-1].to_numpy()
    fut_lo = df.iloc[::-1].groupby("td")["lo"].transform(lambda x: x.cummin().shift(1)).iloc[::-1].to_numpy()
    close_minute = minute + 15
    start = (close_minute >= ENTRY_FROM) & (close_minute <= ENTRY_TO) & np.isfinite(atr) & np.isfinite(fut_hi) \
        & (t.dayofweek < 5)
    mfe_up = (fut_hi - cl) / atr
    mfe_dn = (cl - fut_lo) / atr

    out = {}
    for side, near, mfe, sign in (("haut (achat)", near_hi, mfe_up, 1), ("bas (vente)", near_lo, mfe_dn, -1)):
        ok = start & np.isfinite(near)
        d = sign * (near - cl) / atr
        grid = np.linspace(0, 15, 301)
        base = mfe[start]
        F = np.array([(base >= g).mean() for g in grid])            # P(excursion >= d) pour un point quelconque
        exp = np.interp(d[ok], grid, F)
        hit = (mfe[ok] >= d[ok])
        bins = [0, 1, 2, 3, 5, 8, np.inf]
        cat = pd.cut(d[ok], bins, right=False)
        tab = pd.DataFrame({"cat": cat, "hit": hit, "exp": exp}).groupby("cat", observed=True).agg(
            points=("hit", "size"), atteint=("hit", "mean"), attendu=("exp", "mean"))
        tab["ratio"] = tab.atteint / tab.attendu
        tab.index = [f"{iv.left:g}-{iv.right:g} ATR" for iv in tab.index]
        tab.index.name = "distance"
        out[side] = (tab, d[ok], hit, exp, grid, F)
    return out


# ---------------------------------------------------------------------------------------------------
# 6 et 7. Heure des extrêmes, journées de tendance, volatilité
# ---------------------------------------------------------------------------------------------------
def extremes_timing(m1: pd.DataFrame):
    td = (m1.index + DAY_SHIFT).normalize()
    m = m1.assign(td=td)
    m = m[m.index.hour * 60 + m.index.minute <= 20 * 60 + 45]
    cnt = m.groupby("td").size()
    m = m[m.td.isin(cnt[cnt > 600].index)]
    th = m.groupby("td")["high"].idxmax()
    tl = m.groupby("td")["low"].idxmin()
    hh = pd.Series(th.values).dt.hour
    hl = pd.Series(tl.values).dt.hour
    hours = list(range(24))
    tab = pd.DataFrame({"plus haut du jour": hh.value_counts(normalize=True).reindex(hours, fill_value=0),
                        "plus bas du jour": hl.value_counts(normalize=True).reindex(hours, fill_value=0)})
    tab.index.name = "heure UTC"
    sess = lambda h: np.where((h >= 22) | (h < 7), "Asie", np.where(h < 12, "Londres", "New York"))  # noqa: E731
    by_sess = pd.DataFrame({"plus haut": pd.Series(sess(hh.values)).value_counts(normalize=True),
                            "plus bas": pd.Series(sess(hl.values)).value_counts(normalize=True)})
    by_sess.index.name = "session"
    return tab, by_sess


def trend_days(m1: pd.DataFrame) -> dict:
    d = daily_bars(m1[m1.index.hour * 60 + m1.index.minute <= 20 * 60 + 45])
    clv = (d.close - d.low) / (d.high - d.low)
    body = (d.close - d.open).abs() / (d.high - d.low)
    return {"jours": len(d), "clôture dans les 20 % hauts": (clv > 0.8).mean(),
            "clôture dans les 20 % bas": (clv < 0.2).mean(), "corps > 60 % de l'amplitude": (body > 0.6).mean(),
            "corps < 20 % de l'amplitude": (body < 0.2).mean(), "amplitude médiane (pb)": d.rng.median()}


def volatility_persistence(m1: pd.DataFrame) -> pd.DataFrame:
    h1 = resample(m1, "1h")
    r = np.abs(np.log(h1.close / h1.open)).to_numpy()
    d = daily_bars(m1)
    rows = [{"série": "|rendement| H1", "lag": lag, "autocorr.": pd.Series(r).autocorr(lag)} for lag in (1, 2, 24)]
    rows.append({"série": "amplitude du jour", "lag": 1, "autocorr.": d.rng.autocorr(1)})
    return pd.DataFrame(rows).set_index("série")


def news_minutes(m1: pd.DataFrame) -> pd.DataFrame:
    r = np.abs(np.log(m1.close / m1.open)) * 1e4
    g = r.groupby(m1.index.hour * 60 + m1.index.minute).mean()
    med = g.median()
    top = g.sort_values(ascending=False).head(10)
    tab = pd.DataFrame({"|rendement| M1 moy. (pb)": top.values, "x minute médiane": top.values / med},
                       index=[f"{m // 60:02d}:{m % 60:02d}" for m in top.index])
    tab.index.name = "minute UTC"
    return tab


# ---------------------------------------------------------------------------------------------------
# Figures et rapport
# ---------------------------------------------------------------------------------------------------
def plot_hourly(tab: pd.DataFrame, g: pd.DataFrame, path: Path):
    fig, ax = plt.subplots(2, 1, figsize=(9, 6), sharex=True)
    ax[0].bar(tab.index, tab["amplitude moy. (pb)"], color="#c9a227")
    ax[0].set_ylabel("amplitude H1 moy. (pb)")
    ax[0].set_title("Or : volatilité et dérive par heure (UTC)")
    se = g.groupby("hour").r.std() / np.sqrt(g.groupby("hour").r.size())
    ax[1].bar(tab.index, tab["dérive moy. (pb)"], yerr=1.96 * se, color="#4a6fa5", capsize=2)
    ax[1].axhline(0, color="k", lw=0.8)
    ax[1].set_ylabel("rendement H1 moy. (pb), IC 95 %")
    ax[1].set_xlabel("heure UTC")
    ax[1].set_xticks(range(24))
    fig.tight_layout()
    fig.savefig(path, dpi=110)
    plt.close(fig)


def plot_extremes(tab: pd.DataFrame, path: Path):
    fig, ax = plt.subplots(figsize=(9, 3.5))
    x = np.arange(24)
    ax.bar(x - 0.2, tab["plus haut du jour"] * 100, width=0.4, label="plus haut du jour", color="#2e8b57")
    ax.bar(x + 0.2, tab["plus bas du jour"] * 100, width=0.4, label="plus bas du jour", color="#c0392b")
    ax.set_xticks(x)
    ax.set_xlabel("heure UTC")
    ax.set_ylabel("% des jours")
    ax.set_title("Or : heure du plus haut et du plus bas du jour")
    ax.legend()
    fig.tight_layout()
    fig.savefig(path, dpi=110)
    plt.close(fig)


def plot_magnet(res: dict, path: Path):
    fig, axes = plt.subplots(1, 2, figsize=(10, 3.8), sharey=True)
    for ax, (side, (tab, d, hit, exp, grid, F)) in zip(axes, res.items()):
        centers = np.arange(len(tab))
        ax.bar(centers - 0.2, tab.atteint * 100, width=0.4, label="niveau de session non liquidé", color="#4a6fa5")
        ax.bar(centers + 0.2, tab.attendu * 100, width=0.4, label="niveau quelconque à même distance", color="#bbbbbb")
        ax.set_xticks(centers)
        ax.set_xticklabels(tab.index, rotation=20)
        ax.set_title(f"Niveau {side}")
        ax.set_ylabel("% atteint avant 20h45")
    axes[0].legend(fontsize=8)
    fig.suptitle("Or : les niveaux de session non liquidés attirent-ils le prix ?")
    fig.tight_layout()
    fig.savefig(path, dpi=110)
    plt.close(fig)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--data", type=Path, default=Path("build/data/XAUUSDm_M1.parquet"))
    ap.add_argument("--from", dest="start", default="2022-03-01")
    ap.add_argument("--to", dest="end", default="2024-12-31 23:59")
    ap.add_argument("--out", type=Path, default=Path("reports/etude_or"))
    ap.add_argument("--title", default="Comportement intraday de l'or")
    args = ap.parse_args()

    m1 = load_m1(args.data, args.start, args.end)
    args.out.mkdir(parents=True, exist_ok=True)
    md = [f"# {args.title}", "",
          f"Données : {args.data.name}, {len(m1):,} barres M1 du {m1.index[0]:%d/%m/%Y} au {m1.index[-1]:%d/%m/%Y} "
          "(heure serveur = UTC). pb = point de base (0,01 %).", ""]

    tab_h, g = hourly_profile(m1)
    plot_hourly(tab_h, g, args.out / "heures.png")
    md += ["## 1. Volatilité et dérive par heure (UTC)", "", "![Profil horaire](heures.png)", "",
           md_table(tab_h, {"bougies": "{:.0f}", "t": "{:+.1f}"}), "",
           "### Par jour de la semaine (jour de trading de 22h à 22h)", "",
           md_table(weekday_profile(m1), {"jours": "{:.0f}", "t": "{:+.1f}"}), ""]

    md += ["## 2. Tendance ou retour à la moyenne", "",
           "VR(q) > 1 : les mouvements se prolongent (tendance) ; VR(q) < 1 : ils se corrigent. "
           "z de Lo-MacKinlay robuste à l'hétéroscédasticité (|z| > 2 : significatif).", "",
           md_table(trend_or_reversion(m1), {"rendements": "{:.0f}", "autocorr. lag 1": "{:+.4f}",
                                             "t (autocorr.)": "{:+.1f}"}), ""]

    days = session_table(m1)
    md += ["## 3. Une session prédit-elle la suivante ?", "",
           md_table(session_predictability(days), {"jours": "{:.0f}", "corrélation": "{:+.3f}", "t": "{:+.1f}",
                                                   "même signe": "{:.1%}"}), ""]

    md += ["## 4. Prise de la liquidité d'une session précédente", "",
           "Niveaux encore intacts à l'ouverture de la session. Rendement mesuré depuis la clôture de la minute "
           "qui prend le niveau, dans le sens de la prise : positif = le prix continue, négatif = il se retourne "
           "(scénario ICT du « Judas swing »). « jours » = jours où le niveau était intact ; « prise » = part de "
           "ces jours où la session l'a pris.", "",
           md_table(sweep_study(m1, days), {"jours": "{:.0f}", "prise": "{:.0%}", "t 30": "{:+.1f}",
                                            "t 2h": "{:+.1f}", "t 20h45": "{:+.1f}",
                                            "continuation à 20h45": "{:.0%}",
                                            "prend aussi l'autre côté": "{:.0%}", "heure médiane": "{:.1f}"}), ""]

    mag = magnet_study(m1)
    plot_magnet(mag, args.out / "aimant.png")
    md += ["## 5. Les niveaux de session non liquidés attirent-ils le prix ?", "",
           "Points de départ : chaque clôture M15 de 1h à 19h. Niveau = plus haut (plus bas) non liquidé le plus "
           "proche d'une session précédente (règle des TP de la v1.10). « Attendu » = probabilité qu'un niveau "
           "quelconque à la même distance (en ATR M15) soit atteint avant 20h45.", "",
           "![Aimant](aimant.png)", ""]
    for side, (tab, *_rest) in mag.items():
        md += [f"### Niveau {side}", "", md_table(tab, {"points": "{:.0f}", "atteint": "{:.1%}",
                                                       "attendu": "{:.1%}", "ratio": "{:.2f}"}), ""]

    tab_x, by_sess = extremes_timing(m1)
    plot_extremes(tab_x, args.out / "extremes.png")
    td_stats = trend_days(m1)
    md += ["## 6. Heure des extrêmes du jour et journées de tendance", "", "![Extrêmes](extremes.png)", "",
           md_table(by_sess, {"plus haut": "{:.0%}", "plus bas": "{:.0%}"}), "",
           "| Journées (jusqu'à 20h45) | Valeur |", "|---|---:|"]
    md += [f"| {k} | {v:.1%} |" if isinstance(v, float) and v < 1.5 else f"| {k} | {v:,.0f} |"
           for k, v in td_stats.items()]
    md += ["", "## 7. Persistance de la volatilité et minutes des annonces", "",
           md_table(volatility_persistence(m1), {"lag": "{:.0f}", "autocorr.": "{:+.3f}"}), "",
           md_table(news_minutes(m1), {"|rendement| M1 moy. (pb)": "{:.2f}", "x minute médiane": "{:.1f}"}), ""]

    text = "\n".join(md) + "\n"
    (args.out / "resultats.md").write_text(text, encoding="utf-8")
    print(text)


if __name__ == "__main__":
    main()
