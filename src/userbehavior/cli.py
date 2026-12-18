"""Command line for the production pipeline.

    python -m userbehavior build      [--ads-from D] [--ads-to D] [--force]   whole warehouse
    python -m userbehavior build-ads  --dt D [--force]                        ADS snapshot D only
    python -m userbehavior train      --train-dt D [--test-dt D]              fit + save the production model
    python -m userbehavior score      --dt D                                  -> ads_user_score_df
    python -m userbehavior monitor    --dt D [--no-domain]                    -> reports/monitor_D.json
    python -m userbehavior daily      --dt D                                  the nightly job (see daily())
"""
import argparse
import json
import logging
import sys

from . import config


def daily(spark, dt, force=False, with_domain=True):
    """Nightly job for snapshot D, once the events of day D are in DWD/DWS.

    1. build the ADS snapshot D;
    2. score it (these are the scores marketing uses tomorrow);
    3. morning monitoring of D (data quality + drift; outcomes still unknown);
    4. snapshot D - 1's outcome day is D, which has now happened: re-run its monitoring with performance.
    """
    from .features import outcome_available
    from .monitor import monitor
    from .score import score
    from .spark import has_partition, shift_date
    from .warehouse import build_ads

    build_ads(spark, dt, force)
    score(spark, dt)
    reports = {dt: monitor(spark, dt, with_domain=with_domain)}

    prev = shift_date(dt, -1)
    if has_partition(spark, "ads_model_sample", prev) and outcome_available(spark, prev):
        if not has_partition(spark, config.SCORE_TABLE, prev):
            score(spark, prev)
        reports[prev] = monitor(spark, prev, with_domain=with_domain)
    return reports


def summary(report):
    p = report["performance"]
    lines = [f"[{report['dt']}] data quality: {'pass' if report['data_quality']['passed'] else 'FAIL'} | "
             f"weighted PSI {report['drift']['weighted_psi']} | score PSI {report['drift']['score_psi']} | "
             f"mean score {report['drift']['mean_score']}",
             f"           morning: {report['morning_status']} -> {report['morning_decision']}"]
    if p["status"] == "pending":
        lines.append(f"           performance: pending ({p['verdict']})")
    else:
        lines.append(f"           performance: {p['status']} (AUC {p['AUC']}, expected {p['expected_AUC_range']}, "
                     f"actual/predicted {p['actual_over_predicted']}) -> {p['verdict']}")
    return "\n".join(lines)


def main(argv=None):
    parser = argparse.ArgumentParser(prog="userbehavior", description="Taobao purchase-propensity pipeline")
    sub = parser.add_subparsers(dest="cmd", required=True)

    b = sub.add_parser("build", help="build ODS, DWD, DWS and ADS snapshots")
    b.add_argument("--ads-from", default=config.FIRST_FULL_WINDOW_DT)
    b.add_argument("--ads-to", default=config.LAST_DT)
    b.add_argument("--force", action="store_true", help="rebuild even if tables/partitions exist")

    ba = sub.add_parser("build-ads", help="build the ADS tables for one snapshot")
    ba.add_argument("--dt", required=True)
    ba.add_argument("--force", action="store_true")

    t = sub.add_parser("train", help="train and save the production model")
    t.add_argument("--train-dt", default=config.FIRST_FULL_WINDOW_DT)
    t.add_argument("--test-dt", default=None)

    s = sub.add_parser("score", help="score snapshot D")
    s.add_argument("--dt", required=True)

    m = sub.add_parser("monitor", help="monitor snapshot D")
    m.add_argument("--dt", required=True)
    m.add_argument("--no-domain", action="store_true", help="skip the domain classifier (diagnostic)")

    d = sub.add_parser("daily", help="nightly job: build D, score D, monitor D and D - 1")
    d.add_argument("--dt", required=True)
    d.add_argument("--force", action="store_true")
    d.add_argument("--no-domain", action="store_true")

    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s",
                        datefmt="%H:%M:%S")
    logging.getLogger("py4j").setLevel(logging.ERROR)

    from .spark import get_spark
    spark = get_spark(app_name=f"userbehavior-{args.cmd}")
    try:
        if args.cmd == "build":
            from .warehouse import build_all
            build_all(spark, args.ads_from, args.ads_to, args.force)
        elif args.cmd == "build-ads":
            from .warehouse import build_ads
            build_ads(spark, args.dt, args.force)
        elif args.cmd == "train":
            from .train import train
            man = train(spark, args.train_dt, args.test_dt)
            print(json.dumps({k: man[k] for k in ["version", "train_dt", "best_iteration", "valid_metrics",
                                                   "test_dt", "test_metrics"]}, indent=1))
        elif args.cmd == "score":
            from .score import score
            score(spark, args.dt)
        elif args.cmd == "monitor":
            from .monitor import monitor
            print(summary(monitor(spark, args.dt, with_domain=not args.no_domain)))
        elif args.cmd == "daily":
            for report in daily(spark, args.dt, args.force, with_domain=not args.no_domain).values():
                print(summary(report))
    finally:
        spark.stop()
    return 0


if __name__ == "__main__":
    sys.exit(main())
