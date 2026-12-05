"""CLI:
  tandem normalize <bundle_dir> [-o data/panel/panel.json]   FHIR bundles -> panel
  tandem gaps [--panel ...] [--as-of YYYY-MM-DD]             print panel gap summary
  tandem payload [-o web/payload.json]                       build the UI payload
  tandem serve                                              run the clinician web demo
"""
from __future__ import annotations

import argparse
import json
import sys
from collections import Counter
from datetime import date


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(prog="tandem")
    sub = p.add_subparsers(dest="cmd", required=True)

    n = sub.add_parser("normalize", help="FHIR bundle dir -> compact panel JSON")
    n.add_argument("bundle_dir")
    n.add_argument("-o", "--out", default="data/panel/panel.json")
    n.add_argument("--limit", type=int)

    g = sub.add_parser("gaps", help="Summarize care gaps across the panel")
    g.add_argument("--panel", default="data/panel/panel.json")
    g.add_argument("--as-of", default=date.today().isoformat())
    g.add_argument("--measure")

    y = sub.add_parser("payload", help="Build the UI payload JSON")
    y.add_argument("--panel", default="data/panel/panel.json")
    y.add_argument("-o", "--out", default="web/payload.json")
    y.add_argument("--as-of", default=date.today().isoformat())
    s = sub.add_parser("serve", help="Run the synthetic clinician web demo")
    s.add_argument("--panel", default="data/panel/panel.json")
    s.add_argument("--as-of", default=date.today().isoformat())

    args = p.parse_args(argv)

    if args.cmd == "normalize":
        from .fhir import load_panel_from_bundles, save_panel
        panel = load_panel_from_bundles(args.bundle_dir, args.limit)
        out = save_panel(panel, args.out)
        print(f"Wrote {out} ({len(panel)} patients)")
        return 0

    if args.cmd == "gaps":
        from .fhir import load_panel
        from .measures import GAP, UNVERIFIABLE, MeasureEngine
        as_of = date.fromisoformat(args.as_of)
        panel = load_panel(args.panel)
        engine = MeasureEngine()
        results = engine.evaluate_panel(panel, as_of)
        by_id = {x.id: x for x in panel}
        for mid in engine.specs:
            if args.measure and mid != args.measure:
                continue
            c = Counter(gp.status for gaps in results.values() for gp in gaps if gp.measure_id == mid)
            denom = c["met"] + c["gap"] + c["unverifiable"]
            rate = f"{100*c['met']/denom:.1f}%" if denom else "n/a"
            print(f"\n{mid}  rate {rate}  (met {c['met']}, gap {c['gap']}, "
                  f"unverifiable {c['unverifiable']}, excluded {c['excluded']}, "
                  f"not eligible {c['not_eligible']})")
            for gaps in results.values():
                for gp in gaps:
                    if gp.measure_id == mid and gp.status in (GAP, UNVERIFIABLE):
                        print(f"   [{gp.status:12}] {by_id[gp.patient_id].name:26} {gp.reason[:95]}")
        return 0

    if args.cmd == "payload":
        from .api.payload import write_payload
        out = write_payload(args.panel, args.out, date.fromisoformat(args.as_of))
        size = out.stat().st_size / 1e6
        data = json.loads(out.read_text())
        print(f"Wrote {out} ({size:.2f} MB)  worklist={len(data['worklist'])} "
              f"patients={len(data['patients'])} backend={data['model_backend']}")
        return 0

    if args.cmd == "serve":
        from .web.server import serve
        serve(args.panel, date.fromisoformat(args.as_of))
        return 0

    return 1


if __name__ == "__main__":
    sys.exit(main())
