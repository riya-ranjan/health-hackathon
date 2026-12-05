# Virtual visits demo

Launch Tandem with `-patient` and select **Visits**. The demo has mock clinicians,
one upcoming video appointment, and one completed appointment. A scheduled visit
can be changed or canceled; the optional pre-visit form does not gate booking.
Reminders are local to the device and require notification permission. The mock
waiting room does not access the camera or microphone or contact a clinician.

`AppointmentService` and `VideoVisitProvider` are replacement points for scheduling
and video. The iOS mock persists synthetic data locally and writes a version 1
JSON snapshot to its sandbox's `Documents/visits.json`. Run the clinician demo
with `tandem serve` on the simulator host: the app posts the same snapshot to
`http://127.0.0.1:8765/api/ingest/visits`, best-effort on launch of the Visits
screen and on changes. Use `-visitsIngestURL <loopback-url>` to override it, or
`-visitsIngestURL off` to disable posting. If the server is offline, copy the
local snapshot to `data/runtime/visits.json` on the web host. The checked-in
`visits-sample.json` has two visits and one form keyed to synthetic Synthea IDs.
Questionnaire observations are patient reports; missing answers and unknown
measurement times are omitted. Use the current questionnaire's `observationIds`
to resolve its latest answers after a correction.

This prototype is not for real patient data. Production requires authenticated
patient and clinician access, server-side appointment transactions, secure storage
and transport, auditable corrections, real video and EHR integrations,
notification delivery monitoring, and validated clinical safety and consent flows.

Run the native booking and export checks from the repo root:

```sh
mkdir -p ios/build
xcrun swiftc ios/Tandem/Visits/{VisitStore,VisitExport}.swift ios/Tests/VisitStoreTests.swift -o ios/build/visit-tests
ios/build/visit-tests
```
