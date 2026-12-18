"""Model metrics (AUC, KS, lift), bootstrap intervals and drift measures (PSI)."""
import numpy as np
import pandas as pd
from sklearn.metrics import roc_auc_score, roc_curve


def lift_at(y, score, top=0.10):
    """Buy rate among the top `top` share of users by score, divided by the overall buy rate."""
    y, score = np.asarray(y, dtype=float), np.asarray(score, dtype=float)
    k = max(int(len(score) * top), 1)
    top_idx = np.argsort(-score, kind="stable")[:k]
    return float(y[top_idx].mean() / y.mean())


def evaluate(y, score, top=0.10):
    y, score = np.asarray(y, dtype=float), np.asarray(score, dtype=float)
    fpr, tpr, _ = roc_curve(y, score)
    return {"AUC": float(roc_auc_score(y, score)),
            "KS": float(np.max(tpr - fpr)),
            f"lift@{int(top * 100)}%": lift_at(y, score, top)}


def performance(y, model_score, rule_score):
    """The numbers monitored daily: model AUC and lift, rule AUC and the gap between them."""
    auc_m = float(roc_auc_score(y, model_score))
    auc_r = float(roc_auc_score(y, rule_score))
    return {"AUC": auc_m, "lift@10%": lift_at(y, model_score), "rule AUC": auc_r, "model - rule AUC": auc_m - auc_r}


def bootstrap_ranges(y, model_score, rule_score, rounds=200, seed=0, level=0.95):
    """Percentile interval of each performance() metric over bootstrap resamples of users."""
    rng = np.random.default_rng(seed)
    y, m, r = (np.asarray(a, dtype=float) for a in (y, model_score, rule_score))
    rows = []
    for _ in range(rounds):
        i = rng.integers(0, len(y), len(y))
        rows.append(performance(y[i], m[i], r[i]))
    boot = pd.DataFrame(rows)
    lo, hi = (1 - level) / 2, 1 - (1 - level) / 2
    return {c: [float(boot[c].quantile(lo)), float(boot[c].quantile(hi))] for c in boot.columns}


def psi(ref, cur, bins=10, eps=1e-4):
    """Population stability index with bins at the reference deciles.

    Bins are closed on the right, (cut_k-1, cut_k], so a value equal to a cut point stays in the lower bin:
    for a feature that is mostly 0, every cut is 0 and the bins become "0" and "above 0". Repeated cuts are merged.
    """
    ref, cur = np.asarray(ref, dtype=float), np.asarray(cur, dtype=float)
    cuts = np.unique(np.quantile(ref, np.linspace(0, 1, bins + 1)[1:-1]))
    r = np.bincount(np.searchsorted(cuts, ref, side="left"), minlength=len(cuts) + 1) / len(ref)
    c = np.bincount(np.searchsorted(cuts, cur, side="left"), minlength=len(cuts) + 1) / len(cur)
    r, c = np.clip(r, eps, None), np.clip(c, eps, None)
    return float(np.sum((c - r) * np.log(c / r)))


def decile_table(y, score):
    """Users, buyers, buy rate, lift, cumulative share of buyers and mean predicted score per score decile."""
    df = pd.DataFrame({"y": np.asarray(y, dtype=float), "score": np.asarray(score, dtype=float)})
    df["decile"] = pd.qcut(df["score"].rank(method="first", ascending=False), 10, labels=range(1, 11))
    t = df.groupby("decile", observed=True).agg(users=("y", "size"), buyers=("y", "sum"),
                                                mean_predicted=("score", "mean"), buy_rate=("y", "mean"))
    t["lift"] = t["buy_rate"] / df["y"].mean()
    t["cum_buyers_pct"] = t["buyers"].cumsum() / t["buyers"].sum()
    return t
