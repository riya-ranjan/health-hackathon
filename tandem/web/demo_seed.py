"""Clearly marked synthetic appointment and coaching exports for the demo."""
from datetime import date, timedelta

from .integrations import adapt_coach, adapt_visits


def seed_records(patient_ids: list[str], as_of: date) -> dict:
    def at(days: int, hour: int = 12, minute: int = 0) -> str:
        return f"{as_of + timedelta(days=days)}T{hour:02}:{minute:02}:00Z"

    visits = {"schemaVersion": 1, "generatedAt": at(0), "source": "tandem-ios-mock",
              "providers": [{"id": "demo-clinician", "name": "Dr. Maya Chen",
                             "credentials": "MD", "specialty": "Primary care"}],
              "appointments": [], "questionnaires": [], "observations": []}
    results = {"coachingSessions": [], "observations": []}
    for index, patient_id in enumerate(patient_ids):
        visit_id = f"demo-visit:{patient_id}"
        questionnaire_id = f"demo-questionnaire:{patient_id}"
        visits["appointments"].append({
            "id": visit_id, "patientId": patient_id, "providerId": "demo-clinician",
            "startAt": at(index + 1, 15), "endAt": at(index + 1, 15, 30),
            "timezone": "America/New_York", "status": "scheduled", "visitType": "video",
            "questionnaireId": questionnaire_id if index == 0 else None, "updatedAt": at(0),
        })
        if index == 0:
            visits["questionnaires"].append({
                "id": questionnaire_id, "appointmentId": visit_id, "patientId": patient_id,
                "submittedAt": at(-1), "chiefConcern": "Discuss readings and my evening routine.",
                "questionsForClinician": "Can we review how I record my home blood pressure?",
                "redFlags": ["Brief lightheadedness reported when standing."],
                "observationIds": [f"{questionnaire_id}:bp_systolic", f"{questionnaire_id}:bp_diastolic"],
            })
            for metric, value in (("bp_systolic", 138), ("bp_diastolic", 88)):
                visits["observations"].append({
                    "id": f"{questionnaire_id}:{metric}", "patientId": patient_id, "metric": metric,
                    "value": value, "unit": "mmHg", "observedAt": at(-1), "recordedAt": at(-1),
                    "source": "patient_report", "confirmationStatus": "confirmed",
                    "context": "pre_visit_questionnaire", "messageRef": questionnaire_id,
                })
        if index >= 2:
            continue
        coach_rows = [
            ("exercise", 10, "min", -16, "Walked 10 minutes after breakfast.", "none"),
            ("exercise", 18, "min", -5, "Took an 18-minute walk after lunch.", "none"),
            ("exercise", 22, "min", -2, "Walked 22 minutes with a neighbor.", "none"),
            ("medication_adherence", None, None, -5, "Missed my evening dose while traveling.", "none"),
            ("medication_adherence", None, None, -1, "Took my evening dose as planned.", "none"),
            ("sleep", 6, "h", -3, "Slept about six hours.", "none"),
            ("nutrition", None, None, -3, "Cooked at home instead of ordering takeout.", "none"),
            ("other", None, None, -2, "Put the cuff next to my breakfast dishes.", "none"),
            ("symptom", None, None, -1, "Felt briefly lightheaded when I stood up.", "watch"),
        ]
        coach = adapt_coach({
            "patient_id": patient_id, "generated_at": at(0),
            "summary": "The patient reports longer walks and a return to their usual evening routine after traveling. Ask about the dose they missed and the lightheadedness they reported.",
            "observations": [
                {"id": f"demo-coach:{patient_id}:{i}", "recorded_at": at(day), "category": category,
                 "value": value, "value2": None, "unit": unit, "text": context, "flag": flag,
                 "source": "ai_coach_mock", "confirmation_status": "confirmed"}
                for i, (category, value, unit, day, context, flag) in enumerate(coach_rows)
            ],
            "goals": [{"category": "Walking", "target": "Walk 20 minutes on 3 days each week",
                       "progress": "Reported 2 walks in the last week"}],
            "escalations": [],
        }, mock_seed=True)
        for key, items in coach.items():
            results[key].extend(items)
        for day, systolic, diastolic in [(-13, 146, 92), (-8, 141, 89), (-4, 137, 88), (-1, 140, 89)]:
            results["observations"].append({
                "id": f"demo-device:{patient_id}:{day}", "patientId": patient_id, "metric": "bp",
                "value": {"systolic": systolic, "diastolic": diastolic}, "unit": "mmHg",
                "observedAt": at(day), "recordedAt": at(day, 12, 1), "source": "device",
                "confirmationStatus": "confirmed", "integrationSource": "mock_seed",
                "context": "Synthetic home cuff reading; no device connected.",
            })
    normalized = adapt_visits(visits, mock_seed=True)
    results["appointments"] = normalized["appointments"]
    results["observations"].extend(normalized["observations"])
    return results
