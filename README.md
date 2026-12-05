# Tandem

**Two interfaces over one deterministic measure engine, for primary-care quality
incentive programs.**

US payers pay primary care practices for keeping a panel of patients healthy against
precisely-defined quality measures. The measures are public and exactly specified, the
money is real, and practices routinely leave it on the table because finding which
patient needs which action means someone manually combing an EHR.

Two surfaces over one engine, and they are deliberately separate programs:

- **Provider panel — a web app.** The panel ranked by which open care gap is most
  worth closing next, the specific order to place, and the measure it satisfies.
  A clinician works a 100-patient list on a desktop, not a phone.
- **Patient app — iPhone.** The one or two things that person should do next, in
  plain language, plus the support they've earned. Sign-up, sign-in, and a linked
  record.

**The split is also a legal boundary, not just a form factor.** The provider view is
Non-Device CDS under 21st Century Cures §520(o)(1)(E). Anything that recommends to a
*patient* gets no such exemption and must stay inside General Wellness. Shipping them
as two programs makes that boundary structural instead of a matter of which tab is
selected.

```bash
./demo.sh            # patient app, already signed in
./demo.sh signup     # patient app, starting at the account screen
./demo.sh web        # provider panel at http://localhost:8787
./demo.sh provider   # provider panel on the phone (fallback only)
```

With an existing `web/payload.json`, run `.venv/bin/tandem serve` to serve the
clinician panel without rebuilding the payload.

**Clinician web demo:** With the editable dev install and a normalized Synthea panel, run
`.venv/bin/tandem serve` and open [localhost:8765/clinician](http://127.0.0.1:8765/clinician).
See the [visit-prep integration guide](docs/visit-prep-api.md) for setup and the iPhone mock data contract.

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
                                 provider panel (web)                  patient app (iOS)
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

## What it computes

112 synthetic Synthea patients, 100 living, current through Nov 2026.
**45 open care gaps across five measures.**

| Measure | Program | Rate | Denominator |
|---|---|---|---|
| Controlling High Blood Pressure | HEDIS CBP · MIPS Q236 · CMS165 | **62.5%** | 24 |
| HbA1c Poor Control (>9%) | HEDIS HBD · MIPS Q001 · CMS122 | **66.7%** | 12 |
| Kidney Health Evaluation | HEDIS KED · MIPS Q476 | **54.5%** | 11 |
| LDL-C Reduction or Control | CMS ACCESS | **20.0%** | 30 |
| Weight Reduction or Control | CMS ACCESS | **63.6%** | 44 |

**All five KED gaps are the same shape: eGFR done, uACR missing.** That is the real
clinical failure mode — eGFR rides along inside a metabolic panel, while uACR has to be
ordered deliberately. NCQA reports fewer than half of people with diabetes get both.
The engine finds it without being told to look.

The demo patient, Jimmy Friesen (60M), is the case worth talking about: BP 143/109 on a
rising two-year trend, HbA1c 11.1%, CKD stage 3 — and his kidney monitoring is the half
that is incomplete.

## The agentic layer

The model does four narrow language jobs. Everything below is arithmetic over cited
spec parameters, which is what makes it safe to automate.

**1. Which route to success is reachable.** CMS ACCESS pays for *control* **or** a
*minimum improvement from the patient's own baseline*. That second column changes the
work: someone 4 mmHg from target should be pushed to target, while someone 35 mmHg away
has a realistic −15 mmHg route and an unrealistic one. The engine computes which, per
patient, per measure. CMS is explicit that scoring against each patient's starting point
"reduces incentives to avoid beneficiaries who are far from control targets."

**2. What should actually happen next.** An accepted recommendation becomes a typed
sequence of steps — lab order, virtual visit, device shipment, prescription renewal,
patient message — each with a status. **Every outward step starts blocked on clinician
sign-off.** Nothing is ever shown as sent.

**3. Which procedure suits *this* person.** The plan is built from the patient's own
coded record, never inferred:

| Signal in the record | What changes |
|---|---|
| Transportation barrier (SNOMED 713458007) | uACR becomes a mail-in kit, not a lab slip |
| Connected device readings present | no cuff is shipped |
| Statin already prescribed | a renewal may be drafted |
| No statin on record | **no prescription is drafted at all** — starting therapy is the clinician's call |
| Allergy to lisinopril (ACE inhibitor) | plan declines to draft that class and says why |
| Desk-based work | plan's fitness benefit is surfaced |
| Current tobacco use | cessation benefit is surfaced |
| Social isolation | follow-up call replaces a portal message |

27 of 28 patients with an open plan get at least one of these adaptations.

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

**We do not pay patients cash**, because cash is the one form of remuneration no safe
harbor protects — (hh) excludes cash equivalents outright. Patients get money back the
lawful way instead: **waived cost-sharing**, which CMS ACCESS expressly offers under
42 CFR 1001.952(ii)(2) and which carries *no* dollar cap. We leave its dollar value at
$0 with a stated reason, because the per-service amounts are unverified and a real
mechanism does not make an invented number real.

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
- **Synthea cannot produce poor glycemic control.** Its `LifecycleModule` subtracts drug
  effects from an estimated HbA1c with no floor, so 817 readings topped out at 7.64% with
  a minimum of 2.80% — physiologically impossible. `scripts/adjust_hba1c.py` replaces
  them with a plausible distribution, seeded and reproducible, and writes
  `data/panel/adjustments.json`. **The app displays that record**: a manipulated number
  that reads as organic is worse than no number.
- ACCESS publishes no value sets and no measure IDs, and says denominator exclusions
  "will be specified in a future guidance document." Our LDL and Weight value sets are
  therefore our construction.
- No HealthKit / Apple Watch integration. Apple's docs are a client-rendered SPA, so
  every identifier we would need is unverified; we did not ship code we could not test.
- The safe-harbor reading is ours, from secondary summaries. Not legal advice.

## Layout

```
tandem/measures/     engine + JSON specs (the clinical content)
tandem/fhir/         FHIR R4 -> PatientFacts
tandem/agent/        the four narrow model tasks + the fulfillment planner
tandem/econ/         payer schedules + the reward guardrail
ios/                 SwiftUI app (project.yml is the source; .xcodeproj is generated)
docs/research/       sourced research behind every figure
```

68 tests: `.venv/bin/pytest -q`
