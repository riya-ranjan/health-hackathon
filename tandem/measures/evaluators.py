"""Evaluators: one per measure. Pure functions, no model, no network.

Each returns exactly one Gap. The `reason` field must explain the determination
well enough that a clinician can disagree with it on the spot — that is the
difference between a worklist they trust and one they ignore.
"""
from __future__ import annotations

from datetime import date

from ..fhir import PatientFacts
from .engine import (
    EXCLUDED, GAP, MET, NOT_ELIGIBLE, UNVERIFIABLE,
    Gap, MeasureSpec, check_common_exclusions, eligible_by_age, evaluator,
    has_qualifying_visit, measurement_year,
)


def _ineligible(spec, facts, reason) -> Gap:
    return Gap(facts.id, spec.id, NOT_ELIGIBLE, reason)


def _denominator_check(spec: MeasureSpec, facts: PatientFacts, as_of: date) -> Gap | None:
    """Shared gate: alive, in age range, has qualifying diagnosis and visit, not excluded."""
    if facts.deceased:
        return _ineligible(spec, facts, "Deceased.")
    if not eligible_by_age(spec, facts, as_of):
        age = facts.age_on(date(as_of.year, 12, 31))
        return _ineligible(spec, facts, f"Age {age} outside {spec.p('age_min')}-{spec.p('age_max')}.")

    for vs_name in spec.params.get("diagnosis_value_sets", []):
        if not facts.has_condition(spec.codes(vs_name)):
            return _ineligible(spec, facts, f"No qualifying {vs_name} diagnosis on record.")

    if not has_qualifying_visit(spec, facts, as_of):
        return _ineligible(spec, facts,
                           f"No encounter in {as_of.year}; not in the denominator until seen.")

    excluded = check_common_exclusions(spec, facts, as_of)
    if excluded:
        return Gap(facts.id, spec.id, EXCLUDED, excluded)
    return None


@evaluator("CBP")
def controlling_high_blood_pressure(spec: MeasureSpec, facts: PatientFacts, as_of: date) -> Gap:
    gate = _denominator_check(spec, facts, as_of)
    if gate:
        return gate

    start, end = measurement_year(as_of)
    allowed = spec.p("allowed_sources")
    sys_obs = facts.obs_in(["8480-6"], start, end, allowed)
    dia_obs = facts.obs_in(["8462-4"], start, end, allowed)

    if not sys_obs or not dia_obs:
        return Gap(facts.id, spec.id, UNVERIFIABLE,
                   f"No blood pressure recorded in {as_of.year}. A reading is needed before this "
                   "measure can be scored either way.",
                   action="Obtain and document a blood pressure reading.",
                   detail={"missing": "blood_pressure"})

    # The determination uses the most recent reading in the measurement year.
    last_date = max(sys_obs[-1].date, dia_obs[-1].date)
    sys_same = [o for o in sys_obs if o.date == last_date]
    dia_same = [o for o in dia_obs if o.date == last_date]
    if not sys_same or not dia_same:
        return Gap(facts.id, spec.id, UNVERIFIABLE,
                   f"Most recent systolic and diastolic readings are not from the same date "
                   f"({sys_obs[-1].date} vs {dia_obs[-1].date}); cannot score a paired reading.",
                   action="Document a complete blood pressure (systolic and diastolic together).",
                   detail={"systolic_date": sys_obs[-1].date, "diastolic_date": dia_obs[-1].date})

    # If several readings share the date, the lowest counts (HEDIS convention).
    systolic = min(o.value for o in sys_same)
    diastolic = min(o.value for o in dia_same)
    source = sys_same[-1].source
    controlled = systolic < spec.p("systolic_max") and diastolic < spec.p("diastolic_max")
    reading = f"{systolic:.0f}/{diastolic:.0f}"
    src_note = "" if source == "ehr" else f" ({source}-reported)"

    if controlled:
        return Gap(facts.id, spec.id, MET,
                   f"Most recent reading {reading} on {last_date}{src_note} is below "
                   f"{spec.p('systolic_max')}/{spec.p('diastolic_max')}.",
                   value=reading, observed_on=last_date,
                   detail={"systolic": systolic, "diastolic": diastolic, "source": source})

    # Name the component that actually breached. Saying a 119/102 reading "is at
    # or above 140/90" is literally false and invites a reader to distrust the
    # rest of the row; only the diastolic failed.
    sys_max, dia_max = spec.p("systolic_max"), spec.p("diastolic_max")
    sys_high, dia_high = systolic >= sys_max, diastolic >= dia_max
    if sys_high and dia_high:
        breach = (f"systolic {systolic:.0f} and diastolic {diastolic:.0f} are at or above "
                  f"{sys_max:.0f}/{dia_max:.0f}")
    elif sys_high:
        breach = f"systolic {systolic:.0f} is at or above {sys_max:.0f}"
    else:
        breach = f"diastolic {diastolic:.0f} is at or above {dia_max:.0f}"

    return Gap(facts.id, spec.id, GAP,
               f"Most recent reading {reading} on {last_date}{src_note}: {breach}.",
               value=reading, observed_on=last_date,
               action=spec.p("action"),
               detail={"systolic": systolic, "diastolic": diastolic, "source": source,
                       "patient_action": spec.p("patient_action")})


@evaluator("KED")
def kidney_health_evaluation(spec: MeasureSpec, facts: PatientFacts, as_of: date) -> Gap:
    gate = _denominator_check(spec, facts, as_of)
    if gate:
        return gate

    start, end = measurement_year(as_of)
    allowed = spec.p("allowed_sources")
    egfr = facts.latest_obs(spec.codes("egfr"), start, end, allowed)
    uacr = facts.latest_obs(spec.codes("uacr"), start, end, allowed)

    have = {"egfr": egfr, "uacr": uacr}
    missing = [k for k, v in have.items() if v is None]

    if not missing:
        return Gap(facts.id, spec.id, MET,
                   f"eGFR {egfr.value:.0f} on {egfr.date} and uACR {uacr.value:.1f} on {uacr.date}; "
                   "both components present this year.",
                   value=f"eGFR {egfr.value:.0f} / uACR {uacr.value:.1f}",
                   observed_on=max(egfr.date, uacr.date),
                   detail={"egfr": egfr.value, "egfr_date": egfr.date,
                           "uacr": uacr.value, "uacr_date": uacr.date})

    labels = {"egfr": "eGFR (blood)", "uacr": "uACR (urine albumin-creatinine ratio)"}
    present = [f"{labels[k]} done {v.date}" for k, v in have.items() if v]
    missing_txt = " and ".join(labels[m] for m in missing)
    detail = {"missing": missing, "patient_action": spec.p("patient_action")}
    if egfr:
        detail |= {"egfr": egfr.value, "egfr_date": egfr.date}
    if uacr:
        detail |= {"uacr": uacr.value, "uacr_date": uacr.date}

    reason = f"Missing {missing_txt} in {as_of.year}."
    if present:
        reason += " " + "; ".join(present) + "."
    reason += " This measure requires both components in the same year."

    return Gap(facts.id, spec.id, GAP, reason,
               action=("Order uACR (urine albumin + creatinine)." if missing == ["uacr"]
                       else spec.p("action")),
               detail=detail)
