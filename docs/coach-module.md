# Tandem health coach: demo and visit-brief handoff

Open the Patient side and choose **Coach**. Try “I walked for 20 minutes today. I took my medication. I slept 7 hours.” Review the extracted values and date; edit the message or confirm it. Open **Progress** to see dated patient reports and correct a check-in. A correction replaces the visible observation while retaining the prior record on the phone.

The coach starts a check-in using the selected synthetic patient’s data and clinician-approved demo goal if present. To demonstrate a nonurgent referral, choose **Request care-team review**. It writes a demo request; it does not notify a provider. The patient interface does not interpret BP or suggest treatment. The clinician export flags reported symptoms and readings above the [American Heart Association's severe BP threshold](https://www.heart.org/en/health-topics/high-blood-pressure/understanding-blood-pressure-readings/when-to-call-911-about-high-blood-pressure), for clinician review only. This prototype is not monitored for emergencies.

## Demo web and care-plan interfaces

- With the visit-prep web app (`tandem serve`) running on the same Mac, the simulator sends the full snapshot to `POST http://127.0.0.1:8765/api/ingest/coach` in the background. On each publication it also writes `coach_observations.json` in the app’s Documents directory, even if the service is unavailable. To transfer it manually, copy that file to the web app’s `data/runtime/coach_observations.json`.
- `ios/Tandem/Coach/coach-observations-sample.json` contains synthetic confirmed reports for the same hypertensive demo patient shown in Tandem (`dd1b90e8-cd5d-474e-d66a-e7b4f89f8977`, from the documented Synthea ZIP). The web app can read the fixture without running a simulator.
- To demonstrate a clinician goal offline, place `coach_care_plan.json` with the following contents in the app’s Documents directory and reopen Coach. On the simulator, find that directory with `xcrun simctl get_app_container booted health.tandem.app data` and append `Documents/`.

```json
{
  "patient_id": "dd1b90e8-cd5d-474e-d66a-e7b4f89f8977",
  "clinician_approved": true,
  "movement_minutes_per_day": 30,
  "updated_at": "2026-12-05T15:00:00Z"
}
```

`CoachLanguageModel` supports the remote agent and the fallback; extracted content is a proposal until the patient confirms it. `CoachRecordReading` exposes local confirmed records and the current goal, while `CoachObservationSink` is the publication seam. The wire value `source` distinguishes ChatGPT check-ins (`ai_coach_openai`) from local fallback and legacy check-ins (`ai_coach_mock`); both retain `provenance: patient_report`, not device or clinician provenance. The reported date is distinct from the date of confirmation. A corrected observation keeps its original export ID for upsert. Missing data is omitted; an explicit report of zero is retained.

## Enable ChatGPT in the Simulator

Create an API key in the [OpenAI API dashboard](https://platform.openai.com/api-keys). Load `OPENAI_API_KEY` into the **server process** from your secret manager, then start `.venv/bin/tandem serve`. Never put the key in the iOS app, Xcode scheme, or Git. Without a configured, reachable server and working key, Coach falls back to its local mock. A ChatGPT subscription does not include API usage.

On the simulator, ask “My blood pressure was 128/82. Can you book a visit?” The agent can propose the observation for confirmation and open the existing visit scheduling flow; it cannot confirm a reading or book the visit for you. It can relay an approved care-plan goal and offer a demo review request, but cannot change the plan or notify a clinician. ChatGPT's conversational replies are labeled as drafts. A server-side keyword filter replaces replies that match clinical advice or reading interpretation patterns with fixed copy; this demo filter is not a clinical safety guarantee. The server contacts OpenAI over HTTPS; the simulator talks to the existing localhost HTTP demo server. Export files use iOS complete file protection.

Use synthetic data only. The localhost prototype does not provide production hosting, an EHR, clinician notification, clinical triage, or real authentication. Production would require authenticated role- and patient-scoped APIs, clinician-approved escalation protocols, consent, secure storage and transport, and independently audited clinical review and corrections.
