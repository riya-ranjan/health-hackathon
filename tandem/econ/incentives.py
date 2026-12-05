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
# The per-gap dollar figures are NOT defined here. They live in schedules.py,
# read from published payer documents with a source URL and a verification
# level on each one. This module only does the arithmetic over them.
#
# The result is deliberately a RANGE across cited payers, never a point
# estimate: the real distribution is bimodal (screenings $5-$50, outcome and
# medication-safety measures $100-$500), so a blended rate would misrank the
# worklist, and the worklist is the product.
# --------------------------------------------------------------------------

from .schedules import value_open_gaps


@dataclass
class PanelEconomics:
    """What the panel's open gaps are worth under published payer schedules.

    Carries a low and a high bound with the payer named at each end. There is
    no single total, because no single total is honest.
    """

    gaps_by_measure: dict[str, int]
    low_total_usd: float
    high_total_usd: float
    per_measure: list[dict] = field(default_factory=list)
    measures_without_schedule: list[str] = field(default_factory=list)
    caveats: list[str] = field(default_factory=list)

    def to_dict(self) -> dict:
        return self.__dict__.copy()


def value_panel(open_gaps_by_measure: dict[str, int]) -> PanelEconomics:
    """Value the panel's open gaps against the published schedules in schedules.py."""
    r = value_open_gaps(open_gaps_by_measure)
    caveats = list(r["caveats"])
    if r["measures_without_schedule"]:
        caveats.append(
            "No published per-gap schedule on file for: "
            f"{', '.join(sorted(r['measures_without_schedule']))}. "
            "Excluded from the range rather than guessed."
        )
    return PanelEconomics(
        gaps_by_measure=dict(open_gaps_by_measure),
        low_total_usd=r["low_total_usd"],
        high_total_usd=r["high_total_usd"],
        per_measure=r["per_measure"],
        measures_without_schedule=r["measures_without_schedule"],
        caveats=caveats,
    )


# --------------------------------------------------------------------------
# Giving a patient money back, lawfully.
#
# Direct cash is the one form of patient remuneration that no safe harbor
# protects: 1001.952(hh) excludes cash and cash equivalents outright, and that
# exclusion is the point of the provision rather than an oversight. So Tandem
# does not pay patients cash.
#
# Waiving their cost-sharing does put money back in their pocket, and it is
# expressly contemplated. The CMS ACCESS Model offers participants the
# CMS-sponsored model patient incentive safe harbor at 42 CFR 1001.952(ii)(2)
# "to ACCESS Participants who wish to forego collection of beneficiary
# cost-sharing for OAPs as a beneficiary engagement incentive" (RFA p.32, p.40).
#
# (ii)(2) carries NO dollar cap, unlike (hh)'s $500. Its conditions are
# different in kind: the incentive must advance a goal of the model, have a
# direct connection to the patient's health care, be furnished by the
# participant or an agent under its direction and control, be recorded and
# available to the Secretary, and satisfy the model's own requirements. The
# regulation also states a patient may retain what they are given.
# --------------------------------------------------------------------------

COST_SHARING_WAIVER = {
    "mechanism": "waive_beneficiary_cost_sharing",
    "available_under": "CMS ACCESS Model",
    "safe_harbor": "42 CFR 1001.952(ii)(2) CMS-sponsored model patient incentive",
    "annual_cap_usd_per_patient": None,     # (ii)(2) sets no dollar cap
    "cash_allowed": False,                  # still never cash
    "applies_to": "coinsurance and copays on the model's outcome-aligned payments",
    "must_be_uniform": True,                # elections apply to all beneficiaries in a track
    "conditions": [
        "Must advance one or more goals of the CMS-sponsored model.",
        "Must have a direct connection to the patient's health care.",
        "Must be furnished by the participant, or an agent under its direction and control.",
        "Records must be available to the Secretary on request.",
        "Election is uniform across all beneficiaries in a track; it cannot be targeted.",
    ],
    "citation": "42 CFR 1001.952(ii)(2); CMS ACCESS Model Request for Applications v1.1, "
                "pp. 32 and 40. https://www.cms.gov/priorities/innovation/files/access-rfa.pdf",
    "caveat": "Our reading of the RFA and the regulation, not legal advice. The ACCESS "
              "Participation Agreement -- which the FAQ says carries a broader "
              "'Beneficiary Engagement Incentive' -- is not published, so the operative "
              "limits are not publicly knowable. Counsel review required.",
    "conflict": "The RFA scopes the (ii)(2) election to cost-sharing only, while the CMS "
                "Technical FAQs assert a broader authority to furnish items including "
                "devices under a 'Beneficiary Engagement Incentive' whose terms are "
                "non-public. We could not resolve which controls, and do not collapse it.",
}


def estimate_cost_sharing_relief(open_gaps: int, coinsurance_rate: float = 0.20,
                                 avg_service_usd: float = 0.0) -> dict:
    """What a cost-sharing waiver would be worth to one patient.

    Returns zero with a stated reason when the underlying service amount is not
    known, rather than inventing one. ACCESS OAP amounts are published, but we
    have not verified them, so the default is deliberately 0.
    """
    if avg_service_usd <= 0:
        return {
            "available": False,
            "usd": 0.0,
            "reason": ("Per-service ACCESS payment amounts not yet verified, so the "
                       "waiver's dollar value is not estimated. The mechanism is real; "
                       "the number would be a guess."),
            "mechanism": COST_SHARING_WAIVER["mechanism"],
            "safe_harbor": COST_SHARING_WAIVER["safe_harbor"],
        }
    usd = round(open_gaps * avg_service_usd * coinsurance_rate, 2)
    return {
        "available": True,
        "usd": usd,
        "basis": f"{open_gaps} services x ${avg_service_usd:.2f} x "
                 f"{coinsurance_rate:.0%} coinsurance",
        "mechanism": COST_SHARING_WAIVER["mechanism"],
        "safe_harbor": COST_SHARING_WAIVER["safe_harbor"],
    }
