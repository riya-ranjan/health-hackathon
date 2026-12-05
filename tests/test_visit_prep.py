import json
from datetime import date
from http.server import ThreadingHTTPServer
from threading import Thread
from urllib.error import HTTPError
from urllib.request import Request, urlopen

import pytest

from tandem.fhir import Obs, PatientFacts
from tandem.web.server import ClinicianApp, handler_for

AS_OF = date(2026, 12, 5)
PATIENT_ID = "sample-1"


@pytest.fixture
def web(tmp_path):
    patient = PatientFacts(
        PATIENT_ID, "Sample Patient", "1955-01-01", "female",
        conditions=[{"code": "59621000", "onset": "2020-01-01"}],
        encounters=[{"date": "2026-03-01", "class": "AMB", "type": "visit"}],
        observations=[
            Obs("8480-6", "2026-08-20", 151, "mmHg", "ehr"),
            Obs("8462-4", "2026-08-20", 96, "mmHg", "ehr"),
            Obs("8480-6", "2026-11-10", 149, "mmHg", "ehr"),
            Obs("8462-4", "2026-11-10", 95, "mmHg", "ehr"),
        ],
    )
    app = ClinicianApp([patient], AS_OF, tmp_path)
    with ThreadingHTTPServer(("127.0.0.1", 0), handler_for(app)) as server:
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()

        def request(path, document=None):
            body = json.dumps(document).encode() if document is not None else None
            req = Request(f"http://127.0.0.1:{server.server_port}{path}",
                          data=body, headers={"Content-Type": "application/json"})
            with urlopen(req, timeout=5) as result:
                assert result.headers["Access-Control-Allow-Origin"] == "*"
                return json.load(result)

        yield request, app, tmp_path
        server.shutdown()
        thread.join()


def visits_document():
    return {
        "schemaVersion": 1, "source": "tandem-ios-mock", "generatedAt": "2026-12-05T08:00:00Z",
        "providers": [{"id": "provider-1", "name": "Mock Clinician"}],
        "appointments": [{
            "id": "ios-visit", "patientId": PATIENT_ID, "providerId": "provider-1",
            "startAt": "2026-12-06T11:30:00Z", "endAt": "2026-12-06T12:00:00Z",
            "status": "scheduled", "timezone": "America/New_York", "visitType": "video",
            "questionnaireId": "q-1", "updatedAt": "2026-12-05T08:00:00Z",
        }],
        "questionnaires": [{
            "id": "q-1", "appointmentId": "ios-visit", "patientId": PATIENT_ID,
            "submittedAt": "2026-12-05T08:00:00Z", "chiefConcern": "Questions about home readings",
            "questionsForClinician": "Bring cuff?", "redFlags": ["Patient-reported concern"],
            "observationIds": ["ios-systolic", "ios-diastolic"],
        }],
        "observations": [
            {"id": "ios-" + component, "patientId": PATIENT_ID, "metric": "bp_" + component,
             "value": value, "unit": "mmHg", "observedAt": "2026-12-05T07:00:00Z",
             "recordedAt": "2026-12-05T08:00:00Z", "source": "patient_report",
             "confirmationStatus": "confirmed", "context": "pre_visit_questionnaire", "messageRef": "q-1"}
            for component, value in [("systolic", 143), ("diastolic", 89)]
        ],
    }


def coach_document():
    return {
        "patient_id": PATIENT_ID, "generated_at": "2026-12-05T19:30:00Z",
        "summary": "Draft: the patient reports a walk.", "goals": [
            {"category": "Walking", "target": "10 minutes", "progress": "Reported one walk"},
        ],
        "escalations": [{"recorded_at": "2026-12-05T08:00:00Z", "reason": "Discuss reported concern."}],
        "observations": [
            {"id": "ios-coach-activity", "recorded_at": "2026-12-05T07:00:00Z", "category": "exercise",
             "value": 18, "value2": None, "unit": "min", "text": "Walked round the park.",
             "flag": "escalate", "source": "ai_coach_mock"},
            {"id": "ios-coach-sleep", "recorded_at": "2026-11-10T07:00:00Z", "category": "sleep",
             "value": 6, "value2": None, "unit": "h", "text": "Slept about six hours.",
             "flag": "none", "source": "ai_coach_mock"},
        ],
    }


def test_visits_post_to_brief_and_review(web):
    request, app, _ = web
    assert request("/api/ingest/visits", visits_document()) == {"ok": True, "count": 2}
    brief_path = f"/api/brief/{PATIENT_ID}"
    brief = request(brief_path + "?appointmentId=ios-visit&period=7")
    assert brief["appointment"]["questionnaire"]["redFlags"] == ["Patient-reported concern"]
    assert brief["appointment"]["providerName"] == "Mock Clinician"
    reading = next(item for item in brief["metrics"] if item["id"] == "ios-systolic")
    assert reading["source"] == "patient_report"
    assert reading["value"] == {"systolic": 143, "diastolic": 89}
    assert reading["supportingObservationIds"] == ["ios-systolic", "ios-diastolic"]
    assert any(priority["id"] == "CBP" for priority in brief["reviewPriorities"])
    assert any(item["source"] == "clinician" for item in brief["lastOutsideWindow"])

    correction = visits_document()
    correction["observations"][0]["value"] = 140
    request("/api/ingest/visits", correction)
    recorded = next(item for item in request("/api/observations") if item["id"] == "ios-systolic")
    assert recorded["value"]["systolic"] == 140
    assert app.store.snapshot()["observationHistory"] == [reading]

    request(brief_path + "/review", {"appointmentId": "ios-visit", "reviewed": True})
    assert request(brief_path + "?appointmentId=ios-visit")["clinicianReviewStatus"] == "reviewed"

    correction["appointments"][0]["status"] = "cancelled"
    request("/api/ingest/visits", correction)
    assert all(item["id"] != "ios-visit" for item in request("/api/appointments?upcoming=1"))


def test_coach_post_to_brief_respects_window_and_provenance(web):
    request, _, _ = web
    assert request("/api/ingest/coach", coach_document()) == {"ok": True, "count": 3}
    brief_path = f"/api/brief/{PATIENT_ID}"
    short = request(brief_path + "?period=7")
    activity = next(item for item in short["metrics"] if item["id"] == "ios-coach-activity")
    assert (activity["metric"], activity["value"], activity["unit"]) == ("activity", 18, "min")
    assert activity["coaching"] and activity["confirmationStatus"] == "unconfirmed"
    assert activity["source"] == "patient_report"
    assert activity["flag"] == "escalate"
    assert "ios-coach-sleep" not in short["citedObservationIds"]
    long = request(brief_path + "?period=30")
    assert "ios-coach-sleep" in long["citedObservationIds"]
    assert long["aiDraftSummary"] == coach_document()["summary"]
    assert long["coaching"]["goals"] == coach_document()["goals"]


def test_imports_runtime_exports_after_startup_and_rejects_bad_sources(web):
    request, _, root = web
    export = root / "data/runtime/coach_observations.json"
    export.write_text(json.dumps(coach_document()))
    brief_path = f"/api/brief/{PATIENT_ID}"
    assert request(brief_path)["aiDraftSummary"] == coach_document()["summary"]

    document = coach_document()
    document["observations"][0]["source"] = "device"
    with pytest.raises(HTTPError) as error:
        request("/api/ingest/coach", document)
    assert error.value.code == 400
    assert request(brief_path)["coaching"]["source"] == "ai_coach_mock"
