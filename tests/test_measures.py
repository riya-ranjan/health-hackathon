"""Measure engine tests: synthetic facts, exact expected determinations."""
from datetime import date

import pytest

from tandem.fhir import Obs, PatientFacts
from tandem.measures import EXCLUDED, GAP, MET, NOT_ELIGIBLE, UNVERIFIABLE, MeasureEngine, parse_spec

AS_OF = date(2026, 12, 5)
HTN = "59621000"
DM = "44054006"


def patient(**kw) -> PatientFacts:
    base = dict(id="p1", name="Test Patient", birth_date="1970-01-01", sex="female",
                conditions=[], observations=[], procedures=[], medications=[],
                encounters=[{"date": "2026-03-01", "class": "AMB", "type": "visit"}])
    return PatientFacts(**{**base, **kw})


def bp(d, sys_, dia, source="ehr"):
    return [Obs("8480-6", d, sys_, "mm[Hg]", source), Obs("8462-4", d, dia, "mm[Hg]", source)]


@pytest.fixture(scope="module")
def engine():
    return MeasureEngine()


def one(engine, facts, mid):
    return next(g for g in engine.evaluate_patient(facts, AS_OF) if g.measure_id == mid)


# ---------- CBP ----------

def test_cbp_controlled_is_met(engine):
    g = one(engine, patient(conditions=[{"code": HTN, "display": "HTN", "onset": "2020-01-01"}],
                            observations=bp("2026-06-01", 128, 78)), "CBP")
    assert g.status == MET and g.value == "128/78"


@pytest.mark.parametrize("sys_,dia", [(145, 85), (135, 95), (145, 95), (140, 90)])
def test_cbp_uncontrolled_is_gap(engine, sys_, dia):
    """140/90 itself is a gap: the numerator requires strictly below both thresholds."""
    g = one(engine, patient(conditions=[{"code": HTN, "display": "HTN", "onset": "2020-01-01"}],
                            observations=bp("2026-06-01", sys_, dia)), "CBP")
    assert g.status == GAP and g.actionable


def test_cbp_gap_reason_names_the_component_that_breached(engine):
    """A 119/102 reading is uncontrolled on diastolic alone.

    Reporting it as "at or above 140/90" is literally false and is exactly the
    kind of claim a clinician checks first, so the reason must say which half
    of the reading failed.
    """
    htn = [{"code": HTN, "display": "HTN", "onset": "2020-01-01"}]

    diastolic_only = one(engine, patient(conditions=htn,
                                         observations=bp("2026-06-01", 119, 102)), "CBP")
    assert diastolic_only.status == GAP
    assert "diastolic 102 is at or above 90" in diastolic_only.reason
    assert "systolic" not in diastolic_only.reason

    systolic_only = one(engine, patient(conditions=htn,
                                        observations=bp("2026-06-01", 152, 84)), "CBP")
    assert "systolic 152 is at or above 140" in systolic_only.reason
    assert "diastolic" not in systolic_only.reason

    both = one(engine, patient(conditions=htn,
                               observations=bp("2026-06-01", 143, 109)), "CBP")
    assert "systolic 143 and diastolic 109 are at or above 140/90" in both.reason


def test_cbp_uses_most_recent_reading(engine):
    obs = bp("2026-02-01", 180, 110) + bp("2026-09-01", 120, 70)
    g = one(engine, patient(conditions=[{"code": HTN, "display": "HTN", "onset": "2020-01-01"}],
                            observations=obs), "CBP")
    assert g.status == MET and g.observed_on == "2026-09-01"


def test_cbp_lowest_reading_on_the_same_day_counts(engine):
    obs = bp("2026-09-01", 150, 95) + bp("2026-09-01", 132, 84)
    g = one(engine, patient(conditions=[{"code": HTN, "display": "HTN", "onset": "2020-01-01"}],
                            observations=obs), "CBP")
    assert g.status == MET and g.value == "132/84"


def test_cbp_no_reading_is_unverifiable_not_gap(engine):
    g = one(engine, patient(conditions=[{"code": HTN, "display": "HTN", "onset": "2020-01-01"}]), "CBP")
    assert g.status == UNVERIFIABLE and not g.actionable


def test_cbp_prior_year_reading_does_not_count(engine):
    g = one(engine, patient(conditions=[{"code": HTN, "display": "HTN", "onset": "2020-01-01"}],
                            observations=bp("2025-06-01", 120, 70)), "CBP")
    assert g.status == UNVERIFIABLE


def test_cbp_unpaired_readings_are_unverifiable(engine):
    obs = [Obs("8480-6", "2026-06-01", 130, "mm[Hg]"), Obs("8462-4", "2026-05-01", 80, "mm[Hg]")]
    g = one(engine, patient(conditions=[{"code": HTN, "display": "HTN", "onset": "2020-01-01"}],
                            observations=obs), "CBP")
    assert g.status == UNVERIFIABLE


def test_cbp_patient_reported_reading_is_labeled(engine):
    g = one(engine, patient(conditions=[{"code": HTN, "display": "HTN", "onset": "2020-01-01"}],
                            observations=bp("2026-06-01", 125, 75, source="patient")), "CBP")
    assert g.status == MET and "patient-reported" in g.reason and g.detail["source"] == "patient"


def test_cbp_requires_diagnosis_and_visit(engine):
    assert one(engine, patient(observations=bp("2026-06-01", 180, 110)), "CBP").status == NOT_ELIGIBLE
    g = one(engine, patient(conditions=[{"code": HTN, "display": "HTN", "onset": "2020-01-01"}],
                            observations=bp("2026-06-01", 180, 110), encounters=[]), "CBP")
    assert g.status == NOT_ELIGIBLE and "No encounter" in g.reason


@pytest.mark.parametrize("age_birth,expected", [("1930-01-01", NOT_ELIGIBLE), ("2012-01-01", NOT_ELIGIBLE),
                                                ("1970-01-01", GAP)])
def test_cbp_age_bounds(engine, age_birth, expected):
    g = one(engine, patient(birth_date=age_birth,
                            conditions=[{"code": HTN, "display": "HTN", "onset": "2020-01-01"}],
                            observations=bp("2026-06-01", 180, 110)), "CBP")
    assert g.status == expected


def test_cbp_esrd_excluded(engine):
    g = one(engine, patient(conditions=[{"code": HTN, "display": "HTN", "onset": "2020-01-01"},
                                        {"code": "46177005", "display": "ESRD", "onset": "2024-01-01"}],
                            observations=bp("2026-06-01", 180, 110)), "CBP")
    assert g.status == EXCLUDED and "ESRD" in g.reason


def test_deceased_not_eligible(engine):
    g = one(engine, patient(deceased=True,
                            conditions=[{"code": HTN, "display": "HTN", "onset": "2020-01-01"}],
                            observations=bp("2026-06-01", 180, 110)), "CBP")
    assert g.status == NOT_ELIGIBLE


# ---------- KED ----------

def dm_patient(obs):
    return patient(conditions=[{"code": DM, "display": "T2DM", "onset": "2019-01-01"}], observations=obs)


def test_ked_both_components_met(engine):
    g = one(engine, dm_patient([Obs("33914-3", "2026-04-01", 72, "mL/min"),
                                Obs("14959-1", "2026-04-01", 18.0, "mg/g")]), "KED")
    assert g.status == MET


def test_ked_missing_uacr_is_gap_and_names_the_order(engine):
    g = one(engine, dm_patient([Obs("33914-3", "2026-04-01", 72, "mL/min")]), "KED")
    assert g.status == GAP and "uACR" in g.action and g.detail["missing"] == ["uacr"]
    assert "eGFR (blood) done 2026-04-01" in g.reason


def test_ked_missing_both_is_gap(engine):
    g = one(engine, dm_patient([]), "KED")
    assert g.status == GAP and set(g.detail["missing"]) == {"egfr", "uacr"}


def test_ked_components_may_be_on_different_dates(engine):
    g = one(engine, dm_patient([Obs("33914-3", "2026-02-01", 72, "mL/min"),
                                Obs("14959-1", "2026-11-01", 18.0, "mg/g")]), "KED")
    assert g.status == MET


def test_ked_prior_year_component_does_not_count(engine):
    g = one(engine, dm_patient([Obs("33914-3", "2026-02-01", 72, "mL/min"),
                                Obs("14959-1", "2025-11-01", 18.0, "mg/g")]), "KED")
    assert g.status == GAP and g.detail["missing"] == ["uacr"]


def test_ked_ignores_patient_reported_labs(engine):
    """Labs must come from the EHR; a self-reported lab value can't satisfy KED."""
    g = one(engine, dm_patient([Obs("33914-3", "2026-02-01", 72, "mL/min"),
                                Obs("14959-1", "2026-11-01", 18.0, "mg/g", "patient")]), "KED")
    assert g.status == GAP


def test_ked_requires_diabetes(engine):
    g = one(engine, patient(observations=[Obs("33914-3", "2026-04-01", 72, "mL/min")]), "KED")
    assert g.status == NOT_ELIGIBLE


# ---------- spec integrity ----------

def test_spec_requires_source():
    with pytest.raises(ValueError, match="source"):
        parse_spec({"id": "X", "title": "t", "programs": {}, "measure_type": "process",
                    "params": {}, "value_sets": {}, "sources": []})


def test_every_spec_declares_sources_and_programs(engine):
    for spec in engine.specs.values():
        assert spec.sources and all(s.startswith("http") for s in spec.sources)
        assert spec.programs


# ---------- patient-facing language is bounded by law, not taste ----------

def test_patient_text_never_tells_a_patient_which_test_they_need():
    """The patient view gets no FDA 520(o)(1)(E) exemption.

    "Software functions that support or provide recommendations to patients or
    caregivers - not HCPs - meet the definition of a device." (FDA CDS guidance,
    January 29 2026.) So patient-facing copy may relay a decision the care team
    already made, or prompt a wellness action, but must not independently tell
    someone a test is due. See docs/research/fda-cds-line.md.
    """
    from pathlib import Path
    import json

    banned = [
        "you are due", "you're due", "you need", "you should get",
        "you must", "we recommend", "you require", "is due",
    ]
    relays = ["care team", "your doctor", "your provider", "clinician"]
    self_care = ["take your", "share the readings", "bring your"]

    spec_dir = Path(__file__).resolve().parent.parent / "tandem" / "measures" / "specs"
    specs = sorted(spec_dir.glob("*.json"))
    assert specs, "no measure specs found"

    for path in specs:
        spec = json.loads(path.read_text())
        text = (spec.get("params") or {}).get("patient_action")
        if not text:
            continue
        low = text.lower()
        for phrase in banned:
            assert phrase not in low, (
                f"{path.name}: patient_action says {phrase!r}, which tells the patient "
                f"what care they need. Relay the care team's decision instead.\n  {text}"
            )
        assert any(k in low for k in relays + self_care), (
            f"{path.name}: patient_action neither relays the care team nor prompts a "
            f"self-care action.\n  {text}"
        )


def test_provider_text_is_allowed_to_be_directive():
    """The provider side is the one that gets the exemption, so it may name the order."""
    from pathlib import Path
    import json

    spec_dir = Path(__file__).resolve().parent.parent / "tandem" / "measures" / "specs"
    for path in sorted(spec_dir.glob("*.json")):
        spec = json.loads(path.read_text())
        action = (spec.get("params") or {}).get("action")
        assert action, f"{path.name}: no provider action text"
        assert len(action) > 20
