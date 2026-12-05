"""FHIR R4 bundle -> PatientFacts: the compact, measure-ready view of one patient.

Deliberately narrow. We keep only what the measure specs reference, which keeps
the panel small enough to hold in memory and to send to a phone.

Nothing here interprets clinical meaning; it only reshapes. All measure logic
lives in tandem/measures/.
"""
from __future__ import annotations

import json
from dataclasses import dataclass, field
from datetime import date, datetime
from pathlib import Path
from typing import Any, Iterable

# Observation codes we retain (LOINC). Everything else is dropped.
KEEP_OBS = {
    "8480-6", "8462-4", "85354-9",          # BP systolic / diastolic / panel
    "4548-4", "17856-6", "4549-2",          # HbA1c
    "33914-3", "48642-3", "48643-1", "62238-1", "98979-8", "77147-7", "50044-7",  # eGFR variants
    "9318-7", "14959-1", "32294-1", "13705-9", "14958-3", "30000-4",  # urine albumin / uACR
    "2160-0", "38483-4",                     # serum creatinine
    "2089-1", "13457-7", "18262-6",          # LDL
    "29463-7", "8302-2", "39156-5",          # weight, height, BMI
    "72514-3",                               # pain score (context only)
}

SYSTOLIC = {"8480-6"}
DIASTOLIC = {"8462-4"}
HBA1C = {"4548-4", "17856-6", "4549-2"}
EGFR = {"33914-3", "48642-3", "48643-1", "62238-1", "98979-8", "77147-7", "50044-7"}
UACR = {"9318-7", "14959-1", "32294-1", "13705-9", "14958-3", "30000-4"}
LDL = {"2089-1", "13457-7", "18262-6"}
BMI = {"39156-5"}


@dataclass
class Obs:
    code: str
    date: str          # ISO date (day precision)
    value: float | None
    unit: str = ""
    source: str = "ehr"   # "ehr" | "patient" | "device"

    def as_tuple(self):
        return (self.code, self.date, self.value, self.unit, self.source)


@dataclass
class PatientFacts:
    """Everything the measure engine may look at for one patient."""

    id: str
    name: str
    birth_date: str
    sex: str
    deceased: bool = False
    conditions: list[dict] = field(default_factory=list)   # {code, system, display, onset}
    observations: list[Obs] = field(default_factory=list)
    procedures: list[dict] = field(default_factory=list)   # {code, system, display, date}
    medications: list[dict] = field(default_factory=list)  # {code, display, date, status}
    encounters: list[dict] = field(default_factory=list)   # {date, class, type}
    allergies: list[dict] = field(default_factory=list)    # {code, display, category, criticality}

    # ---- helpers used by measure specs (no clinical judgement, just selection) ----

    def age_on(self, as_of: date) -> int:
        b = _parse_date(self.birth_date)
        return as_of.year - b.year - ((as_of.month, as_of.day) < (b.month, b.day))

    def condition_codes(self) -> set[str]:
        return {c["code"] for c in self.conditions}

    def has_condition(self, codes: Iterable[str]) -> bool:
        return bool(self.condition_codes() & set(codes))

    def condition_onsets(self, codes: Iterable[str]) -> list[str]:
        codes = set(codes)
        return sorted(c["onset"] for c in self.conditions if c["code"] in codes and c.get("onset"))

    def obs_in(self, codes: Iterable[str], start: date, end: date,
               sources: Iterable[str] | None = None) -> list[Obs]:
        codes, allowed = set(codes), set(sources) if sources else None
        out = [o for o in self.observations
               if o.code in codes and o.value is not None
               and start <= _parse_date(o.date) <= end
               and (allowed is None or o.source in allowed)]
        return sorted(out, key=lambda o: o.date)

    def latest_obs(self, codes, start, end, sources=None) -> Obs | None:
        got = self.obs_in(codes, start, end, sources)
        return got[-1] if got else None

    def procedures_in(self, codes: Iterable[str], start: date, end: date) -> list[dict]:
        codes = set(codes)
        return [p for p in self.procedures
                if p["code"] in codes and p.get("date") and start <= _parse_date(p["date"]) <= end]

    def medications_in(self, codes: Iterable[str], start: date, end: date) -> list[dict]:
        codes = set(codes)
        return [m for m in self.medications
                if m["code"] in codes and m.get("date") and start <= _parse_date(m["date"]) <= end]

    def encounters_in(self, start: date, end: date) -> list[dict]:
        return [e for e in self.encounters if e.get("date") and start <= _parse_date(e["date"]) <= end]

    # ---- serialization ----

    def to_dict(self) -> dict:
        d = {k: v for k, v in self.__dict__.items() if k != "observations"}
        d["observations"] = [o.as_tuple() for o in self.observations]
        return d

    @classmethod
    def from_dict(cls, d: dict) -> "PatientFacts":
        d = dict(d)
        d["observations"] = [Obs(*o) for o in d.get("observations", [])]
        return cls(**d)


def _parse_date(s: str) -> date:
    return datetime.fromisoformat(str(s).replace("Z", "+00:00")).date()


def _day(s: str | None) -> str | None:
    return str(s)[:10] if s else None


def _codings(cc: dict | None) -> list[dict]:
    return (cc or {}).get("coding") or []


def _first_code(cc: dict | None) -> tuple[str | None, str, str]:
    for c in _codings(cc):
        if c.get("code"):
            return c["code"], c.get("system", ""), c.get("display", "")
    return None, "", ""


def _numeric(r: dict) -> tuple[float | None, str]:
    vq = r.get("valueQuantity")
    if vq and vq.get("value") is not None:
        return float(vq["value"]), vq.get("unit", "")
    return None, ""


def normalize_bundle(bundle: dict) -> PatientFacts | None:
    """One Synthea/FHIR patient bundle -> PatientFacts."""
    facts: PatientFacts | None = None
    pending: list[tuple[str, Any]] = []

    for entry in bundle.get("entry", []):
        r = entry.get("resource") or {}
        t = r.get("resourceType")

        if t == "Patient":
            names = r.get("name") or [{}]
            given = " ".join(names[0].get("given") or [])
            family = names[0].get("family") or ""
            facts = PatientFacts(
                id=r.get("id", ""),
                name=_strip_digits(f"{given} {family}".strip()),
                birth_date=r.get("birthDate", ""),
                sex=r.get("gender", "unknown"),
                deceased="deceasedDateTime" in r,
            )
        elif t == "Condition":
            code, system, display = _first_code(r.get("code"))
            if code:
                pending.append(("conditions", {
                    "code": code, "system": system, "display": display,
                    "onset": _day(r.get("onsetDateTime") or r.get("recordedDate")),
                }))
        elif t == "Observation":
            when = _day(r.get("effectiveDateTime") or r.get("issued"))
            if not when:
                continue
            code, _, _ = _first_code(r.get("code"))
            if code in KEEP_OBS:
                v, u = _numeric(r)
                if v is not None:
                    pending.append(("observations", Obs(code, when, v, u, "ehr")))
            for comp in r.get("component") or []:
                ccode, _, _ = _first_code(comp.get("code"))
                if ccode in KEEP_OBS:
                    v, u = _numeric(comp)
                    if v is not None:
                        pending.append(("observations", Obs(ccode, when, v, u, "ehr")))
        elif t == "Procedure":
            code, system, display = _first_code(r.get("code"))
            when = _day(r.get("performedDateTime") or (r.get("performedPeriod") or {}).get("start"))
            if code and when:
                pending.append(("procedures", {"code": code, "system": system,
                                               "display": display, "date": when}))
        elif t == "MedicationRequest":
            code, _, display = _first_code(r.get("medicationCodeableConcept"))
            when = _day(r.get("authoredOn"))
            if code and when:
                pending.append(("medications", {"code": code, "display": display,
                                                "date": when, "status": r.get("status", "")}))
        elif t == "AllergyIntolerance":
            # Carried so a recommendation can avoid a drug class the patient
            # reacts to. Category separates a drug allergy from pollen.
            code, _, display = _first_code(r.get("code"))
            if code:
                pending.append(("allergies", {
                    "code": code, "display": display,
                    "category": ",".join(r.get("category") or []),
                    "criticality": r.get("criticality", ""),
                }))
        elif t == "Encounter":
            when = _day((r.get("period") or {}).get("start"))
            if when:
                _, _, etype = _first_code((r.get("type") or [{}])[0])
                pending.append(("encounters", {"date": when,
                                               "class": (r.get("class") or {}).get("code", ""),
                                               "type": etype}))

    if facts is None:
        return None
    for attr, item in pending:
        getattr(facts, attr).append(item)
    facts.observations.sort(key=lambda o: o.date)
    return facts


def _strip_digits(s: str) -> str:
    """Synthea appends digits to names (e.g. 'Abby752 Muller251')."""
    return " ".join("".join(ch for ch in part if not ch.isdigit()) for part in s.split()).strip()


def load_panel_from_bundles(directory: str | Path, limit: int | None = None) -> list[PatientFacts]:
    out = []
    for path in sorted(Path(directory).glob("*.json")):
        if limit and len(out) >= limit:
            break
        try:
            facts = normalize_bundle(json.loads(path.read_text()))
        except (json.JSONDecodeError, KeyError, ValueError):
            continue
        if facts and facts.birth_date:
            out.append(facts)
    return out


def save_panel(panel: list[PatientFacts], path: str | Path) -> Path:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps([p.to_dict() for p in panel], separators=(",", ":")))
    return path


def load_panel(path: str | Path) -> list[PatientFacts]:
    return [PatientFacts.from_dict(d) for d in json.loads(Path(path).read_text())]
