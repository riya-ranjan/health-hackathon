# Tandem

**Two interfaces over one deterministic measure engine, for primary-care quality
incentive programs.**

US payers pay primary care practices for keeping a panel of patients healthy against
precisely-defined quality measures. The measures are public and exactly specified, the
money is real, and practices routinely leave it on the table because finding which
patient needs which action means someone manually combing an EHR.

- **Provider view** — the panel ranked by which open care gap is most worth closing
  next, the specific order to place, and the measure it satisfies.
- **Patient view** — the one or two things that person should do next, in plain
  language, plus the in-kind support they've earned.

```bash
./demo.sh            # provider panel
./demo.sh patient    # patient side
./demo.sh detail     # straight to the demo patient
```

---

## The core design decision: what the model is *not* allowed to do

```
Synthea FHIR bundles ─┐
Home device / patient ─┼─► normalize ─► PatientFacts ─► MEASURE ENGINE ─► Gap[]
reported readings     ─┘   (fhir/)      (plain dict)    (deterministic)    │
                                                                           ▼
                                                          AGENT LAYER (narrow, replaceable)
                                                          prioritize · phrase · draft order
                                                                           │
                                            ┌──────────────────────────────┴───────┐
                                            ▼                                      ▼
                                      provider UI                            patient UI
```

**The measure engine contains no model.** Whether a patient is in a measure's
denominator, whether the numerator is met, whether an exclusion applies, and what the
incentive is worth are all exactly specified by CMS/NCQA. Computing them with an LLM
would be slower, non-reproducible, and wrong at the margins — and those margins are the
product.

**The model only does narrow language work** on already-computed facts: rank one
patient's open gaps, phrase an action for a layperson, draft order text, parse a messy
patient-typed reading. Each is a constrained, short-context, verifiable task — which is
also why this runs on an on-device ~3B model. The hard part was never the model's job.

Every measure is a **JSON spec carrying its official IDs, rules, value sets and a
`source` URL. A spec with no source fails to load.** To change clinical content you edit
the spec, not Python.

## What it found in the data

112 synthetic Synthea patients, 100 living, current through Nov 2026.

| Measure | Rate | Denominator |
|---|---|---|
| Controlling High Blood Pressure (CBP) | **62.5%** | 15 met · 8 open · 1 unscoreable · 4 excluded |
| Kidney Health Evaluation in Diabetes (KED) | **54.5%** | 6 met · 5 open · 4 excluded |

**All five KED gaps are the same shape: eGFR done, uACR missing.** That is the real
clinical failure mode — eGFR rides along inside a metabolic panel, while uACR has to be
ordered deliberately. NCQA reports fewer than half of people with diabetes get both.
The engine finds it without being told to look.

The demo patient, Jimmy Friesen (60M), is the case worth talking about: BP 143/109, a
rising two-year trend, CKD stage 3 — and his kidney monitoring is the half that's
incomplete.

## Three things a judge will probe

**1. "Is this a regulated medical device?"**
The provider view is Non-Device CDS under 21st Century Cures §520(o)(1)(E). FDA's
**January 29, 2026** CDS guidance gives an example that is structurally this product:
software combining EHR data with a wearable step count to output a list of tests for a
clinician to consider. We build to Criterion 4 explicitly — the UI states the intended
use is *panel management, not time-critical*, names the guideline each measure
implements, and shows unscoreable patients as such, because Criterion 4(d) *requires*
surfacing missing data.

**The patient view does not get that exemption** — "Software functions that support or
provide recommendations to patients or caregivers – not HCPs – meet the definition of a
device." So the patient side stays inside General Wellness: it relays what the care team
decided and never tells someone which test they need. A test enforces that across every
spec. Detail: [`docs/research/fda-cds-line.md`](docs/research/fda-cds-line.md).

**2. "Isn't paying patients an inducement problem?"**
Yes, which is why the econ module encodes the 42 CFR 1001.952(hh) patient-engagement
safe harbor: a $500/patient/year cap, in-kind preferred (cuff, test strips, transit),
tied to the care plan, never conditioned on choosing a provider. The cap is visible in
the demo, not buried.

**3. "What is a closed gap actually worth?"**
A **range across published payer schedules, never a blended rate** — this panel's 13
open gaps are worth $73–$2,350 depending on payer. The spread is real: CBP pays $6/gap
(HPSM, maintenance) to $200/gap (BCBS Kansas). A single blended number would misrank the
worklist, and the worklist is the product. Every figure names its payer and source URL.
Detail: [`docs/research/program-economics.md`](docs/research/program-economics.md).

## Honest limits

- **Synthetic data only.** No real patient data, per hackathon rules. Panels are git-ignored.
- **Whether remote/patient-reported BP counts toward MY2026 CBP is NOT confirmed.**
  NCQA Volume 2 is paywalled. Readings are therefore ingested, labelled by provenance,
  and shown separately; whether a payer accepts them is a config flag in the spec, not an
  assumption baked into the engine.
- **Value-set code lists are representative, not the official NCQA/CMS releases.**
- Two measures are implemented, not six. Synthea's HbA1c tops out at 7.64%, so a >9%
  poor-control measure would have an empty numerator — documented rather than faked.
- The safe-harbor reading is ours, from secondary summaries. Not legal advice.

## Layout

```
tandem/measures/     engine + JSON specs (the clinical content)
tandem/fhir/         FHIR R4 -> PatientFacts
tandem/agent/        the four narrow model tasks, each with a deterministic fallback
tandem/econ/         payer schedules + the reward guardrail
ios/                 SwiftUI app (project.yml is the source; .xcodeproj is generated)
docs/research/       sourced research behind every figure
```

60 tests: `.venv/bin/pytest -q`
