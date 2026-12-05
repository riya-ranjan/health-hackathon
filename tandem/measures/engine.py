"""The measure engine: deterministic, cited, no model involved.

Each quality measure is a cited JSON spec (specs/*.json) holding its parameters
(ages, thresholds, value sets, lookback windows, official IDs, source URLs) plus
a Python evaluator registered under the same id. Parameters live in data so the
clinical content is auditable and editable without touching logic; the evaluator
holds only the shape of the rule.

Every patient lands in exactly one state per measure:

  NOT_ELIGIBLE  not in the denominator (age, no qualifying diagnosis, no visit)
  EXCLUDED      in the denominator population but excluded (ESRD, hospice, ...)
  MET           numerator satisfied — nothing to do
  GAP           in the denominator, numerator not satisfied — actionable
  UNVERIFIABLE  we cannot tell from available data; never reported as MET or GAP

UNVERIFIABLE exists because silently treating missing data as a closed gap is the
failure mode that would make this product dangerous and useless at once.
"""
from __future__ import annotations

import json
from dataclasses import dataclass, field
from datetime import date
from pathlib import Path
from typing import Callable

from ..fhir import PatientFacts

NOT_ELIGIBLE = "not_eligible"
EXCLUDED = "excluded"
MET = "met"
GAP = "gap"
UNVERIFIABLE = "unverifiable"


@dataclass
class MeasureSpec:
    """Parameters for one measure. Loaded from JSON; a missing source is fatal."""

    id: str
    title: str
    short_title: str
    programs: dict           # {"mips": "Q236", "ecqm": "CMS165", "hedis": "CBP"}
    measure_type: str        # "outcome" | "intermediate_outcome" | "process"
    high_priority: bool
    params: dict             # ages, thresholds, lookbacks — whatever the evaluator reads
    value_sets: dict         # {"name": ["code", ...]}
    sources: list[str]       # URLs; at least one required
    notes: list[str] = field(default_factory=list)
    unverified: list[str] = field(default_factory=list)  # params we could not confirm

    def codes(self, name: str) -> list[str]:
        if name not in self.value_sets:
            raise KeyError(f"{self.id}: value set {name!r} not in spec")
        return self.value_sets[name]

    def p(self, name: str):
        if name not in self.params:
            raise KeyError(f"{self.id}: param {name!r} not in spec")
        return self.params[name]


@dataclass
class Gap:
    """One measure's result for one patient."""

    patient_id: str
    measure_id: str
    status: str
    reason: str                       # plain-language explanation of THIS determination
    value: float | str | None = None  # the observed value that drove it, if any
    observed_on: str | None = None
    action: str | None = None         # what would close it (from the spec, not a model)
    detail: dict = field(default_factory=dict)

    @property
    def actionable(self) -> bool:
        return self.status == GAP

    def to_dict(self) -> dict:
        return {**self.__dict__, "actionable": self.actionable}


Evaluator = Callable[[MeasureSpec, PatientFacts, date], Gap]
_REGISTRY: dict[str, Evaluator] = {}


def evaluator(measure_id: str):
    """Register the evaluator for a measure id."""
    def wrap(fn: Evaluator) -> Evaluator:
        _REGISTRY[measure_id] = fn
        return fn
    return wrap


def parse_spec(raw: dict, origin: str = "<dict>") -> MeasureSpec:
    required = {"id", "title", "programs", "measure_type", "params", "value_sets", "sources"}
    missing = required - raw.keys()
    if missing:
        raise ValueError(f"{origin}: measure spec missing {sorted(missing)}")
    if not raw["sources"] or not all(str(s).strip() for s in raw["sources"]):
        raise ValueError(f"{origin}: every measure spec needs at least one source URL")
    return MeasureSpec(
        id=raw["id"], title=raw["title"], short_title=raw.get("short_title", raw["title"]),
        programs=raw["programs"], measure_type=raw["measure_type"],
        high_priority=bool(raw.get("high_priority", False)),
        params=raw["params"], value_sets=raw["value_sets"], sources=raw["sources"],
        notes=raw.get("notes", []), unverified=raw.get("unverified", []),
    )


def load_specs(directory: str | Path | None = None) -> dict[str, MeasureSpec]:
    directory = Path(directory or Path(__file__).parent / "specs")
    out: dict[str, MeasureSpec] = {}
    for path in sorted(directory.glob("*.json")):
        spec = parse_spec(json.loads(path.read_text()), str(path))
        out[spec.id] = spec
    return out


class MeasureEngine:
    def __init__(self, specs: dict[str, MeasureSpec] | None = None):
        self.specs = specs if specs is not None else load_specs()
        unregistered = [i for i in self.specs if i not in _REGISTRY]
        if unregistered:
            raise ValueError(f"No evaluator registered for: {unregistered}")

    def evaluate_patient(self, facts: PatientFacts, as_of: date) -> list[Gap]:
        return [_REGISTRY[mid](spec, facts, as_of) for mid, spec in self.specs.items()]

    def evaluate_panel(self, panel: list[PatientFacts], as_of: date) -> dict[str, list[Gap]]:
        return {p.id: self.evaluate_patient(p, as_of) for p in panel}


# ---------- helpers shared by evaluators ----------

def measurement_year(as_of: date) -> tuple[date, date]:
    """Measure specs run on the calendar measurement year containing as_of."""
    return date(as_of.year, 1, 1), as_of


def eligible_by_age(spec: MeasureSpec, facts: PatientFacts, as_of: date) -> bool:
    """Age is assessed as of the end of the measurement period, per HEDIS convention."""
    age = facts.age_on(date(as_of.year, 12, 31))
    return spec.p("age_min") <= age <= spec.p("age_max")


def has_qualifying_visit(spec: MeasureSpec, facts: PatientFacts, as_of: date) -> bool:
    """Most measures require the patient to actually be seen in the period."""
    start, end = measurement_year(as_of)
    needed = spec.params.get("min_encounters", 1)
    return len(facts.encounters_in(start, end)) >= needed


def check_common_exclusions(spec: MeasureSpec, facts: PatientFacts, as_of: date) -> str | None:
    """Return a reason string if a spec-listed exclusion applies, else None."""
    for name in spec.params.get("exclusion_value_sets", []):
        codes = spec.value_sets.get(name, [])
        if facts.has_condition(codes):
            hit = next(c for c in facts.conditions if c["code"] in set(codes))
            return f"Excluded: {hit.get('display') or name}"
    return None
