"""Deterministic visit preparation; never used to score a quality measure."""
from __future__ import annotations

from datetime import UTC, date, datetime, timedelta
from math import isfinite

from .fhir import DIASTOLIC, SYSTOLIC, PatientFacts

METRICS = ("bp", "activity", "medication", "lifestyle", "nutrition", "sleep", "symptom", "mood")
ACTIVE_VISITS = {"scheduled", "rescheduled"}
STALE_DAYS = 90


def _day(value: str) -> date:
    return (date.fromisoformat(value) if len(value) == 10
            else datetime.fromtimestamp(_instant(value), UTC).date())


def _instant(value: str) -> float:
    return datetime.fromisoformat(value.replace("Z", "+00:00")).timestamp()


def _panel_bp(facts: PatientFacts) -> list[dict]:
    sources = {"ehr": "clinician", "device": "device", "patient": "patient_report"}
    observations = []
    for index, obs in enumerate(facts.observations):
        if obs.code not in SYSTOLIC | DIASTOLIC:
            continue
        component = "systolic" if obs.code in SYSTOLIC else "diastolic"
        source = sources.get(obs.source, "unknown")
        value = obs.value
        if value is None or not isfinite(value) or obs.unit not in ("mmHg", "mm[Hg]"):
            value = None
        observations.append({
            "id": f"panel:{facts.id}:{index}", "patientId": facts.id, "metric": "bp",
            "value": {component: value}, "unit": "mmHg", "observedAt": obs.date, "recordedAt": None,
            "source": source, "confirmationStatus": "confirmed" if source != "unknown" else "unconfirmed",
            "context": "Normalized panel; time of day and original record ID unavailable.",
        })
    return observations


def _has_data(observation: dict) -> bool:
    value = observation["value"]
    if isinstance(value, dict):
        return any(component is not None for component in value.values())
    return value is not None or (
        observation["metric"] in {"nutrition", "symptom", "lifestyle", "mood", "medication"}
        and bool(observation.get("context"))
    )


def active_appointments(appointments: list[dict], as_of: date) -> list[dict]:
    return sorted(
        (item for item in appointments if item["status"] in ACTIVE_VISITS
         and _day(item["endAt"]) >= as_of),
        key=lambda item: _instant(item["startAt"]),
    )


def summarize_visit(facts: PatientFacts, patient: dict, measures: dict, records: dict, as_of: date,
                    *, period: int = 30, appointment_id: str | None = None) -> dict:
    first_day = as_of - timedelta(days=period - 1)
    coach = max((item for item in records["coachingSessions"]
                 if item["patientId"] == facts.id and _day(item["updatedAt"]) <= as_of),
                key=lambda item: (item["source"] != "mock_seed", _instant(item["updatedAt"])),
                default=None)
    observations = _panel_bp(facts) + [
        item for item in records["observations"] if item["patientId"] == facts.id
        and not (coach and coach["source"] != "mock_seed"
                 and item.get("coaching") and item.get("integrationSource") == "mock_seed")
    ]
    observations = [
        item for item in observations if _day(item["observedAt"]) <= as_of
        and (not item.get("recordedAt") or _day(item["recordedAt"]) <= as_of)
    ]
    observations.sort(key=lambda item: (
        _instant(item["observedAt"] if len(item["observedAt"]) > 10 else item["observedAt"] + "T00:00:00Z"),
        item["id"],
    ), reverse=True)
    recent = [item for item in observations if _day(item["observedAt"]) >= first_day]
    outside = {}
    for item in observations:
        if (_day(item["observedAt"]) < first_day and _has_data(item)):
            outside.setdefault((item["metric"], item["source"]), item)
    appointments = [item for item in active_appointments(records["appointments"], as_of)
                    if item["patientId"] == facts.id]
    selected = next((item for item in appointments if item["id"] == appointment_id), None)
    if appointment_id is not None and selected is None:
        raise LookupError("Upcoming appointment not found for this patient")
    appointment = selected or (appointments[0] if appointments else None)
    matching = {item["metric"] for item in recent if _has_data(item)}
    return {
        "patientId": facts.id, "patient": {key: patient[key] for key in ("id", "name", "age", "sex")},
        "appointmentId": appointment["id"] if appointment else None, "appointment": appointment,
        "period": period, "metrics": recent,
        "missingData": [name for name in METRICS if name not in matching],
        "lastOutsideWindow": [
            {**item, "stale": (as_of - _day(item["observedAt"])).days >= STALE_DAYS}
            for item in outside.values()
        ],
        "citedObservationIds": [item["id"] for item in recent],
        "reviewPriorities": [
            {
                "id": item["measure"], "title": item["measure_title"], "status": item["status"],
                "reason": item["clinical_reason"], "sources": item["sources"],
                "programs": measures[item["measure"]]["programs"],
            }
            for item in patient["actions"] if item["status"] in ("gap", "unverifiable")
        ],
        "aiDraftSummary": coach["summary"] if coach else None,
        "coaching": coach,
        "clinicianReviewStatus": records["reviews"].get(appointment["id"] if appointment else facts.id,
                                                        "unreviewed"),
        "generatedAt": as_of.isoformat(),
    }
