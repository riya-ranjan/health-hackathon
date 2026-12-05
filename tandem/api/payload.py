"""Build the UI payload: one JSON document holding everything both interfaces need.

Computed once, ahead of time, from the deterministic engine. The web app is a pure
view over this. That keeps the demo offline-capable, makes the UI impossible to
desync from the engine, and keeps the whole panel small enough to sit on a phone.
"""
from __future__ import annotations

import json
from datetime import date
from pathlib import Path

from ..agent import NoModel, draft_order, phrase_for_patient, prioritize
from ..econ import REWARD_RULES, offer_reward, value_panel
from ..fhir import DIASTOLIC, HBA1C, PatientFacts, SYSTOLIC, load_panel
from ..measures import EXCLUDED, GAP, MET, NOT_ELIGIBLE, UNVERIFIABLE, Gap, MeasureEngine


def _trend(facts: PatientFacts, codes, limit: int = 8) -> list[dict]:
    seen: dict[str, float] = {}
    for o in facts.observations:
        if o.code in codes and o.value is not None:
            seen[o.date] = o.value
    return [{"date": d, "value": v} for d, v in sorted(seen.items())[-limit:]]


def build_payload(panel: list[PatientFacts], as_of: date, backend=None) -> dict:
    backend = backend or NoModel()
    engine = MeasureEngine()
    specs = engine.specs
    results = engine.evaluate_panel(panel, as_of)
    by_id = {p.id: p for p in panel}

    measures_meta = {
        mid: {
            "id": mid, "title": s.title, "short_title": s.short_title,
            "programs": s.programs, "measure_type": s.measure_type,
            "high_priority": s.high_priority, "sources": s.sources,
            "notes": s.notes, "unverified": s.unverified,
            "params": {k: v for k, v in s.params.items()
                       if k in ("age_min", "age_max", "systolic_max", "diastolic_max",
                                "requires_both", "reading_rule", "allowed_sources")},
        }
        for mid, s in specs.items()
    }

    # ---- per-measure performance (the provider's scorecard) ----
    performance = {}
    for mid in specs:
        states = [g.status for gaps in results.values() for g in gaps if g.measure_id == mid]
        met = states.count(MET)
        gap = states.count(GAP)
        unv = states.count(UNVERIFIABLE)
        denominator = met + gap + unv
        performance[mid] = {
            "measure": mid,
            "met": met, "gap": gap, "unverifiable": unv,
            "excluded": states.count(EXCLUDED), "not_eligible": states.count(NOT_ELIGIBLE),
            "denominator": denominator,
            "rate": round(100 * met / denominator, 1) if denominator else None,
            # Best case = every unverifiable patient turns out to be controlled.
            "rate_ceiling": round(100 * (met + unv) / denominator, 1) if denominator else None,
        }

    # ---- the provider worklist ----
    worklist = []
    for pid, gaps in results.items():
        facts = by_id[pid]
        ranked = prioritize(gaps, specs)
        if not ranked:
            continue
        top = ranked[0]
        worklist.append({
            "patient_id": pid,
            "name": facts.name,
            "age": facts.age_on(date(as_of.year, 12, 31)),
            "sex": facts.sex,
            "top_measure": top.gap.measure_id,
            "top_status": top.gap.status,
            "score": top.score,
            "why": top.why,
            "reason": top.gap.reason,
            "value": top.gap.value,
            "observed_on": top.gap.observed_on,
            "open_count": sum(1 for r in ranked if r.gap.status == GAP),
            "unverifiable_count": sum(1 for r in ranked if r.gap.status == UNVERIFIABLE),
            "order": draft_order(top.gap, specs[top.gap.measure_id]) if top.gap.action else None,
        })
    worklist.sort(key=lambda w: (-w["score"], w["name"]))

    # ---- per-patient detail, for both interfaces ----
    patients = {}
    for pid, gaps in results.items():
        facts = by_id[pid]
        ranked = prioritize(gaps, specs)
        actions = []
        awarded = 0.0
        for r in ranked:
            spec = specs[r.gap.measure_id]
            phrasing = phrase_for_patient(r.gap, spec, backend)
            reward = offer_reward(r.gap.measure_id, awarded, gap_is_open=(r.gap.status == GAP))
            if reward.allowed:
                awarded += reward.value_usd
            actions.append({
                "measure": r.gap.measure_id,
                "measure_title": spec.title,
                "status": r.gap.status,
                "score": r.score,
                "why": r.why,
                "clinical_reason": r.gap.reason,
                "provider_action": r.gap.action,
                "patient_text": phrasing["text"],
                "patient_text_is_model_draft": phrasing["is_model_draft"],
                "patient_text_source": phrasing["source"],
                "reward": reward.to_dict(),
                "sources": spec.sources,
            })
        patients[pid] = {
            "id": pid,
            "name": facts.name,
            "age": facts.age_on(date(as_of.year, 12, 31)),
            "sex": facts.sex,
            "conditions": sorted({c["display"] for c in facts.conditions if c.get("display")})[:14],
            "measures": [g.to_dict() for g in gaps],
            "actions": actions,
            "rewards_awarded_usd": round(awarded, 2),
            "trends": {
                "systolic": _trend(facts, SYSTOLIC),
                "diastolic": _trend(facts, DIASTOLIC),
                "hba1c": _trend(facts, HBA1C),
            },
        }

    open_by_measure = {mid: performance[mid]["gap"] for mid in specs}
    econ = value_panel(open_by_measure)

    alive = [p for p in panel if not p.deceased]
    return {
        "generated": as_of.isoformat(),
        "measurement_year": as_of.year,
        "data_source": {
            "name": "Synthea synthetic patient records (public sample set)",
            "url": "https://synthetichealth.github.io/synthea-sample-data/",
            "note": "Synthetic data. No real patient information is present in this app.",
            "patients_total": len(panel),
            "patients_alive": len(alive),
        },
        "model_backend": backend.name,
        "measures": measures_meta,
        "performance": performance,
        "worklist": worklist,
        "patients": patients,
        "economics": econ.to_dict(),
        "reward_rules": REWARD_RULES,
    }


def write_payload(panel_path: str | Path, out_path: str | Path, as_of: date) -> Path:
    payload = build_payload(load_panel(panel_path), as_of)
    out = Path(out_path)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(payload, separators=(",", ":")))
    return out
