"""Adapt the two iOS mock exports into clinician-facing records."""
from __future__ import annotations

from collections import defaultdict
from datetime import datetime
from math import isfinite
from zoneinfo import ZoneInfo


def timestamp(value: str) -> datetime:
    if not isinstance(value, str):
        raise ValueError("Timestamp must be a string")
    parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    if parsed.utcoffset() is None:
        raise ValueError("Timestamps must include a UTC offset")
    return parsed


def required(record: dict, key: str) -> str:
    value = record[key]
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{key} must be a nonempty string")
    return value


def records(document: dict, key: str, *, optional: bool = False) -> list[dict]:
    items = document.get(key, []) if optional else document[key]
    if not isinstance(items, list) or any(not isinstance(item, dict) for item in items):
        raise ValueError(f"{key} must be an array of objects")
    return items


def numeric(value) -> bool:
    return type(value) in (int, float) and isfinite(value)


def adapt_visits(document: dict, *, mock_seed: bool = False) -> dict:
    if document["schemaVersion"] != 1 or document["source"] != "tandem-ios-mock":
        raise ValueError("Expected the version 1 Tandem iOS visits export")
    timestamp(document["generatedAt"])
    providers = {required(item, "id"): required(item, "name") for item in records(document, "providers")}
    questionnaires = {required(item, "id"): item for item in records(document, "questionnaires")}
    for item in questionnaires.values():
        timestamp(item["submittedAt"])
        flags = item["redFlags"]
        refs = item["observationIds"]
        if (not isinstance(flags, list) or any(not isinstance(flag, str) for flag in flags)
                or not isinstance(refs, list) or any(not isinstance(ref, str) for ref in refs)):
            raise ValueError("Questionnaire redFlags and observationIds must be arrays of strings")
    appointments, observations = [], []
    for item in records(document, "appointments"):
        for field in ("id", "patientId", "providerId", "timezone", "visitType"):
            required(item, field)
        if item["status"] not in ("scheduled", "rescheduled", "cancelled", "completed"):
            raise ValueError("Unsupported appointment status")
        if timestamp(item["startAt"]) >= timestamp(item["endAt"]):
            raise ValueError("The appointment must end after it starts")
        if item.get("updatedAt"):
            timestamp(item["updatedAt"])
        ZoneInfo(item["timezone"])
        questionnaire = questionnaires.get(item.get("questionnaireId"))
        if questionnaire and (questionnaire["patientId"] != item["patientId"]
                              or questionnaire["appointmentId"] != item["id"]):
            raise ValueError("Questionnaire does not belong to the appointment")
        appointments.append({
            **item, "providerName": providers[item["providerId"]],
            "questionnaire": questionnaire, "source": "mock_seed" if mock_seed else document["source"],
        })
    bp = defaultdict(dict)
    for item in records(document, "observations"):
        for field in ("id", "patientId", "metric"):
            required(item, field)
        if item["source"] != "patient_report" or item["confirmationStatus"] != "confirmed":
            raise ValueError("Questionnaire observations must be confirmed patient reports")
        timestamp(item["observedAt"])
        timestamp(item["recordedAt"])
        metric = item["metric"]
        if metric in ("bp_systolic", "bp_diastolic"):
            if item["unit"] != "mmHg" or not numeric(item["value"]):
                raise ValueError("Expected a numeric questionnaire BP component in mmHg")
            # Only pair observations from the same patient, timestamp and questionnaire.
            pair = bp[item["patientId"], timestamp(item["observedAt"]), item.get("messageRef")]
            if metric in pair:
                raise ValueError("Ambiguous duplicate BP component in questionnaire")
            pair[metric] = item
        elif metric in ("med_adherence", "symptom"):
            observations.append({**item, "metric": "medication" if metric == "med_adherence" else "symptom"})
        else:
            raise ValueError("Unsupported questionnaire metric")
    for pair in bp.values():
        first = pair.get("bp_systolic") or pair["bp_diastolic"]
        observations.append({
            **first, "metric": "bp",
            "value": {metric[3:]: item["value"] for metric, item in pair.items()},
            "supportingObservationIds": [item["id"] for item in pair.values()],
            "recordedAt": max((item["recordedAt"] for item in pair.values()), key=timestamp),
        })
    if mock_seed:
        observations = [{**item, "integrationSource": "mock_seed"} for item in observations]
    return {"appointments": appointments, "observations": observations}


COACH_METRICS = {
    "blood_pressure": "bp", "medication_adherence": "medication",
    "exercise": "activity", "nutrition": "nutrition", "sleep": "sleep",
    "symptom": "symptom", "mood": "mood", "other": "lifestyle",
}
COACH_SOURCES = ("ai_coach_mock", "ai_coach_openai")


def adapt_coach(document: dict, *, mock_seed: bool = False) -> dict:
    patient_id = required(document, "patient_id")
    generated = document["generated_at"]
    timestamp(generated)
    integration_source = "mock_seed" if mock_seed else "ai_coach_mock"
    observations = []
    summary = document.get("summary")
    if summary is not None and not isinstance(summary, str):
        raise ValueError("Coaching summary must be text")
    goals = []
    for goal in records(document, "goals", optional=True):
        required(goal, "category")
        target = goal.get("target")
        if target is not None and not numeric(target) and not isinstance(target, str):
            raise ValueError("Coaching goal target must be a number, text or null")
        goals.append({**goal, "target": (target.strip() or None) if isinstance(target, str) else target})
    escalations = records(document, "escalations", optional=True)
    for escalation in escalations:
        timestamp(escalation["recorded_at"])
        required(escalation, "reason")
        if escalation.get("source", "ai_coach_mock") not in (*COACH_SOURCES, "patient_report"):
            raise ValueError("Unsupported coaching escalation source")
    for item in records(document, "observations"):
        if item["source"] not in COACH_SOURCES or item["flag"] not in ("none", "watch", "escalate"):
            raise ValueError("Unsupported coaching source or flag")
        metric = COACH_METRICS[item["category"]]
        recorded = item["recorded_at"]
        timestamp(recorded)
        value = item.get("value")
        text = item.get("text")
        unit = item.get("unit")
        medication_status = metric == "medication" and value in ("taken", "missed", "unknown")
        if ((value is not None and not numeric(value) and not medication_status)
                or (text is not None and not isinstance(text, str))
                or (unit is not None and not isinstance(unit, str))):
            raise ValueError("Invalid coaching observation value, unit or text")
        if metric == "bp":
            diastolic = item.get("value2")
            if diastolic is not None and not numeric(diastolic):
                raise ValueError("Diastolic BP must be numeric or null")
            if (value is not None or diastolic is not None) and unit != "mmHg":
                raise ValueError("Coaching BP values must be in mmHg")
            value = {"systolic": value, "diastolic": diastolic}
        observations.append({
            "id": required(item, "id"), "patientId": patient_id, "metric": metric, "value": value,
            "unit": unit, "observedAt": item.get("observed_at") or recorded,
            "recordedAt": recorded, "source": "patient_report",
            "confirmationStatus": "confirmed" if item.get("confirmation_status") == "confirmed"
            else "unconfirmed",
            "context": text, "integrationSource": integration_source if mock_seed else item["source"],
            "coaching": True, "flag": item["flag"], "messageRef": item.get("message_ref"),
        })
        timestamp(observations[-1]["observedAt"])
    return {
        "observations": observations,
        "coachingSessions": [{
            "id": f"{integration_source}:coach:{patient_id}", "patientId": patient_id,
            "updatedAt": generated, "summary": summary,
            "linkedObservationIds": [item["id"] for item in observations],
            "goals": goals, "escalations": escalations,
            "source": integration_source,
            "coachSources": sorted({item["integrationSource"] for item in observations}),
        }],
    }
