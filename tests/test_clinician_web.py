import json
from datetime import date
from http.server import ThreadingHTTPServer
from threading import Thread
from urllib.request import urlopen

from tandem.fhir import Obs, PatientFacts
from tandem.web.server import ClinicianApp, handler_for


def test_clinician_panel_serves_payload_and_provider_pages(tmp_path):
    patient = PatientFacts(
        "demo-id", "Demo Patient", "1955-01-01", "female",
        conditions=[{"code": "59621000", "onset": "2020-01-01"}],
        observations=[Obs("8480-6", "2026-11-10", 119, "mmHg", "ehr"),
                      Obs("8462-4", "2026-11-10", 102, "mmHg", "ehr")],
        encounters=[{"date": "2026-11-10", "class": "AMB", "type": "visit"}],
    )
    app = ClinicianApp([patient], date(2026, 12, 5), tmp_path)
    with ThreadingHTTPServer(("127.0.0.1", 0), handler_for(app)) as server:
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        base = f"http://127.0.0.1:{server.server_port}"
        try:
            with urlopen(base + "/api/panel", timeout=5) as response:
                assert response.headers.get_content_type() == "application/json"
                panel = json.load(response)
                patient = panel["patients"]["demo-id"]
                cbp = next(result for result in patient["measures"] if result["measure_id"] == "CBP")
                thresholds = panel["measures"]["CBP"]["params"]
                assert cbp["status"] == "gap"
                assert (thresholds["systolic_max"], thresholds["diastolic_max"]) == (140, 90)
                assert (cbp["detail"]["systolic"], cbp["detail"]["diastolic"]) == (119, 102)
                assert cbp["detail"]["distance_to_target"] == -11
                assert any(action["fulfillment"] for action in patient["actions"])
            for route in ("/provider", "/provider/patients/demo-id"):
                with urlopen(base + route, timeout=5) as response:
                    assert b"/static/provider/provider.js" in response.read()
            for route in ("/", "/provider", "/provider/patients/demo-id", "/clinician",
                          "/clinician/patients/demo-id/prep"):
                with urlopen(base + route, timeout=5) as response:
                    page = response.read()
                    assert b"/static/ehr.css" in page
                    assert b"data-ehr-sidebar" in page
                    assert b"data-ehr-demo" in page
            with urlopen(base + "/static/provider/provider.js", timeout=5) as response:
                assert b"./panel-data.js" in response.read()
            with urlopen(base + "/static/provider/panel-data.js", timeout=5) as response:
                assert b"/api/panel" in response.read()
            for subset in ("latin", "latin-ext"):
                with urlopen(base + f"/static/fonts/ibm-plex-sans-{subset}.woff2", timeout=5) as response:
                    assert response.headers.get_content_type() == "font/woff2"
                    assert response.read(4) == b"wOF2"
        finally:
            server.shutdown()
            thread.join()
