# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

**Tandem** (working name) — a two-sided app for primary-care quality incentive programs.

US payers pay primary care practices for keeping a panel of patients healthy against specific,
precisely-defined quality measures (blood pressure controlled, kidney function evaluated in
diabetes, HbA1c in range, cancer screening current). The measures are public and exactly
specified; the money is real; and practices routinely leave it on the table because finding
which patient needs which action means someone manually combing an EHR.

Tandem has two interfaces over one engine:

- **Provider panel (web)** — the panel ranked by which open care gap is most worth closing
  next, with the specific order to place (lab, screening, referral) and the measure it
  satisfies. A desktop surface: a clinician works a 100-patient list in a browser.
- **Patient app (iOS)** — the one or two things that person should do next, in plain
  language, plus the rewards they've earned. Carries account sign-up and a linked record.

They are two separate programs on purpose. The form factors differ, but so does the law:
the provider side is Non-Device CDS and the patient side is not, so keeping them apart
makes that boundary structural rather than a matter of which tab is selected.

An agentic layer turns computed gaps into recommended actions, drafts the patient-facing
language, and ingests lifestyle/home-device data (home BP cuff readings, weight, activity).

### Hackathon context

Health Frontier NYC, Dec 4–5 2026. Submissions 1:00 PM Saturday, 3-minute demo.
Judging: Impact 30%, AI innovation & technical excellence 30%, Feasibility & implementation
(incl. safety/privacy/deployment) 25%, Presentation 15%. A working demo beats slides.

## Commands

```bash
# Setup
python3 -m venv .venv && .venv/bin/pip install -e '.[dev]'

# Tests (60; the measure engine, the agent layer, the econ guardrail)
.venv/bin/pytest -q

# Pipeline. Raw Synthea bundles -> PatientFacts -> Gap[] -> one UI payload.
.venv/bin/tandem normalize            # data/raw/synthea_fhir/ -> data/panel/panel.json
.venv/bin/tandem gaps                 # print computed gaps for the panel
.venv/bin/tandem payload -o web/payload.json

# iOS. project.yml is the source of truth; the .xcodeproj is generated.
cp web/payload.json ios/Tandem/Resources/payload.json   # the app needs it bundled
cd ios && xcodegen generate                              # brew install xcodegen
xcodebuild -project Tandem.xcodeproj -scheme Tandem -sdk iphonesimulator \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -configuration Debug build

# Run it. `-patient` / `-provider` opens straight into one side.
xcrun simctl boot "iPhone 17 Pro"; open -a Simulator
xcrun simctl install "iPhone 17 Pro" <DerivedData>/Build/Products/Debug-iphonesimulator/Tandem.app
xcrun simctl launch "iPhone 17 Pro" health.tandem.app -patient
```

Both `web/payload.json` and the bundled copy are generated and git-ignored, so a
fresh clone runs `normalize` then `payload` before the app will build.

## Architecture

Data flows one way, and the trust boundary matters:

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

### The deterministic / model split is the core design decision

**The measure engine is pure arithmetic and contains no model.** Whether a patient is in a
measure's denominator, whether the numerator is met, whether an exclusion applies, and what
the incentive is worth are all exactly specified by CMS/NCQA. Computing them with an LLM would
be slower, non-reproducible, and wrong at the margins — and those margins are the product.

**The model only does narrow language work** on top of already-computed facts: rank the open
gaps for one patient, phrase the action for a layperson, draft the order text, parse a messy
patient-typed reading. These are constrained, short-context, verifiable tasks.

This is also the answer to "can this run on a small local model?" — yes, *because* the hard
part isn't the model's job. Target the on-device Apple Foundation Models (~3B) tier, which is
documented as strong on constrained extraction/classification/rewriting and weak on open-ended
reasoning. Design every prompt to be one of the former. A cloud model is a fallback for drafting
quality, never for computing a measure.

## Design rules

These are load-bearing; a reviewer or clinician judge will probe exactly here.

- **Measure specs are cited data, not code.** Every measure lives in a JSON spec carrying its
  official IDs, its denominator/numerator/exclusion rules, its value sets, and a `source` URL.
  Loading a spec with no source must fail. To change clinical content, edit the spec, not Python.
- **No model output is ever presented as a clinical fact.** Anything a provider sees that
  asserts a patient's status traces to the deterministic engine and names its measure. Model
  text is labeled as draft language.
- **Recommend, never diagnose or treat — and the two sides sit under different law.**
  The provider view suggests tests/orders and leaves the clinician deciding, which keeps it
  Non-Device CDS under 21st Century Cures Act §520(o)(1)(E). FDA's own examples in the
  **January 29, 2026** CDS guidance match it closely, including one that combines EHR data
  with a wearable step count to output a list of tests for a clinician to consider.
  To hold that position: label Tandem as **panel management, not time-critical** (FDA says
  time-sensitive tasks fail Criterion 4), name the guideline being implemented **in the UI**,
  and surface missing/unexpected data — Criterion 4(d) *requires* the `UNVERIFIABLE` state,
  so it is a compliance obligation, not a nicety.
  **The patient view does NOT get that exemption**: "Software functions that support or
  provide recommendations to patients or caregivers – not HCPs – meet the definition of a
  device." So the patient side must stay inside General Wellness / low-risk policy —
  reminders, scheduling, education, and relaying what the care team already decided. It must
  never independently tell a patient which test they need or interpret their readings.
  Keep home readings as discrete recorded values feeding a measure, not trend interpretation,
  which drifts toward the regulated "pattern from a signal acquisition system."
  Detail and quotes: `docs/research/fda-cds-line.md`.
- **Surface limits, don't hide them.** Missing data, stale readings, excluded patients and
  low-confidence calls are shown as such. A gap we can't verify is reported as unverifiable,
  never as closed.
- **Synthetic or public data only.** No real patient data in the repo or in any model call,
  per hackathon rules. Generated panels are git-ignored.
- **Patient incentives are capped and in-kind-first.** Paying a patient a share of incentive
  money risks the Beneficiary Inducement CMP (42 U.S.C. 1320a-7a(a)(5)). The design follows the
  patient-engagement safe harbor at 42 CFR 1001.952(hh): a per-patient annual cap, in-kind
  support preferred (BP cuff, test strips, transit to appointments), tied to the care plan and
  never to choosing a particular provider. The guardrail is encoded in the econ module and
  visible in the demo — do not quietly raise or remove the cap.

## Research

`docs/research/` holds the sourced research backing the above: measure specifications, program
economics, and the FHIR/device data path. Every figure shown in the UI should trace to a
citation there. Prefer primary sources (NCQA, qpp.cms.gov, ecqi.healthit.gov, hl7.org,
federalregister.gov); health-plan quick-reference guides are secondary and must be labeled.
Where sources conflicted, the research notes both — do not collapse a conflict silently.
