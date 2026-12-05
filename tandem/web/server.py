"""Localhost server for Tandem's clinician prototype; synthetic data only."""
from __future__ import annotations

import json
import logging
import re
from datetime import date
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from mimetypes import guess_type
from pathlib import Path
from threading import Lock
from urllib.parse import parse_qs, unquote, urlsplit

from ..agent.coach import OpenAIModelBackend, run_coach
from ..api.payload import build_payload
from ..fhir import PatientFacts, load_panel
from ..visit_prep import active_appointments, summarize_visit
from .demo_seed import seed_records
from .integrations import adapt_coach, adapt_visits
from . import voice
from .store import DemoStore

HOST, PORT = "127.0.0.1", 8765
STATIC = Path(__file__).with_name("static")
PAGE_ROUTES = {
    r"/": "clinician.html",
    r"/clinician/?": "clinician.html",
    r"/clinician/patients/[^/]+/prep/?": "clinician.html",
    r"/provider/?": "provider/index.html",
    r"/provider/patients/[^/]+/?": "provider/index.html",
}
GET_ROUTES = {
    r"/api/patients": "_patients",
    r"/api/appointments": "_appointments",
    r"/api/observations": "_observations",
    r"/api/brief/([^/]+)": "_brief",
    r"/api/panel": "_panel",
    r"/api/voice/status": "_voice_status",
}
INGEST_ROUTES = {
    "/api/ingest/visits": adapt_visits,
    "/api/ingest/coach": adapt_coach,
}


class ClinicianApp:
    def __init__(self, panel: list[PatientFacts], as_of: date, root: Path):
        self.as_of = as_of
        self.coach_backend = OpenAIModelBackend.from_env()
        self.panels = {facts.id: facts for facts in panel}
        self.payload = build_payload(panel, as_of)
        demo_ids = [item["patient_id"] for item in self.payload["worklist"][:3]]
        demo_ids.extend(facts.id for facts in panel if not facts.deceased and facts.id not in demo_ids)
        self.store = DemoStore(root / "data/runtime/store.json", seed_records(demo_ids[:3], as_of))
        self.imports = (
            (root / "ios/Tandem/Visits/visits-sample.json", adapt_visits, False),
            (root / "ios/Tandem/Coach/coach-observations-sample.json", adapt_coach, False),
            (root / "data/runtime/visits.json", adapt_visits, True),
            (root / "data/runtime/coach_observations.json", adapt_coach, True),
        )
        self.seen_imports: dict[Path, int] = {}
        self.import_lock = Lock()
        self.refresh()

    def coach_turn(self, document: dict) -> dict:
        if not isinstance(document, dict) or document.get("patient_id") not in self.panels:
            raise LookupError("Synthetic patient not found")
        turns = document.get("messages")
        if not isinstance(turns, list) or not 1 <= len(turns) <= 6 or any(
            not isinstance(turn, dict) or turn.get("role") not in ("user", "assistant")
            or not isinstance(turn.get("content"), str) or not 0 < len(turn["content"]) <= 1000
            for turn in turns
        ) or turns[-1]["role"] != "user":
            raise ValueError("Expected up to six short coach messages ending with a patient message")
        goal = document.get("movement_minutes_per_day")
        if type(goal) is not int or not 1 <= goal <= 1440:
            goal = None
        return run_coach(self.coach_backend, [{"role": t["role"], "content": t["content"]} for t in turns], goal)

    def ingest(self, adapter, document: dict, *, overwrite: bool = True) -> int:
        if not isinstance(document, dict):
            raise ValueError("Expected a JSON document")
        normalized = adapter(document)
        for items in normalized.values():
            if any(item["patientId"] not in self.panels for item in items):
                raise ValueError("Patient ID is not in this synthetic panel")
        return self.store.upsert(normalized, overwrite=overwrite)

    def refresh(self) -> None:
        with self.import_lock:
            for path, adapter, overwrite in self.imports:
                try:
                    modified = path.stat().st_mtime_ns
                    if self.seen_imports.get(path) != modified:
                        self.seen_imports[path] = modified
                        self.ingest(adapter, json.loads(path.read_text()), overwrite=overwrite)
                except FileNotFoundError:
                    self.seen_imports.pop(path, None)
                except (KeyError, TypeError, ValueError):
                    logging.warning("Could not import %s: invalid synthetic export", path)

    def brief(self, patient_id: str, period: int, appointment_id: str | None) -> dict:
        if period not in (7, 30, 90):
            raise ValueError("Period must be 7, 30 or 90")
        if patient_id not in self.panels:
            raise LookupError("Patient not found")
        return summarize_visit(
            self.panels[patient_id], self.payload["patients"][patient_id], self.payload["measures"],
            self.store.snapshot(), self.as_of, period=period, appointment_id=appointment_id,
        )


def handler_for(app: ClinicianApp):
    class Handler(BaseHTTPRequestHandler):
        def _send(self, code: int, content: bytes, mime: str) -> None:
            self.send_response(code)
            self.send_header("Content-Type", mime)
            self.send_header("Content-Length", str(len(content)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("Access-Control-Allow-Origin", "*")
            self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
            self.send_header("Access-Control-Allow-Headers", "Content-Type")
            self.end_headers()
            if content:
                self.wfile.write(content)

        def _json(self, content: dict | list, code: int = HTTPStatus.OK) -> None:
            self._send(code, json.dumps(content, allow_nan=False).encode(), "application/json")

        def _file(self, filename: str) -> None:
            path = (STATIC / filename).resolve()
            if not path.is_relative_to(STATIC) or not path.is_file():
                raise LookupError("Page not found")
            mime = guess_type(path)[0] or "application/octet-stream"
            if mime.startswith("text/") or mime.endswith("javascript"):
                mime += "; charset=utf-8"
            self._send(HTTPStatus.OK, path.read_bytes(), mime)

        def _patients(self, params: dict) -> list[dict]:
            return [{key: patient[key] for key in ("id", "name", "age")}
                    for patient in app.payload["patients"].values()]

        def _appointments(self, params: dict) -> list[dict]:
            patient_id = params.get("patientId", [None])[0]
            records = app.store.snapshot()
            appointments = records["appointments"]
            if params.get("upcoming") == ["1"]:
                appointments = active_appointments(appointments, app.as_of)
            return [
                {**item, "clinicianReviewStatus": records["reviews"].get(item["id"], "unreviewed")}
                for item in appointments
                if item["patientId"] in app.panels and (not patient_id or item["patientId"] == patient_id)
            ]

        def _observations(self, params: dict) -> list[dict]:
            patient_id = params.get("patientId", [None])[0]
            return [item for item in app.store.snapshot()["observations"]
                    if not patient_id or item["patientId"] == patient_id]

        def _brief(self, params: dict, patient_id: str) -> dict:
            return app.brief(patient_id, int(params.get("period", ["30"])[0]),
                             params.get("appointmentId", [None])[0])

        def _panel(self, params: dict) -> dict:
            return app.payload

        def _voice_status(self, params: dict) -> dict:
            return {"available": voice.configured(), "provider": "elevenlabs",
                    "voiceId": voice.default_voice(), "model": voice.default_model()}

        def do_OPTIONS(self) -> None:
            self._send(HTTPStatus.NO_CONTENT, b"", "text/plain")

        def do_GET(self) -> None:
            parsed = urlsplit(self.path)
            path = unquote(parsed.path)
            try:
                if path.startswith("/static/"):
                    return self._file(path.removeprefix("/static/"))
                for pattern, filename in PAGE_ROUTES.items():
                    if re.fullmatch(pattern, path):
                        return self._file(filename)
                app.refresh()
                for pattern, method in GET_ROUTES.items():
                    if match := re.fullmatch(pattern, path):
                        return self._json(getattr(self, method)(parse_qs(parsed.query), *match.groups()))
                raise LookupError("Route not found")
            except (TypeError, ValueError) as error:
                self._json({"error": str(error)}, HTTPStatus.BAD_REQUEST)
            except LookupError as error:
                self._json({"error": str(error)}, HTTPStatus.NOT_FOUND)

        def _speak(self) -> None:
            """Synthesise one assistant-authored line and return mp3 bytes.

            Only the coach's own words are accepted. The client cannot override
            that: `assistantAuthored` must be true and is checked here as well
            as in the voice module.
            """
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= 8_000:
                raise ValueError("Expected a small JSON body")
            document = json.loads(self.rfile.read(length))
            if not isinstance(document, dict):
                raise ValueError("Expected a JSON object")
            try:
                audio = voice.speak(document.get("text", ""),
                                    assistant_authored=document.get("assistantAuthored") is True,
                                    voice_id=document.get("voiceId"))
            except voice.VoiceUnavailable as unavailable:
                return self._json({"error": str(unavailable), "fallback": "on_device"},
                                  HTTPStatus.SERVICE_UNAVAILABLE)
            self._send(HTTPStatus.OK, audio, "audio/mpeg")

        def _transcribe(self) -> None:
            """Accept raw audio bytes and return the recognised text."""
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= voice.MAX_AUDIO_BYTES:
                raise ValueError("Expected an audio body under 8 MB")
            audio = self.rfile.read(length)
            try:
                text = voice.transcribe(audio)
            except voice.VoiceUnavailable as unavailable:
                return self._json({"error": str(unavailable)}, HTTPStatus.SERVICE_UNAVAILABLE)
            self._json({"text": text})

        def do_POST(self) -> None:
            path = urlsplit(self.path).path
            if path == "/api/voice/transcribe":
                try:
                    return self._transcribe()
                except (TypeError, ValueError) as error:
                    return self._json({"error": str(error)}, HTTPStatus.BAD_REQUEST)
            if path == "/api/voice/speak":
                try:
                    return self._speak()
                except (TypeError, ValueError) as error:
                    return self._json({"error": str(error)}, HTTPStatus.BAD_REQUEST)
            coach = path == "/api/coach/agent"
            review = re.fullmatch(r"/api/brief/([^/]+)/review", path)
            if path not in INGEST_ROUTES and not review and not coach:
                return self._json({"error": "Route not found"}, HTTPStatus.NOT_FOUND)
            if coach and (self.headers.get("X-Tandem-Demo") != "coach" or self.headers.get("Origin")):
                return self._json({"error": "Native synthetic demo only"}, HTTPStatus.FORBIDDEN)
            try:
                length = int(self.headers.get("Content-Length", "0"))
                if not 0 < length <= (50_000 if coach else 2_000_000):
                    raise ValueError("Expected a JSON body under 2 MB")
                document = json.loads(self.rfile.read(length))
                if coach:
                    return self._json(app.coach_turn(document))
                if review:
                    if not isinstance(document, dict) or type(document.get("reviewed")) is not bool:
                        raise ValueError("reviewed must be a boolean")
                    patient_id = unquote(review[1])
                    brief = app.brief(patient_id, 30, document.get("appointmentId"))
                    status = app.store.review(brief["appointmentId"] or patient_id, document["reviewed"])
                    return self._json({"ok": True, "clinicianReviewStatus": status})
                count = app.ingest(INGEST_ROUTES[path], document)
                return self._json({"ok": True, "count": count})
            except (KeyError, TypeError, ValueError, AttributeError) as error:
                self._json({"error": f"Invalid synthetic export: {error}"}, HTTPStatus.BAD_REQUEST)
            except LookupError as error:
                self._json({"error": str(error)}, HTTPStatus.NOT_FOUND)

    return Handler


def serve(panel_path: str, as_of: date) -> None:
    app = ClinicianApp(load_panel(panel_path), as_of, Path.cwd())
    with ThreadingHTTPServer((HOST, PORT), handler_for(app)) as server:
        print(f"Tandem clinician demo: http://{HOST}:{PORT}/clinician (synthetic only)", flush=True)
        server.serve_forever()
