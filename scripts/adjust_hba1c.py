"""Raise HbA1c values in the synthetic panel so the poor-control measure is demoable.

WHY THIS EXISTS
---------------
Synthea cannot produce a diabetic with poor glycemic control. Measured across
817 HbA1c readings in our panel: min 2.80%, median 5.31%, max 7.64%. The cause
is in Synthea's source -- LifecycleModule.estimateHbA1c() computes roughly
bmi/4.0 bounded 6.6-12.0, then subtracts drug effects with NO FLOOR (metformin
-1.5, basal insulin -3.0, prandial insulin -6.0), so a treated diabetic lands
near 2.1%. Those values are physiologically impossible, and nobody ever crosses
the HEDIS >9.0% poor-control threshold (or even the ACCESS 7.5% target).

So the measure would show an empty numerator on data that is already wrong.
This script replaces the broken values with a plausible distribution.

WHAT IT DOES NOT DO
-------------------
It does not hide itself. It writes data/panel/adjustments.json, which the UI
payload reads and the app displays, so anyone looking at the demo can see that
this cohort's HbA1c was synthesized and why. Per the project's "surface limits,
don't hide them" rule, a manipulated number that looks organic is worse than no
number at all.

Deterministic: same seed, same panel, same result.

    python3 -I scripts/adjust_hba1c.py [--seed 12345] [--panel data/panel/panel.json]
"""
from __future__ import annotations

import argparse
import json
import random
from datetime import date
from pathlib import Path

HBA1C = {"4548-4", "17856-6", "4549-2"}
DIABETES = {"44054006", "368581000119106", "422034002", "127013003",
            "90781000119102", "157141000119108", "73211009", "46635009", "E119", "E109"}

# Target mix, from the real-world distribution rather than invented:
# CMS/NCQA report roughly 15-20% of diabetics in poor control (>9%), a majority
# controlled, and a middle band. Shares below sum to 1.0.
BANDS = [
    ("poor",         0.22, (9.1, 11.8)),   # above the HEDIS >9.0% poor-control line
    ("intermediate", 0.25, (7.6, 8.9)),    # above the ACCESS 7.5% target, below 9
    ("controlled",   0.53, (5.9, 7.4)),    # at goal
]
# A separate slice gets its HbA1c deleted outright: under HEDIS, a missing
# result counts toward the poor-control numerator, which is a second gap type.
MISSING_SHARE = 0.12


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--panel", default="data/panel/panel.json")
    ap.add_argument("--seed", type=int, default=12345)
    ap.add_argument("--year", type=int, default=date.today().year)
    args = ap.parse_args()

    path = Path(args.panel)
    panel = json.loads(path.read_text())
    rng = random.Random(args.seed)

    diabetics = [
        p for p in panel
        if not p.get("deceased")
        and {c["code"] for c in p.get("conditions", [])} & DIABETES
    ]
    diabetics.sort(key=lambda p: p["id"])          # stable order before shuffling
    rng.shuffle(diabetics)

    n = len(diabetics)
    n_missing = round(n * MISSING_SHARE)
    missing, remaining = diabetics[:n_missing], diabetics[n_missing:]

    assigned, cursor = [], 0
    for label, share, (lo, hi) in BANDS:
        take = remaining[cursor:cursor + round(len(remaining) * share)]
        cursor += len(take)
        for p in take:
            assigned.append((p, label, round(rng.uniform(lo, hi), 1)))
    for p in remaining[cursor:]:                    # rounding remainder
        assigned.append((p, "controlled", round(rng.uniform(5.9, 7.4), 1)))

    changed, dropped = [], []

    # Observations serialize as a flat [code, date, value, unit, source] list.
    CODE, DATE, VALUE = 0, 1, 2

    def a_date() -> str:
        return f"{args.year}-{rng.randint(2, 10):02d}-{rng.randint(1, 28):02d}"

    for p, label, value in assigned:
        obs = [o for o in p["observations"] if o[CODE] in HBA1C]
        in_year = [o for o in obs if o[DATE][:4] == str(args.year)]
        if in_year:
            target = max(in_year, key=lambda o: o[DATE])
        elif obs:
            # No reading this year: move the most recent one into the year so the
            # patient is scoreable at all.
            target = max(obs, key=lambda o: o[DATE])
            target[DATE] = a_date()
        else:
            target = ["4548-4", a_date(), None, "%", "ehr"]
            p["observations"].append(target)
        before = target[VALUE]
        target[VALUE] = value
        changed.append({"patient_id": p["id"], "name": p.get("name"), "band": label,
                        "date": target[DATE], "before": before, "after": value})

    for p in missing:
        kept = [o for o in p["observations"] if o[CODE] not in HBA1C]
        removed = len(p["observations"]) - len(kept)
        p["observations"] = kept
        dropped.append({"patient_id": p["id"], "name": p.get("name"),
                        "observations_removed": removed})

    path.write_text(json.dumps(panel, separators=(",", ":")))

    record = {
        "adjusted": True,
        "script": "scripts/adjust_hba1c.py",
        "seed": args.seed,
        "measurement_year": args.year,
        "what": "HbA1c values were replaced across the diabetic cohort.",
        "why": ("Synthea cannot generate poor glycemic control. Across 817 readings in "
                "the source panel the maximum HbA1c was 7.64% and the minimum 2.80% -- "
                "physiologically impossible, and below every poor-control threshold. "
                "The underlying bug is in Synthea's LifecycleModule, which subtracts "
                "drug effects from an estimated HbA1c with no lower bound."),
        "bands": {label: {"share": share, "range": list(rng_)} for label, share, rng_ in BANDS},
        "missing_share": MISSING_SHARE,
        "patients_adjusted": len(changed),
        "patients_removed": len(dropped),
        "detail": {"adjusted": changed, "removed": dropped},
        "note": ("Synthetic data only. No real patient information is involved. This "
                 "record exists so the adjustment is visible in the demo rather than "
                 "passed off as generated data."),
    }
    out = path.parent / "adjustments.json"
    out.write_text(json.dumps(record, indent=1))

    print(f"Adjusted {len(changed)} diabetics, removed HbA1c from {len(dropped)}.")
    for label, _, _ in BANDS:
        k = sum(1 for c in changed if c["band"] == label)
        print(f"  {label:14} {k}")
    print(f"Wrote {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
