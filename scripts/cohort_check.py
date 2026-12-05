"""How many Synthea patients land in each measure denominator?"""
import json, sys, collections, pathlib, datetime

DM = {"44054006", "368581000119106", "422034002", "127013003", "90781000119102", "157141000119108"}
HTN = {"59621000", "1201005", "38341003"}
CKD = {"431855005","431856006","433144002","46177005","161665007","236434000","714152005","90688005","723190009"}
NAMES = {}
d = pathlib.Path(sys.argv[1])
rows = []
for f in sorted(d.glob("*.json")):
    b = json.loads(f.read_text())
    pt = None; conds = set(); cnames = {}; obs = collections.defaultdict(list); encs = 0
    for e in b.get("entry", []):
        r = e.get("resource", {}); t = r.get("resourceType")
        if t == "Patient": pt = r
        elif t == "Condition":
            for c in (r.get("code", {}).get("coding") or []):
                if c.get("code"):
                    conds.add(c["code"]); cnames[c["code"]] = c.get("display","")
        elif t == "Encounter": encs += 1
        elif t == "Observation":
            eff = r.get("effectiveDateTime","")
            for c in (r.get("code",{}).get("coding") or []):
                if c.get("code"): obs[c["code"]].append(eff)
            for comp in r.get("component", []):
                for c in (comp.get("code",{}).get("coding") or []):
                    if c.get("code"): obs[c["code"]].append(eff)
    if not pt: continue
    NAMES.update(cnames)
    by = int(pt.get("birthDate","1900")[:4]); age = 2026 - by
    dead = "deceasedDateTime" in pt
    rows.append(dict(age=age, dead=dead, dm=bool(conds & DM), htn=bool(conds & HTN), ckd=bool(conds & CKD),
                     bp=len(obs.get("8480-6",[])), a1c=len(obs.get("4548-4",[])),
                     egfr=len(obs.get("33914-3",[])), uacr=len(obs.get("14959-1",[])), encs=encs,
                     last_bp=max(obs.get("8480-6",[""]) or [""])))
alive = [r for r in rows if not r["dead"]]
print(f"patients: {len(rows)}  alive: {len(alive)}")
def n(pred, pool=alive): return sum(1 for r in pool if pred(r))
print(f"\nage 18-85 alive: {n(lambda r: 18<=r['age']<=85)}")
print(f"  diabetes:     {n(lambda r: r['dm'] and 18<=r['age']<=75)}  (18-75, for A1c/BP-diabetes)")
print(f"  hypertension: {n(lambda r: r['htn'] and 18<=r['age']<=85)}  (18-85, for CBP)")
print(f"  diabetes 18-85 (KED): {n(lambda r: r['dm'] and 18<=r['age']<=85)}")
print(f"  CKD dx:       {n(lambda r: r['ckd'])}")
print(f"  age 45-75 (colorectal): {n(lambda r: 45<=r['age']<=75)}")
htn = [r for r in alive if r['htn'] and 18<=r['age']<=85]
dm  = [r for r in alive if r['dm'] and 18<=r['age']<=85]
print(f"\nHTN patients with >=1 BP reading: {sum(1 for r in htn if r['bp'])} / {len(htn)}")
print(f"DM patients with >=1 eGFR: {sum(1 for r in dm if r['egfr'])} / {len(dm)}")
print(f"DM patients with >=1 uACR: {sum(1 for r in dm if r['uacr'])} / {len(dm)}  <-- KED needs BOTH")
print(f"DM patients with >=1 A1c:  {sum(1 for r in dm if r['a1c'])} / {len(dm)}")
print(f"\nmost recent BP dates (sample): {sorted([r['last_bp'] for r in htn if r['last_bp']])[-6:]}")
print("\ndiabetes/htn condition displays seen:")
for c in sorted(DM|HTN|CKD):
    if c in NAMES: print(f"  {c}: {NAMES[c]}")
