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

- **Provider view** — the panel ranked by which open care gap is most worth closing next, with
  the specific order to place (lab, screening, referral) and the measure it satisfies.
- **Patient view** — the one or two things that person should do next, in plain language, plus
  the rewards they've earned for doing them.

An agentic layer turns computed gaps into recommended actions, drafts the patient-facing
language, and ingests lifestyle/home-device data (home BP cuff readings, weight, activity).

### Hackathon context

Health Frontier NYC, Dec 4–5 2026. Submissions 1:00 PM Saturday, 3-minute demo.
Judging: Impact 30%, AI innovation & technical excellence 30%, Feasibility & implementation
(incl. safety/privacy/deployment) 25%, Presentation 15%. A working demo beats slides.

## Commands

```bash
# (to be filled in as the code lands — keep this section accurate)
```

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
- **Recommend, never diagnose or treat.** The provider-facing output suggests tests/orders and
  always leaves the clinician as the decision-maker, which is deliberately the safe side of the
  FDA Clinical Decision Support line (21st Century Cures Act 520(o)). Patient-facing output
  refers to their care team and never adjusts medication.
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
