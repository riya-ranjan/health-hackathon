"""Incentive math and the patient-reward guardrail.

Two jobs:

1. Value a closed care gap, so the provider worklist can be ranked by what is both
   clinically and financially worth doing next.
2. Enforce the patient-reward limits, in code rather than in a policy document.

On (2): paying a patient a share of quality-incentive money is not a neutral design
choice. The Beneficiary Inducement CMP (42 U.S.C. 1320a-7a(a)(5)) prohibits
remuneration to a federal-program beneficiary that the offeror knows or should know
is likely to influence that beneficiary's selection of a particular provider. The
2020 OIG final rule added a patient engagement and support safe harbor at
42 CFR 1001.952(hh) with conditions, including an annual per-patient cap and a
preference for in-kind support tied to a care plan.

So rewards here are: capped per patient per year, in-kind by default, tied to a
specific open care gap in that patient's own care plan, and never conditioned on
choosing or staying with a particular provider. REWARD_RULES below is the single
place those limits live; raising the cap means editing a cited constant, which is
deliberately conspicuous.

Every dollar figure carries its own source and assumption. Nothing here is a
promise about what a practice would actually be paid.
"""
from __future__ import annotations

from dataclasses import dataclass, field

# --------------------------------------------------------------------------
# Legal guardrail. Do not loosen without reading the cited rule.
# --------------------------------------------------------------------------

REWARD_RULES = {
    "annual_cap_usd_per_patient": 500.0,
    "in_kind_preferred": True,
    "must_tie_to_open_gap": True,
    "may_condition_on_provider_choice": False,
    "cash_equivalents_allowed": False,
    "citation": "42 CFR 1001.952(hh) patient engagement and support safe harbor; "
                "Beneficiary Inducement CMP, 42 U.S.C. 1320a-7a(a)(5). "
                "See https://www.federalregister.gov/documents/2020/12/02/2020-26072/"
                "medicare-and-state-health-care-programs-fraud-and-abuse-revisions-to-safe-harbors-"
                "under-the",
    "caveat": "Safe-harbor compliance is voluntary and fact-specific; the cap and conditions "
              "here are our reading of secondary summaries and are NOT legal advice. "
              "Counsel review required before any real-world deployment.",
}

# Rewards are in-kind and tied to the gap they help close.
REWARD_CATALOG = {
    "CBP": [
        {"item": "Validated home blood-pressure cuff", "value_usd": 45.0, "kind": "in_kind",
         "rationale": "Enables the home readings this measure depends on."},
        {"item": "Round-trip transit to a BP recheck visit", "value_usd": 20.0, "kind": "in_kind",
         "rationale": "Transport is a documented barrier to follow-up visits."},
    ],
    "KED": [
        {"item": "At-home urine collection kit with prepaid return", "value_usd": 25.0,
         "kind": "in_kind", "rationale": "uACR is the component most often missed."},
        {"item": "Round-trip transit to the lab", "value_usd": 20.0, "kind": "in_kind",
         "rationale": "Removes the trip as a reason to skip the test."},
    ],
}


@dataclass
class RewardDecision:
    allowed: bool
    item: str | None
    value_usd: float
    reason: str
    remaining_cap_usd: float
    rules_citation: str = REWARD_RULES["citation"]

    def to_dict(self) -> dict:
        return self.__dict__.copy()


def offer_reward(measure_id: str, already_awarded_usd: float, gap_is_open: bool) -> RewardDecision:
    """Decide whether a patient reward may be offered for this gap, and which one.

    Refusing is a normal outcome, not an error path.
    """
    cap = REWARD_RULES["annual_cap_usd_per_patient"]
    remaining = max(0.0, cap - already_awarded_usd)

    if REWARD_RULES["must_tie_to_open_gap"] and not gap_is_open:
        return RewardDecision(False, None, 0.0,
                              "No open care gap for this measure; a reward would not be tied to "
                              "the patient's care plan.", remaining)

    options = REWARD_CATALOG.get(measure_id, [])
    if not options:
        return RewardDecision(False, None, 0.0,
                              f"No in-kind support defined for {measure_id}.", remaining)

    affordable = [o for o in options if o["value_usd"] <= remaining]
    if not affordable:
        return RewardDecision(False, None, 0.0,
                              f"Annual per-patient cap of ${cap:,.0f} reached "
                              f"(${already_awarded_usd:,.0f} already provided).", remaining)

    best = max(affordable, key=lambda o: o["value_usd"])
    return RewardDecision(True, best["item"], best["value_usd"],
                          best["rationale"], remaining - best["value_usd"])


# --------------------------------------------------------------------------
# Valuing a closed gap.
#
# These are MODELLED estimates with stated assumptions, not quoted rates.
# The UI must show them as such.
# --------------------------------------------------------------------------

@dataclass
class ValueAssumption:
    key: str
    usd: float
    basis: str
    source: str
    confidence: str  # "rule" (defined in regulation) | "estimate" | "unverified"


GAP_VALUE_ASSUMPTIONS: dict[str, ValueAssumption] = {
    "CBP": ValueAssumption(
        "CBP", 0.0,
        "Placeholder pending verified program economics; see docs/research/.",
        "", "unverified"),
    "KED": ValueAssumption(
        "KED", 0.0,
        "Placeholder pending verified program economics; see docs/research/.",
        "", "unverified"),
}


@dataclass
class PanelEconomics:
    """What the panel's open gaps are modelled to be worth, with its assumptions attached."""

    gaps_by_measure: dict[str, int]
    value_by_measure: dict[str, float]
    total_usd: float
    assumptions: list[dict] = field(default_factory=list)
    caveats: list[str] = field(default_factory=list)

    def to_dict(self) -> dict:
        return self.__dict__.copy()


def value_panel(open_gaps_by_measure: dict[str, int]) -> PanelEconomics:
    value, assumptions = {}, []
    for mid, count in open_gaps_by_measure.items():
        a = GAP_VALUE_ASSUMPTIONS.get(mid)
        if a is None:
            continue
        value[mid] = round(a.usd * count, 2)
        assumptions.append({"measure": mid, "usd_per_gap": a.usd, "basis": a.basis,
                            "source": a.source, "confidence": a.confidence})
    unverified = [a["measure"] for a in assumptions if a["confidence"] == "unverified"]
    caveats = ["Modelled estimate, not a quoted or guaranteed payment."]
    if unverified:
        caveats.append(f"Per-gap value not yet verified for: {', '.join(sorted(unverified))}. "
                       "Shown as $0 rather than guessed.")
    return PanelEconomics(open_gaps_by_measure, value, round(sum(value.values()), 2),
                          assumptions, caveats)
