# Visit preparation: localhost demo

From the repo root (Python 3.11+), install with `python3 -m venv .venv && .venv/bin/pip install -e '.[dev]'`.
Download the public R4 sample ZIP listed in [data-path.md](research/data-path.md) and extract it into
`data/raw/synthea_fhir/`. Then run:

```sh
.venv/bin/tandem normalize data/raw/synthea_fhir
.venv/bin/python -I scripts/adjust_hba1c.py --year "$(date +%Y)"
.venv/bin/tandem serve
```

Open [Appointment prep queue](http://127.0.0.1:8765/clinician). The initial queue, home device and
coaching examples are mock records (`mock_seed`). The measure engine still scores only the
normalized panel; ingested data is displayed as supporting evidence, not used to score a measure.
The brief's 7/30/90-day windows include the snapshot date and use UTC dates for timestamped records.

The iOS **simulator** can POST to the same localhost address. The receiver uses open CORS and has
**no authentication**. Use only synthetic data. Do not expose it outside loopback or use real EHR,
remote monitoring, telehealth or LLM connections. The local, git-ignored
`data/runtime/store.json` holds current records, prior observation versions and demo review state.
No clinical approval, order, message, escalation, or booking is sent from the web app.

## Contract

All writes use JSON. The `patientId` / `patient_id` must be an ID from the same normalized panel
used by the iPhone app. All timestamps sent by iOS include an offset, e.g. `2026-12-05T15:00:00Z`.
Ingest is an ID-based upsert; it returns `200 {"ok":true,"count":N}` (processed normalized records,
including unchanged records) or a `400` error. Send cancelled appointments explicitly rather than
omitting them. No write deletes a missing record.

- **`POST /api/ingest/visits`** accepts scheduling's full mock document:
  - `schemaVersion: 1`, `generatedAt`, `source: "tandem-ios-mock"`.
  - `providers[]`: `id`, `name`, `credentials`, `specialty`.
  - `appointments[]`: `id`, `patientId`, `providerId`, `startAt`, `endAt`, IANA `timezone`,
    `status` (`scheduled|rescheduled|cancelled|completed`), `visitType` (`video`),
    `reason`, nullable `questionnaireId`, mock `joinUrl`, `createdAt`, `updatedAt`.
  - `questionnaires[]`: `id`, `appointmentId`, `patientId`, `submittedAt`, `chiefConcern`,
    `questionsForClinician`, `redFlags: string[]`, `observationIds: string[]`.
  - `observations[]`: `id`, `patientId`, `metric` (`bp_systolic|bp_diastolic|med_adherence|symptom`),
    `value`, `unit` (`mmHg` for BP), `observedAt`, `recordedAt`, `source: "patient_report"`,
    `confirmationStatus: "confirmed"`, `context: "pre_visit_questionnaire"`, `messageRef` (questionnaire ID).
    Components pair only within the same patient, measurement time and questionnaire.
- **`POST /api/ingest/coach`** accepts synthetic coaching exports:
  - `patient_id`, `generated_at`, optional `summary` (shown as an AI draft).
  - `observations[]`: `id`, `recorded_at`, `category`
    (`blood_pressure|medication_adherence|exercise|nutrition|sleep|symptom|mood|other`),
    optional `value` (number, or `taken|missed|unknown` for medication), `value2` (diastolic only),
    `unit`, `text`,
    `flag` (`none|watch|escalate`), `source` (`ai_coach_openai` for ChatGPT check-ins,
    `ai_coach_mock` for fallback or fixture check-ins). Both are patient reports.
    Optional `observed_at` defaults to `recorded_at`; optional `confirmation_status: "confirmed"`
    should only be sent if the patient actually confirmed the entry. Unconfirmed observations remain
    visible and labeled; BP charts exclude them, and activity charts show them as distinct,
    unconnected points. BP uses `mmHg`; activity charts use `min`.
  - `goals[]`: `category`, `target`, `progress` (text or numbers; coaching goals, not clinician-approved).
    A missing, null or blank target appears as “Target not set.”
    `escalations[]`: `recorded_at`, `reason`, optional `source` (coach source or `patient_report`
    for a patient review request; missing means a legacy mock escalation). These are not real alerts.
- The server also imports exports when these files are present at startup or change before a GET:
  `data/runtime/visits.json`, `data/runtime/coach_observations.json`,
  `ios/Tandem/Visits/visits-sample.json`, and `ios/Tandem/Coach/coach-observations-sample.json`.
  Runtime exports can update an existing record. Bundled samples don't overwrite it.

## Endpoint examples

```sh
BASE=http://127.0.0.1:8765
curl "$BASE/api/patients"  # Copy an existing synthetic id to PATIENT_ID below
curl -H 'Content-Type: application/json' --data-binary @data/runtime/visits.json "$BASE/api/ingest/visits"
curl -H 'Content-Type: application/json' --data-binary @data/runtime/coach_observations.json "$BASE/api/ingest/coach"
curl "$BASE/api/appointments?patientId=$PATIENT_ID&upcoming=1"
curl "$BASE/api/observations?patientId=$PATIENT_ID"
curl "$BASE/api/brief/$PATIENT_ID?period=30"  # Also accepts appointmentId to select a particular visit
curl -H 'Content-Type: application/json' -d '{"reviewed":true}' "$BASE/api/brief/$PATIENT_ID/review"
curl "$BASE/api/panel"  # Existing deterministic panel payload
```
