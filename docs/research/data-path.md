# Data path: Synthea, FHIR servers, HealthKit

Mixed verification. Each item is marked.

## Our Synthea panel: measured facts

Measured directly on `data/raw/synthea_fhir/` (112 bundles, 100 living, 12 deceased).

**VERIFIED — codes present and usable:**

| Need | Code | Notes |
|---|---|---|
| BP | `85354-9` panel, `8480-6`/`8462-4` in `component[]` | `Observation.valueQuantity` absent on all 1,777 BP panels, correct per US Core |
| HbA1c | `4548-4` | see the ceiling problem below |
| eGFR | `33914-3` (MDRD) | `48642-3`, `62238-1`, `98979-8` all absent |
| uACR | `14959-1` | `9318-7` absent |
| **LDL** | **`18262-6`** | 579 observations across 74/112 patients. `2089-1` and `13457-7` are absent — an earlier assumption that Synthea has no LDL was wrong |
| Colonoscopy | SNOMED `73761001` | 35/112 patients |
| Diabetic eye exam | SNOMED `722161008` | 9/112 |
| CKD stages | `431855005`, `431856006`, `433144002`, `431857002`, `46177005` | |
| SDOH | full 23-item PRAPARE panel, 1,048 observations | free health-equity stratification |

**VERIFIED — conditions are SNOMED only.** All 188 distinct Condition codes use
`http://snomed.info/sct`. Synthea emits **no ICD-10-CM and no CPT at all**. Measure
specs must key on SNOMED (diabetes `44054006`, hypertension `59621000`) plus LOINC and
RxNorm. ICD-10 codes in our value sets are harmless but will never match.

**VERIFIED — junk code to filter:** `X9999-0` "Operative Status" is not a real LOINC.

**VERIFIED — US Core profiles are tagged correctly:** `us-core-blood-pressure`,
`us-core-observation-lab`, `us-core-patient`,
`us-core-condition-encounter-diagnosis`. `Observation.category` is properly
`vital-signs` / `laboratory`.

### Which measures this data can actually support

| Measure | Denominator | Gap rate | Verdict |
|---|---|---|---|
| CBP (BP control) | 24 hypertensives in denominator | 8 open, 1 unscoreable | **Usable.** 62.5% control vs ~60–70% national |
| **KED (kidney eval)** | 15 diabetics 18–85, 4 excluded | **5 open** | **Usable — this is our lead finding** |
| COL (colorectal) | 41 aged 45–75 | ~16 unscreened (39%) | Usable, not yet implemented |
| EED (eye exam) | ~8–11 diabetics | 2 with no exam | Usable but tiny N |
| Statin | 11 diabetics | 6 on a statin | Usable once the LDL value set uses `18262-6` |
| **HbA1c poor control (>9%)** | 15 diabetics | **0 possible** | 🔴 **Unusable as specified** |

**🔴 The HbA1c ceiling. VERIFIED, with the root cause found in source.** Across 817
readings: min 2.80%, median 5.31%, **max 7.64%**; 267 readings round to 3%. An A1c of
2.8% is physiologically impossible.
[`LifecycleModule.java`](https://github.com/synthetichealth/synthea/blob/master/src/main/java/org/mitre/synthea/modules/LifecycleModule.java)
computes `estimateHbA1c()` as roughly `bmi/4.0` bounded 6.6–12.0, then subtracts drug
effects **with no floor** (metformin −1.5, basal insulin −3.0, prandial insulin −6.0).
A treated diabetic lands near 2.1%. **Nobody will ever cross the >9.0% poor-control
threshold**, so that measure would show an empty numerator. Do not demo it without
rewriting the values.

### ⚠️ A subagent claim we checked and rejected

A research agent reported that KED has **zero** gaps in this data, that
"uACR patient set == DM2 patient set, exactly — 11 of 11, zero exceptions, and zero
diabetics with eGFR-only," and that gap injection was therefore mandatory.

**This is wrong.** Verified by direct measurement: of 15 living diabetics aged 18–85,
**7 have never had a uACR**, and every one of them has a 2026 eGFR (Efren Botsford,
Eloise Heller, Gabriel Corwin, Jimmy Friesen, José Luis B., Milford Stracke, Rodney
Hessel). The agent appears to have counted 8 diabetics rather than 15.

The numbers reconcile exactly against the engine: 6 met + 5 gaps + 4 excluded = 15.
(Two of the eight with a uACR, and two of the seven without, fall in the excluded set.)

**The "eGFR done, uACR missed" pattern is genuinely present and needs no injection.**
It is also the real-world failure mode — eGFR rides along in a metabolic panel while
uACR must be ordered deliberately — which is why it is the lead demo finding.

The agent was right that the gate lives in
[`wellness_encounters.json`](https://github.com/synthetichealth/synthea/blob/master/src/main/resources/modules/wellness_encounters.json)
(`Lab_ACR` → `Record_ACR` only on active SNOMED `44054006`). The side effect it noted is
real and worth knowing: **hypertensive and CKD patients without type-2 diabetes get no
uACR at all.**

## Synthea generation

- **🔴 Blocker on this machine: Java 14 is installed; Synthea 4.0.0 needs JDK 17+.**
  `brew install --cask temurin@21` first. (Downloading and running the jar was also
  blocked by this session's permission classifier.)
- JAR (verified 200, 197,026,845 bytes):
  `https://github.com/synthetichealth/synthea/releases/download/v4.0.0/synthea-with-dependencies.jar`
- Pre-generated, no Java needed (verified Content-Lengths):
  - 112-patient R4 (what we have), 39,299,320 B:
    `https://synthetichealth.github.io/synthea-sample-data/downloads/latest/synthea_sample_data_fhir_latest.zip`
  - **1,180-patient R4, 85,042,887 B:**
    `https://synthetichealth.github.io/synthea-sample-data/downloads/synthea_sample_data_fhir_r4_sep2019.zip`
  - `synthea_sample_data_fhir_r4_latest.zip` **404s** — R4 has no `r4` infix under `latest/`.
- **⚠️ Never pass `-m`.** Only 5 modules are "core" and `wellness_encounters.json` is not
  one of them — yet it is the sole source of uACR, eGFR and the BP/lipid labs. A module
  filter silently deletes most numerators. Verified in
  [`Module.java`](https://github.com/synthetichealth/synthea/blob/master/src/main/java/org/mitre/synthea/engine/Module.java) lines 77–82.
- Defaults from
  [`synthea.properties`](https://github.com/synthetichealth/synthea/blob/master/src/main/resources/synthea.properties):
  R4 export on, `transaction_bundle=true`, `use_us_core_ig=true`, `us_core_version=6.1.0`,
  `years_of_history=10`. The wiki is out of date on the last two.
- Set **both** `-s` and `-cs` seeds or provider assignment varies between runs.
- `--exporter.fhir.bulk_data=true` emits per-type NDJSON plus a `parameters.json`
  `$import` manifest.

## Public FHIR servers (probed live 2026-12-05)

| Server | Base URL | Auth | Data | `$export` |
|---|---|---|---|---|
| **SMART Health IT R4** | `https://r4.smarthealthit.org` | **none** | 688 patients, 104,713 observations | ❌ 400 |
| **SMART Bulk Data** | `https://bulk-data.smarthealthit.org/fhir` | **none** | 100 patients, 8 Groups | ✅ **verified end-to-end** |
| HAPI public | `https://hapi.fhir.org/baseR4` | none, writable | 32,543 patients | ✅ |
| Oracle/Cerner open | `https://fhir-open.cerner.com/r4/ec2458f2-1e24-41c8-b71b-0e701af7583d/` | none | Millennium test data | ❌ |
| Epic | `https://fhir.epic.com/interconnect-fhir-oauth/api/FHIR/R4/` | OAuth | sparse | ✅ but key propagation up to ~2h |
| **Logica** | — | — | — | 🔴 **retired Nov 1 2024** |

**Notes that matter:**
- On `r4.smarthealthit.org`, **BP is `55284-4`** (6,266 records), not `85354-9` (only 5).
  Code defensively for both panel codes. It does have `4548-4` (2,400), `33914-3` (2,874),
  `14959-1` (1,040). Same A1c ceiling: `value-quantity=gt8` → 0 records.
- **`bulk-data.smarthealthit.org` is the only `$export` needing no credentials.** Send
  **both** `Accept: application/fhir+json` **and** `Prefer: respond-async` → 202 +
  `Content-Location`; poll; NDJSON. With only `Prefer` you get 400. It has no REST search
  at all (`GET /fhir/Patient` → 404). Group-level export works, e.g.
  `/fhir/Group/BlueCrossBlueShield/$export`.
- **Oracle/Cerner refuses population queries by design** — `GET /Patient` → 400. You
  cannot build a panel view on it.
- Epic asserts US Core 6.1.0 (software version "November 2026"), matching Synthea's default.

## Apple HealthKit — LARGELY UNVERIFIED

Apple's docs are a client-side-rendered SPA, so WebFetch returned only page titles.
**Verify every identifier below in Xcode autocomplete before relying on it.**

Expected identifiers (model knowledge, unverified): `.bloodPressureSystolic`,
`.bloodPressureDiastolic`, `HKCorrelationTypeIdentifierBloodPressure`, `.bodyMass`,
`.bodyMassIndex`, `.height`, `.stepCount`, `HKCategoryTypeIdentifierSleepAnalysis`,
`.dietarySodium`, `.bloodGlucose`, `.heartRateVariabilitySDNN`.
**HbA1c is believed not to exist as a HealthKit quantity type.**

**The one structural point to design around:** blood pressure in HealthKit is not a
single sample. It is an `HKCorrelation` of type `.bloodPressure` wrapping two separate
`HKQuantitySample`s, both in `HKUnit.millimeterOfMercury()`. Reading only
`.bloodPressureSystolic` gives half a reading. This maps cleanly onto the FHIR
`85354-9`-panel-with-components shape.

Entitlements (unverified): HealthKit capability plus `com.apple.developer.healthkit`;
`NSHealthShareUsageDescription` and `NSHealthUpdateUsageDescription` in Info.plist; for
clinical records a separate `com.apple.developer.healthkit.access` with `health-records`.

**Privacy behaviour to design for:** an app reportedly cannot distinguish "read permission
denied" from "no data exists" — denial looks like an empty result set. Handle "no
readings" and "no access" identically, or probe explicitly.

**Omron / Withings → HealthKit: UNVERIFIED.** Expected that both write BP into Apple
Health and that `HKSource`/`HKDevice` metadata identifies the writer, which is how we
would separate a home cuff from a clinic reading. Withings also has a documented
server-side API (developer.withings.com) that may beat HealthKit for a server-side pull.

**`HKClinicalRecord` / Health Records on iPhone: UNVERIFIED and highest-risk.** Expected
read-only FHIR resources via `HKFHIRResource` (DSTU2 or R4 depending on institution),
requiring the `health-records` entitlement plus per-type consent and an Apple review of
the stated use case. **Do not plan the demo around this.**

**Android Health Connect: not researched.**

## 🔴 Open risk: does remote/patient-reported BP count for CBP?

**Still unresolved. This is the biggest open question against the product thesis.**

What is established:
- **VERIFIED:** NCQA lists **two** relevant measures — "Controlling High Blood Pressure
  (CBP)" and a separate **"Blood Pressure Control for Patients With Hypertension
  (BPC-E)"**, where `-E` denotes ECDS (Electronic Clinical Data Systems) reporting.
  https://www.ncqa.org/hedis/measures/ — the ECDS variant is probably the one that
  matters to us, since ECDS measures are designed to consume digital/EHR data.
- **VERIFIED (KED, useful):** the numerator requires **both** an eGFR and a uACR in the
  measurement year, and NCQA states fewer than 50% of people with diabetes get both.
  Ages 18–85.
  https://www.ncqa.org/report-cards/health-plans/state-of-health-care-quality-report/kidney-health-evaluation-for-patients-with-diabetes-ked/
  A 2020 draft spec required the urine albumin and urine creatinine to be **four or fewer
  days apart** (may have changed):
  https://wpcdn.ncqa.org/www-prod/wp-content/uploads/2020/02/20200212_08_KED.pdf
  MY2023 technical update removed race-variable eGFR equations from KED.
- **VERIFIED (glycemic):** two indicators, control <8.0% and poor control >9.0%, and a
  **missing result or no test counts toward the poor-control numerator.** Ages 18–75.
  The measure has been renamed over time: CDC → HBD → GSD; confirm the MY2026 name.

**UNVERIFIED — the actual question:** whether a home/digital-device reading counts for
MY2026; whether it must arrive electronically versus be self-reported verbally; whether
non-automated devices are excluded; and whether the CMS eCQM equivalent (CMS165) treats
remote BP the same way. HEDIS and eCQM are known to differ here — do not assume they match.

**NCQA Volume 2 is paywalled**, so a citable primary source may not be obtainable quickly.

**Defensible framing until it is resolved:** patient-reported and remote-device readings
are ingested, **labelled by provenance**, and shown separately from clinic-measured
readings; whether a given payer's program accepts them for CBP/BPC-E is a per-program
**configuration flag in the measure spec**, not an assumption baked into the engine.
This is both honest and architecturally better. It argues for making provenance a
first-class field in `PatientFacts` — which it already is (`Obs.source`).
