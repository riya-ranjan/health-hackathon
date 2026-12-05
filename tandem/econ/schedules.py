"""Published payer per-gap payment schedules.

Every number here was read from a public payer document, and each schedule
carries its source URL and a verification status. Nothing is averaged into a
single "per gap" figure, because the real distribution is bimodal: routine
screenings pay $5-$50, while medication-safety and complex measures pay
$100-$500. A blended rate would misrank the worklist.

So the engine reports a RANGE across cited schedules, names the payer at each
end, and never presents a modelled figure as a quote.

Verification levels:
  "verified"    read from the payer's own published document
  "single_source"  read once from a payer web page, not independently re-checked
  "derived"     our arithmetic on cited inputs; not a published claim
"""
from __future__ import annotations

from dataclasses import dataclass, field


@dataclass(frozen=True)
class PayerSchedule:
    payer: str
    program: str
    year: int
    line_of_business: str
    source: str
    verification: str
    # measure id -> dollars per closed gap. Where a payer scales the rate by its
    # own star performance, this holds the achievable range as (low, high).
    per_gap: dict[str, float | tuple[float, float]] = field(default_factory=dict)
    notes: list[str] = field(default_factory=list)

    def amount(self, measure_id: str) -> tuple[float, float] | None:
        v = self.per_gap.get(measure_id)
        if v is None:
            return None
        return (float(v), float(v)) if isinstance(v, (int, float)) else (float(v[0]), float(v[1]))


SCHEDULES: list[PayerSchedule] = [
    PayerSchedule(
        payer="Asuris Northwest Health (Cambia/Regence)",
        program="Medicare Advantage Quality Incentive Program",
        year=2024,
        line_of_business="Medicare Advantage",
        source="https://beonbrand.getbynder.com/m/78c24abf5faed86/original/QIP-program-overview.pdf",
        verification="verified",
        per_gap={"CBP": (20.0, 60.0), "KED": (5.0, 30.0), "COL": (10.0, 40.0),
                 "EED": (5.0, 30.0), "HBD": (25.0, 70.0)},
        notes=["Paid per gap. The unit price scales with the Star level the provider's own "
               "rate achieves, so the range is 1-star to 5-star performance."],
    ),
    PayerSchedule(
        payer="Blue Cross and Blue Shield of Kansas",
        program="Blue Medicare Advantage Stars Incentive",
        year=2025,
        line_of_business="Medicare Advantage",
        source="https://www.bcbsks.com/latest-news/2025-blue-medicare-advantage-stars-incentive-program",
        verification="verified",
        per_gap={"CBP": 200.0, "KED": 100.0, "COL": 100.0, "EED": 100.0, "HBD": 100.0},
        notes=["Fixed dollar amount per star gap closed. KED newly added for 2025.",
               "Prices CBP at 2x its standard $100 measure rate."],
    ),
    PayerSchedule(
        payer="Health Plan of San Mateo (administered via Stellar Health)",
        program="Care Gap P4P / SVU schedule, family practice & adult medicine",
        year=2026,
        line_of_business="Medicare Advantage D-SNP (CareAdvantage)",
        source="https://www.hpsm.org/docs/default-source/provider-services/incentive-payments/"
               "hpsm-care-gap-p4p_svu-family-practice-and-adult-medicine-track_20260409.pdf",
        verification="verified",
        per_gap={"CBP": (6.0, 30.0), "KED": 32.0, "COL": 48.0, "EED": 37.0, "HBD": (6.0, 30.0)},
        notes=["One SVU equals one dollar. Pays per ACTION, splitting a gap into separately "
               "payable steps, so a practice is paid for progress even if the gap never closes.",
               "CBP and HBD are outcome-tiered: $30 for moving a previously uncontrolled "
               "patient into control, $6 for maintaining control or filling a missing value.",
               "Small county-organized plan on a D-SNP line; rates are not representative of "
               "national carriers."],
    ),
    PayerSchedule(
        payer="UnitedHealthcare",
        program="MA-PCPi Quality Care Bonus",
        year=2026,
        line_of_business="Medicare Advantage",
        source="https://www.uhcprovider.com/en/policies-protocols/medicare-advantage-policies/"
               "med-adv-pcpi/med-adv-annual-care-visit-bonus.html",
        verification="single_source",
        per_gap={"CBP": 150.0, "KED": (10.0, 150.0), "COL": (10.0, 150.0), "EED": (10.0, 250.0),
                 "HBD": 150.0},
        notes=["Standard per-closure amount plus an additive 'Key Care Opportunity' amount; "
               "the range spans standard to Key Care.",
               "One compliant closure per member per year for these measures.",
               "Read from a web page and not independently re-verified: re-check before "
               "putting these specific figures in front of anyone."],
    ),
]


# Star-rating to per-member-per-month transfer function, for the panel-level view.
# Aetna publishes an explicit table, which makes the 4-star cliff visible.
AETNA_PMPM = {
    "payer": "Aetna",
    "program": "2026 Medicare Advantage Quality Incentive Program",
    "source": "https://www.aetna.com/content/dam/aetna/pdfs/aetnacom/healthcare-professionals/"
              "documents-forms/medicare-advantage-quality-incentive-program.pdf",
    "verification": "verified",
    # composite star level -> (base PMPM, PMPM with the 1.20x annual-wellness-visit multiplier)
    "domain1": {5.0: (12.00, 14.40), 4.5: (9.50, 11.40), 4.0: (7.00, 8.40),
                3.9: (4.00, 4.80), 3.5: (3.00, 3.60), 3.4: (1.75, 2.10), 3.0: (0.00, 0.00)},
    "domain2_pmpm": 1.00,
    "notes": [
        "Domain 1 is driven by the group's own 16-measure Stars composite. The 1.20x multiplier "
        "applies when annual wellness visit completion is at least 50%.",
        "Domain 2 adds $1.00 PMPM only if EVERY triple-weighted measure individually reaches "
        "4.0 stars. All or nothing.",
        "The cliff is the point: 3.9 to 4.0 composite moves $4.00 to $7.00 PMPM, a 75% jump. "
        "The payer is passing its own 4-star quality bonus cliff downstream.",
        "This document is hosted publicly on aetna.com but is marked CONFIDENTIAL AND "
        "PROPRIETARY. Citing a publicly posted payer document is defensible, but know the "
        "marking is there before putting it on a slide.",
    ],
}


def gap_value_range(measure_id: str) -> dict:
    """Low and high published per-gap value for a measure, with the payer at each end."""
    quotes = []
    for s in SCHEDULES:
        amt = s.amount(measure_id)
        if amt:
            quotes.append((amt[0], amt[1], s))
    if not quotes:
        return {"measure": measure_id, "available": False,
                "note": "No published per-gap schedule on file for this measure."}

    low = min(quotes, key=lambda q: q[0])
    high = max(quotes, key=lambda q: q[1])
    return {
        "measure": measure_id,
        "available": True,
        "low_usd": low[0],
        "low_payer": f"{low[2].payer} ({low[2].program}, {low[2].year})",
        "low_source": low[2].source,
        "high_usd": high[1],
        "high_payer": f"{high[2].payer} ({high[2].program}, {high[2].year})",
        "high_source": high[2].source,
        "schedule_count": len(quotes),
        "verification": sorted({q[2].verification for q in quotes}),
    }


def value_open_gaps(open_gaps_by_measure: dict[str, int]) -> dict:
    """Panel-level range for the open gaps, summed across measures.

    Returns a low and a high bound, never a point estimate, and keeps each
    measure's citation attached.
    """
    per_measure, low_total, high_total, missing = [], 0.0, 0.0, []
    for mid, count in sorted(open_gaps_by_measure.items()):
        r = gap_value_range(mid)
        if not r["available"]:
            missing.append(mid)
            per_measure.append({"measure": mid, "open_gaps": count, "available": False})
            continue
        lo, hi = r["low_usd"] * count, r["high_usd"] * count
        low_total += lo
        high_total += hi
        per_measure.append({**r, "open_gaps": count, "low_total": lo, "high_total": hi})

    return {
        "per_measure": per_measure,
        "low_total_usd": round(low_total, 2),
        "high_total_usd": round(high_total, 2),
        "measures_without_schedule": missing,
        "caveats": [
            "A range across published payer schedules, not a quote and not a guarantee. "
            "What a given practice is paid depends on its own contracts.",
            "Rates are per closed gap and generally limited to one closure per patient per year.",
            "Published Medicare Advantage schedules. Commercial and Medicaid rates differ, and "
            "MIPS pays through a payment adjustment rather than per gap.",
        ],
    }
