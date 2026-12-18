"""Metrics and drift measures on small made-up data (no Spark needed)."""
import numpy as np
import pytest

from userbehavior.metrics import bootstrap_ranges, decile_table, evaluate, lift_at, psi
from userbehavior.spark import split_statements


def test_psi_zero_for_identical_and_large_for_shift():
    rng = np.random.default_rng(0)
    a = rng.normal(size=50_000)
    assert psi(a, a) == pytest.approx(0.0, abs=1e-9)
    assert psi(a, rng.normal(size=50_000)) < 0.01           # same distribution, new sample
    assert psi(a, rng.normal(0.5, 1, 50_000)) > 0.2          # half a standard deviation shift


def test_psi_handles_mostly_zero_features():
    rng = np.random.default_rng(1)
    ref = np.r_[np.zeros(9_000), rng.poisson(3, 1_000)]
    assert psi(ref, ref) == pytest.approx(0.0, abs=1e-9)
    cur = np.r_[np.zeros(6_000), rng.poisson(3, 4_000)]       # many more non-zero users
    assert psi(ref, cur) > 0.25


def test_evaluate_random_and_perfect_scores():
    rng = np.random.default_rng(2)
    y = (rng.random(20_000) < 0.2).astype(int)
    random = evaluate(y, rng.random(len(y)))
    assert random["AUC"] == pytest.approx(0.5, abs=0.02)
    assert random["lift@10%"] == pytest.approx(1.0, abs=0.15)
    perfect = evaluate(y, y)
    assert perfect["AUC"] == 1.0 and perfect["KS"] == 1.0
    assert perfect["lift@10%"] == pytest.approx(1 / y.mean(), rel=1e-6)   # top 10% all buyers


def test_lift_top_share():
    y = np.array([1, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    assert lift_at(y, np.arange(10)[::-1]) == pytest.approx(10.0)       # the one buyer ranked first


def test_bootstrap_range_contains_estimate():
    rng = np.random.default_rng(3)
    y = (rng.random(5_000) < 0.2).astype(int)
    model = y * 0.3 + rng.random(len(y))
    rule = y * 0.1 + rng.random(len(y))
    r = bootstrap_ranges(y, model, rule, rounds=50)
    lo, hi = r["AUC"]
    est = evaluate(y, model)["AUC"]
    assert lo < est < hi
    assert r["model - rule AUC"][0] > 0                                  # the model clearly beats the rule


def test_decile_table_shape():
    rng = np.random.default_rng(4)
    y = (rng.random(1_000) < 0.2).astype(int)
    t = decile_table(y, rng.random(1_000))
    assert len(t) == 10 and t["users"].sum() == 1_000
    assert t["cum_buyers_pct"].iloc[-1] == pytest.approx(1.0)


def test_split_statements_ignores_semicolons_in_strings_and_comments():
    sql = """CREATE TABLE t (a INT COMMENT 'x; y') -- note; here
    ;
    -- only a comment;
    INSERT INTO t SELECT 1;"""
    stmts = split_statements(sql)
    assert len(stmts) == 2
    assert "'x; y'" in stmts[0] and "INSERT INTO t" in stmts[1]
