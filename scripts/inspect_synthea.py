"""Inspect a Synthea FHIR bundle directory for the codes our measures need."""
import json, sys, collections, pathlib

WANT = {
    "8480-6": "Systolic BP", "8462-4": "Diastolic BP", "85354-9": "BP panel",
    "4548-4": "HbA1c", "17856-6": "HbA1c (alt)",
    "33914-3": "eGFR MDRD", "48642-3": "eGFR non-black", "48643-1": "eGFR black",
    "62238-1": "eGFR CKD-EPI", "98979-8": "eGFR CKD-EPI 2021", "77147-7": "eGFR",
    "9318-7": "uACR", "14959-1": "Albumin/creat urine", "32294-1": "Albumin/creat ratio",
    "2160-0": "Creatinine serum", "13457-7": "LDL calc", "2089-1": "LDL",
}
d = pathlib.Path(sys.argv[1])
files = sorted(d.glob("*.json"))
obs_codes = collections.Counter(); cond_codes = collections.Counter()
rtypes = collections.Counter(); med_codes = collections.Counter(); proc_codes = collections.Counter()
found = collections.Counter(); ages = []
for f in files[: int(sys.argv[2]) if len(sys.argv) > 2 else 40]:
    b = json.loads(f.read_text())
    for e in b.get("entry", []):
        r = e.get("resource", {}); t = r.get("resourceType"); rtypes[t] += 1
        def codes(res):
            return [c.get("code") for c in (res.get("code", {}).get("coding") or []) if c.get("code")]
        if t == "Observation":
            for c in codes(r):
                obs_codes[c] += 1
                if c in WANT: found[WANT[c]] += 1
            for comp in r.get("component", []):
                for c in (comp.get("code", {}).get("coding") or []):
                    cc = c.get("code")
                    if cc: obs_codes[cc] += 1
                    if cc in WANT: found[WANT[cc]] += 1
        elif t == "Condition":
            for c in codes(r): cond_codes[c] += 1
        elif t == "MedicationRequest":
            for c in (r.get("medicationCodeableConcept", {}).get("coding") or []): med_codes[c.get("code")] += 1
        elif t == "Procedure":
            for c in codes(r): proc_codes[c] += 1
        elif t == "Patient" and r.get("birthDate"): ages.append(r["birthDate"][:4])
print(f"files scanned: {min(len(files), int(sys.argv[2]) if len(sys.argv)>2 else 40)} of {len(files)}")
print("\nresource types:", dict(rtypes.most_common(12)))
print("\n== MEASURE CODES FOUND ==")
for k in ["Systolic BP","Diastolic BP","BP panel","HbA1c","HbA1c (alt)","eGFR MDRD","eGFR non-black","eGFR CKD-EPI","eGFR CKD-EPI 2021","eGFR","uACR","Albumin/creat urine","Albumin/creat ratio","Creatinine serum","LDL calc","LDL"]:
    print(f"  {'FOUND' if found.get(k) else 'MISSING':8} {k:24} {found.get(k,0)}")
print("\ntop observation codes:", dict(obs_codes.most_common(15)))
print("\ntop condition codes:", dict(cond_codes.most_common(12)))
print("\ntop med codes:", dict(med_codes.most_common(8)))
print("\nbirth years:", sorted(ages)[:5], "...", sorted(ages)[-5:] if ages else "")
