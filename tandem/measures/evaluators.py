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

    # diagnosis_value_sets is an AND: every named set must match (CBP needs
    # hypertension, KED needs diabetes).
    for vs_name in spec.params.get("diagnosis_value_sets", []):
        if not facts.has_condition(spec.codes(vs_name)):
            return _ineligible(spec, facts, f"No qualifying {vs_name} diagnosis on record.")

    # diagnosis_any_of is an OR: one match puts the patient in the denominator.
    # The ACCESS tracks are defined this way -- several conditions qualify a
    # beneficiary for the same measure.
    any_of = spec.params.get("diagnosis_any_of", [])
    if any_of and not any(facts.has_condition(spec.codes(n)) for n in any_of):
        return _ineligible(spec, facts,
                           "No qualifying diagnosis on record (" + ", ".join(any_of) + ").")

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

    detail = {"systolic": systolic, "diastolic": diastolic, "source": source,
              "patient_action": spec.p("patient_action")}
    # ACCESS scores systolic only, against a stricter target than HEDIS.
    baseline = facts.obs_in(["8480-6"], start, end, allowed)[0]
    detail["baseline_systolic"] = baseline.value
    detail |= _route(systolic, spec.p("access_systolic_target"),
                     spec.p("access_improvement_mmhg"), lower_is_better=True, unit=" mmHg")

    return Gap(facts.id, spec.id, GAP,
               f"Most recent reading {reading} on {last_date}{src_note}: {breach}.",
               value=reading, observed_on=last_date,
               action=spec.p("action"), detail=detail)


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


def _route(value: float, target: float, improvement: float,
           lower_is_better: bool = True, unit: str = "") -> dict:
    """Which of the two routes to success is actually reachable this year.

    CMS ACCESS pays when a patient reaches CONTROL *or* achieves a MINIMUM
    IMPROVEMENT from their own baseline. For someone far from target the control
    route is fantasy and the improvement route is routine; for someone close the
    reverse is true. Choosing between them changes what you actually do, so the
    engine computes it rather than leaving a clinician to eyeball it.

    This is arithmetic over spec parameters -- no model is involved.
    """
    gap_to_target = (value - target) if lower_is_better else (target - value)
    reaches_target = gap_to_target <= improvement
    if reaches_target:
        return {
            "route": "control",
            "route_label": f"{abs(gap_to_target):.0f}{unit} from target",
            "distance_to_target": round(gap_to_target, 1),
            "improvement_needed": round(gap_to_target, 1),
            "route_reason": (f"Target is {abs(gap_to_target):.0f}{unit} away, within the "
                             f"{improvement:.0f}{unit} improvement bar, so aiming for "
                             "control is the shorter path."),
        }
    return {
        "route": "improvement",
        "route_label": f"-{improvement:.0f}{unit} reachable",
        "distance_to_target": round(gap_to_target, 1),
        "improvement_needed": round(improvement, 1),
        "route_reason": (f"Target is {abs(gap_to_target):.0f}{unit} away. The "
                         f"{improvement:.0f}{unit} improvement route is the realistic "
                         "one this period."),
    }


def _baseline_and_latest(facts: PatientFacts, codes, start, end, allowed):
    """Earliest and latest qualifying value in the window.

    ACCESS scores improvement against the patient's own starting point, so both
    ends matter. Returns (baseline, latest); they are the same Obs when only one
    reading exists, in which case no improvement can be demonstrated yet.
    """
    series = facts.obs_in(codes, start, end, allowed)
    if not series:
        return None, None
    return series[0], series[-1]


@evaluator("HBD")
def hba1c_poor_control(spec: MeasureSpec, facts: PatientFacts, as_of: date) -> Gap:
    """HEDIS HBD is an INVERSE measure: the numerator is poor control (>9.0%).

    A missing result counts as poor control, so there is no UNVERIFIABLE state
    for an eligible patient with no test -- NCQA says that is a failure, not an
    unknown, and reporting it as unverifiable would overstate performance.
    """
    gate = _denominator_check(spec, facts, as_of)
    if gate:
        return gate

    start, end = measurement_year(as_of)
    allowed = spec.p("allowed_sources")
    baseline, latest = _baseline_and_latest(facts, spec.codes("hba1c"), start, end, allowed)
    poor, target = spec.p("hba1c_poor_control"), spec.p("hba1c_target")

    if latest is None:
        return Gap(facts.id, spec.id, GAP,
                   f"No HbA1c on record in {as_of.year}. Under this measure a missing "
                   "result counts the same as poor control.",
                   action=spec.p("action"),
                   detail={"missing": True, "patient_action": spec.p("patient_action")})

    value = latest.value
    detail = {"hba1c": value, "baseline": baseline.value, "baseline_date": baseline.date,
              "source": latest.source, "patient_action": spec.p("patient_action")}

    if value > poor:
        # Which route to payment is actually reachable this year? Both the CMS
        # ACCESS target and the improvement delta are spec parameters, so this
        # stays arithmetic.
        delta = spec.p("access_improvement_points")
        detail |= _route(value, target, delta, lower_is_better=True, unit="%")
        return Gap(facts.id, spec.id, GAP,
                   f"HbA1c {value:.1f}% on {latest.date} is above {poor:.1f}%.",
                   value=f"{value:.1f}%", observed_on=latest.date,
                   action=spec.p("action"), detail=detail)

    return Gap(facts.id, spec.id, MET,
               f"HbA1c {value:.1f}% on {latest.date} is at or below {poor:.1f}%.",
               value=f"{value:.1f}%", observed_on=latest.date, detail=detail)


@evaluator("LDL")
def ldl_control(spec: MeasureSpec, facts: PatientFacts, as_of: date) -> Gap:
    """CMS ACCESS LDL-C: control OR a 30 mg/dL reduction from baseline."""
    gate = _denominator_check(spec, facts, as_of)
    if gate:
        return gate

    start, end = measurement_year(as_of)
    allowed = spec.p("allowed_sources")
    baseline, latest = _baseline_and_latest(facts, spec.codes("ldl"), start, end, allowed)

    # ASCVD carries the stricter target, so establish the risk category first.
    codes = {c["code"] for c in facts.conditions}
    ascvd = bool(codes & set(spec.codes("ascvd")))
    target = spec.p("ldl_target_ascvd") if ascvd else spec.p("ldl_target_dyslipidemia")
    category = "ASCVD" if ascvd else "dyslipidemia"

    if latest is None:
        return Gap(facts.id, spec.id, UNVERIFIABLE,
                   f"No LDL-C on record in {as_of.year}, so control cannot be verified.",
                   action=spec.p("action"),
                   detail={"missing": True, "target": target, "risk_category": category,
                           "patient_action": spec.p("patient_action")})

    value = latest.value
    detail = {"ldl": value, "target": target, "risk_category": category,
              "baseline": baseline.value, "baseline_date": baseline.date,
              "source": latest.source, "patient_action": spec.p("patient_action")}

    reduction = baseline.value - value
    improvement = spec.p("access_improvement_mg_dl")
    if value < target:
        return Gap(facts.id, spec.id, MET,
                   f"LDL-C {value:.0f} mg/dL on {latest.date} is below the {category} "
                   f"target of {target:.0f}.",
                   value=f"{value:.0f} mg/dL", observed_on=latest.date, detail=detail)
    if reduction >= improvement:
        return Gap(facts.id, spec.id, MET,
                   f"LDL-C fell {reduction:.0f} mg/dL from {baseline.value:.0f} to {value:.0f} "
                   f"since {baseline.date}, meeting the {improvement:.0f} mg/dL improvement bar.",
                   value=f"{value:.0f} mg/dL", observed_on=latest.date, detail=detail)

    detail |= _route(value, target, improvement, lower_is_better=True, unit=" mg/dL")
    return Gap(facts.id, spec.id, GAP,
               f"LDL-C {value:.0f} mg/dL on {latest.date} is at or above the {category} "
               f"target of {target:.0f}.",
               value=f"{value:.0f} mg/dL", observed_on=latest.date,
               action=spec.p("action"), detail=detail)


@evaluator("WEIGHT")
def weight_control(spec: MeasureSpec, facts: PatientFacts, as_of: date) -> Gap:
    """CMS ACCESS weight: BMI under 30 with no meaningful gain, OR a 5% reduction."""
    gate = _denominator_check(spec, facts, as_of)
    if gate:
        return gate

    start, end = measurement_year(as_of)
    allowed = spec.p("allowed_sources")
    bmi_base, bmi_last = _baseline_and_latest(facts, spec.codes("bmi"), start, end, allowed)
    wt_base, wt_last = _baseline_and_latest(facts, spec.codes("weight"), start, end, allowed)

    if bmi_last is None and wt_last is None:
        return Gap(facts.id, spec.id, UNVERIFIABLE,
                   f"No weight or BMI on record in {as_of.year}.",
                   action=spec.p("action"),
                   detail={"missing": True, "patient_action": spec.p("patient_action")})

    target = spec.p("bmi_target")
    detail = {"patient_action": spec.p("patient_action")}
    if bmi_last:
        detail |= {"bmi": bmi_last.value, "bmi_date": bmi_last.date,
                   "bmi_baseline": bmi_base.value, "source": bmi_last.source}
    if wt_last:
        detail |= {"weight_kg": wt_last.value, "weight_baseline_kg": wt_base.value,
                   "weight_source": wt_last.source}

    # Route 2 first: a 5% loss succeeds regardless of where BMI landed.
    if wt_base and wt_last and wt_base.value > 0:
        pct = (wt_base.value - wt_last.value) / wt_base.value * 100
        detail["weight_change_pct"] = round(-pct, 1)
        if pct >= spec.p("access_improvement_pct"):
            return Gap(facts.id, spec.id, MET,
                       f"Weight fell {pct:.1f}% since {wt_base.date}, meeting the "
                       f"{spec.p('access_improvement_pct'):.0f}% reduction bar.",
                       value=f"-{pct:.1f}%", observed_on=wt_last.date, detail=detail)

    if bmi_last is None:
        return Gap(facts.id, spec.id, UNVERIFIABLE,
                   f"Weight recorded in {as_of.year} but no BMI, so control cannot be scored.",
                   action=spec.p("action"), detail=detail)

    value = bmi_last.value
    if value < target:
        return Gap(facts.id, spec.id, MET,
                   f"BMI {value:.1f} on {bmi_last.date} is below {target:.0f}.",
                   value=f"BMI {value:.1f}", observed_on=bmi_last.date, detail=detail)

    detail |= _route(value, target, value * spec.p("access_improvement_pct") / 100,
                     lower_is_better=True, unit="")
    return Gap(facts.id, spec.id, GAP,
               f"BMI {value:.1f} on {bmi_last.date} is at or above {target:.0f}.",
               value=f"BMI {value:.1f}", observed_on=bmi_last.date,
               action=spec.p("action"), detail=detail)
