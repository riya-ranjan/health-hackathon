"""The fulfillment layer: what happens after a clinician approves.

These tests exist because this is the part of the system that could do real
harm if it drifted -- it is the only module that proposes therapy changes or
sends anything outward.
"""
from datetime import date

import pytest

from tandem.agent.fulfillment import (
    APPROVAL, DEVICE, LAB_ORDER, MESSAGE, READY, RX_RENEWAL, VISIT,
    PatientContext, approve, context_for, plan_for,
)
from tandem.fhir import Obs, PatientFacts
from tandem.measures import MeasureEngine, GAP

AS_OF = date(2026, 12, 5)
HTN, DM = "59621000", "44054006"
NO_TRANSPORT, ISOLATED, CKD3 = "713458007", "422650009", "433144002"


@pytest.fixture(scope="module")
def engine():
    return MeasureEngine()


def patient(conditions=(), observations=(), medications=(), **kw):
    base = dict(id="p1", name="Test Patient", birth_date="1970-01-01", sex="female",
                conditions=[{"code": c, "display": c, "onset": "2020-01-01"} for c in conditions],
                observations=list(observations), procedures=[], medications=list(medications),
                encounters=[{"date": "2026-03-01", "class": "AMB", "type": "visit"}])
    return PatientFacts(**{**base, **kw})


def bp(d, sys_, dia, source="ehr"):
    return [Obs("8480-6", d, sys_, "mm[Hg]", source), Obs("8462-4", d, dia, "mm[Hg]", source)]


def gap_for(engine, facts, mid):
    g = next(x for x in engine.evaluate_patient(facts, AS_OF) if x.measure_id == mid)
    assert g.status == GAP, f"expected a gap for {mid}, got {g.status}: {g.reason}"
    return g, engine.specs[mid]


# ---------- nothing goes out without a clinician ----------

def test_every_outward_step_starts_awaiting_signoff(engine):
    facts = patient([HTN], bp("2026-06-01", 152, 96))
    g, spec = gap_for(engine, facts, "CBP")
    plan = plan_for(g, spec, context_for(facts))

    outward = [s for s in plan.steps if s.kind in (LAB_ORDER, VISIT, RX_RENEWAL, DEVICE)]
    assert outward, "plan should propose something"
    for step in outward:
        assert step.status == APPROVAL
        assert step.requires_signoff


def test_approve_releases_only_the_named_kinds(engine):
    facts = patient([HTN], bp("2026-06-01", 152, 96))
    g, spec = gap_for(engine, facts, "CBP")
    plan = approve(plan_for(g, spec, context_for(facts)), kinds=[VISIT])

    by_kind = {s.kind: s for s in plan.steps}
    assert by_kind[VISIT].status == READY
    assert by_kind[DEVICE].status == APPROVAL, "approving a visit must not ship a device"


# ---------- prescribing stays narrow ----------

def test_no_prescription_is_drafted_for_a_patient_not_already_on_one(engine):
    """Starting a statin is a therapy decision. The planner must decline it."""
    facts = patient([DM, "55822004"],
                    [Obs("18262-6", "2026-05-01", 150.0, "mg/dL", "ehr")])
    g, spec = gap_for(engine, facts, "LDL")
    plan = plan_for(g, spec, context_for(facts))

    assert not [s for s in plan.steps if s.kind == RX_RENEWAL]
    assert any("therapy decision" in n for n in plan.notes)


def test_renewal_is_drafted_only_when_the_drug_is_already_on_record(engine):
    facts = patient([DM, "55822004"],
                    [Obs("18262-6", "2026-05-01", 150.0, "mg/dL", "ehr")],
                    medications=[{"code": "36567", "display": "simvastatin",
                                  "start": "2024-01-01"}])
    g, spec = gap_for(engine, facts, "LDL")
    plan = plan_for(g, spec, context_for(facts))

    rx = [s for s in plan.steps if s.kind == RX_RENEWAL]
    assert len(rx) == 1
    assert rx[0].status == APPROVAL
    assert "already on the record" in rx[0].detail


# ---------- personalisation comes from coded data ----------

def test_transport_barrier_changes_the_procedure_not_just_the_wording(engine):
    """Someone who cannot get to a lab gets a mail-in kit, not a lab slip."""
    plain = patient([DM], [Obs("33914-3", "2026-05-01", 55.0, "mL/min", "ehr")])
    blocked = patient([DM, NO_TRANSPORT],
                      [Obs("33914-3", "2026-05-01", 55.0, "mL/min", "ehr")])

    g1, spec = gap_for(engine, plain, "KED")
    g2, _ = gap_for(engine, blocked, "KED")

    ordinary = plan_for(g1, spec, context_for(plain)).steps[0]
    adapted = plan_for(g2, spec, context_for(blocked)).steps[0]

    assert "mail-in" not in ordinary.label
    assert "mail-in" in adapted.label
    assert adapted.patient_visible


def test_a_connected_device_suppresses_the_cuff_shipment(engine):
    facts = patient([HTN], bp("2026-06-01", 152, 96, source="device"))
    g, spec = gap_for(engine, facts, "CBP")
    plan = plan_for(g, spec, context_for(facts))

    assert not [s for s in plan.steps if s.kind == DEVICE]
    assert any("no cuff shipped" in n for n in plan.notes)


def test_context_is_read_from_codes_and_never_invented():
    facts = patient([DM, NO_TRANSPORT, ISOLATED, CKD3])
    ctx = context_for(facts)
    assert ctx.no_transport and ctx.isolated and ctx.advanced_ckd and ctx.diabetic
    assert not ctx.on_statin and not ctx.has_connected_device

    bare = context_for(patient([]))
    assert bare == PatientContext()
    assert bare.reasons() == []


def test_patient_visible_steps_carry_the_spec_language_not_an_invention(engine):
    facts = patient([DM], [Obs("33914-3", "2026-05-01", 55.0, "mL/min", "ehr")])
    g, spec = gap_for(engine, facts, "KED")
    plan = plan_for(g, spec, context_for(facts))

    msg = next(s for s in plan.steps if s.kind == MESSAGE)
    assert msg.detail == spec.p("patient_action")
    assert msg.status == READY and not msg.requires_signoff
