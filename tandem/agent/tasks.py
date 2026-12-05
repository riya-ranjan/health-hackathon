"""The agent layer: four narrow tasks over already-computed facts.

Design constraints, in priority order:

1. A model may never decide a measure determination. By the time anything here
   runs, the Gap list is already final. These tasks rank, phrase, and parse.
2. Every task has a deterministic fallback that is good enough to demo. The model
   improves wording; it is never load-bearing. If inference is unavailable, the
   product still works.
3. Every task is small-context and constrained, because the target runtime is an
   on-device ~3B model, which is documented as strong at extraction,
   classification and rewriting, and weak at open-ended reasoning.

The tasks:

  prioritize        rank a patient's open gaps          (deterministic score, model may reorder ties)
  phrase_for_patient  plain-language action             (template, model may rewrite)
  draft_order       order text for the provider         (template from the spec)
  parse_reading     messy patient text -> structured    (model, with a regex fallback)
"""
from __future__ import annotations

import re
from dataclasses import dataclass
from typing import Protocol

from ..measures import GAP, UNVERIFIABLE, Gap, MeasureSpec


class ModelBackend(Protocol):
    """Minimal interface. Implementations: on-device, cloud, or none."""

    name: str

    def complete(self, instruction: str, text: str, max_tokens: int = 200) -> str | None:
        """Return model output, or None if unavailable. Must never raise."""


class NoModel:
    """Deterministic fallback. The demo runs fully on this."""

    name = "none (deterministic templates)"

    def complete(self, instruction: str, text: str, max_tokens: int = 200) -> str | None:
        return None


# --------------------------------------------------------------------------
# 1. Prioritize
# --------------------------------------------------------------------------

# Clinical urgency weight per measure. Deliberately explicit and auditable
# rather than model-derived, because ranking drives what a clinician sees first.
URGENCY = {
    "CBP": 3,   # intermediate outcome: uncontrolled BP carries near-term risk
    "HBD": 3,   # intermediate outcome: poor glycemic control, same tier as BP
    "LDL": 2,   # intermediate outcome, but slower-moving risk
    "KED": 2,   # process: missing test, lower immediate risk, easy to close
    "WEIGHT": 1,  # behavioural, longest time constant, least clinician-actionable
}

SEVERITY_BONUS = {
    "stage2_bp": 2,     # >=160/100
    "very_stale": 1,    # no qualifying data for most of the year
}


@dataclass
class RankedGap:
    gap: Gap
    score: int
    why: str

    def to_dict(self) -> dict:
        return {"gap": self.gap.to_dict(), "score": self.score, "why": self.why}


def prioritize(gaps: list[Gap], specs: dict[str, MeasureSpec]) -> list[RankedGap]:
    """Rank open gaps. Deterministic and explainable; identical inputs give identical order."""
    ranked: list[RankedGap] = []
    for g in gaps:
        if g.status not in (GAP, UNVERIFIABLE):
            continue
        spec = specs.get(g.measure_id)
        score = URGENCY.get(g.measure_id, 1)
        why = [f"{spec.short_title if spec else g.measure_id}"]

        if spec and spec.measure_type in ("outcome", "intermediate_outcome"):
            score += 1
            why.append("outcome measure")
        if spec and spec.high_priority:
            score += 1
            why.append("high-priority for MIPS scoring")

        sys_, dia = g.detail.get("systolic"), g.detail.get("diastolic")
        if sys_ and dia and (sys_ >= 160 or dia >= 100):
            score += SEVERITY_BONUS["stage2_bp"]
            why.append(f"stage 2 range ({sys_:.0f}/{dia:.0f})")

        if g.status == UNVERIFIABLE:
            score -= 1
            why.append("needs data before it can be scored")

        ranked.append(RankedGap(g, score, "; ".join(why)))
    return sorted(ranked, key=lambda r: (-r.score, r.gap.measure_id))


# --------------------------------------------------------------------------
# 2. Phrase for the patient
# --------------------------------------------------------------------------

PATIENT_INSTRUCTION = (
    "Rewrite the clinical note below as one friendly sentence for a patient at a "
    "6th-grade reading level. Do not add any medical advice, numbers, or claims that "
    "are not in the note. Do not mention medication changes. Output one sentence only."
)


def phrase_for_patient(gap: Gap, spec: MeasureSpec, backend: ModelBackend) -> dict:
    """Patient-facing text. Template first; the model only rewrites it."""
    template = gap.detail.get("patient_action") or spec.params.get("patient_action") or gap.action or ""
    out = backend.complete(PATIENT_INSTRUCTION, template, max_tokens=60)
    used_model = bool(out and out.strip() and len(out.strip()) < 400)
    return {
        "text": (out.strip() if used_model else template),
        "source": backend.name if used_model else "template",
        "is_model_draft": used_model,
        "fallback_text": template,
    }


# --------------------------------------------------------------------------
# 3. Draft the order
# --------------------------------------------------------------------------

def draft_order(gap: Gap, spec: MeasureSpec) -> dict:
    """What the provider would place. Comes from the spec, never from a model."""
    return {
        "measure": spec.id,
        "measure_title": spec.title,
        "order_text": gap.action or spec.params.get("action", ""),
        "satisfies": f"{spec.title} ({', '.join(f'{k.upper()} {v}' for k, v in spec.programs.items())})",
        "sources": spec.sources,
        "requires_clinician_signoff": True,
    }


# --------------------------------------------------------------------------
# 4. Parse a patient-reported reading
# --------------------------------------------------------------------------

READING_INSTRUCTION = (
    "Extract the blood pressure from the message. Respond with only two integers "
    "separated by a slash, systolic first, for example 128/82. If the message has no "
    "blood pressure, respond with exactly NONE."
)

_BP_RE = re.compile(
    r"(?<!\d)(\d{2,3})\s*(?:/|\s+over\s+|\s+on\s+|-)\s*(\d{2,3})(?!\d)", re.IGNORECASE)

PLAUSIBLE = {"systolic": (60, 260), "diastolic": (30, 160)}


@dataclass
class ParsedReading:
    systolic: int | None
    diastolic: int | None
    confidence: str          # "high" | "low" | "none"
    method: str
    message: str

    def to_dict(self) -> dict:
        return self.__dict__.copy()


def _plausible(s: int, d: int) -> bool:
    return (PLAUSIBLE["systolic"][0] <= s <= PLAUSIBLE["systolic"][1]
            and PLAUSIBLE["diastolic"][0] <= d <= PLAUSIBLE["diastolic"][1]
            and s > d)


def parse_reading(text: str, backend: ModelBackend) -> ParsedReading:
    """Messy patient text -> a structured reading, or an honest refusal.

    A value that parses but isn't physiologically plausible is rejected rather
    than stored, because a bad reading entering the record is worse than none.
    """
    out = backend.complete(READING_INSTRUCTION, text, max_tokens=12)
    if out and (m := _BP_RE.search(out)):
        s, d = int(m.group(1)), int(m.group(2))
        if _plausible(s, d):
            return ParsedReading(s, d, "high", f"model ({backend.name})",
                                 f"Recorded {s}/{d}.")

    if m := _BP_RE.search(text):
        s, d = int(m.group(1)), int(m.group(2))
        if _plausible(s, d):
            return ParsedReading(s, d, "high", "pattern match", f"Recorded {s}/{d}.")
        return ParsedReading(None, None, "none", "pattern match",
                             f"Found {s}/{d}, which is outside the plausible range. "
                             "Please re-enter it.")

    return ParsedReading(None, None, "none", "pattern match",
                         "No blood pressure found. Try something like '128 over 82'.")
