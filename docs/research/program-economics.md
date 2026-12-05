# Program economics: what a closed care gap is worth

The machine-readable version of this lives in `tandem/econ/schedules.py`. This file holds
the sourcing, the caveats, and the figures that must **not** be used.

## The headline finding

**Per-gap bounties are real, public, and bimodal.** Confirmed range for one HEDIS/Stars
gap: **$5** (Asuris diabetic eye exam at 1–2 stars) to **$500** (UnitedHealthcare care
coordination measures). Common tier is $10–$100.

**Do not use a single blended per-gap rate.** Screenings pay $10–$48; medication-safety
and complex measures pay $100–$500. UnitedHealthcare pays roughly 50x more for one
closure than for a breast-cancer screening closure. A blended rate would misrank the
worklist, which is the product.

## Blood pressure is where the money is — both sides of the market agree

This independently confirms the measure we chose to lead with.

| Payer | CBP per gap | Relative to its own standard rate |
|---|---|---|
| BCBS Kansas (2025) | **$200** | 2x its standard $100 measure rate |
| UnitedHealthcare (2026) | **$150** | Key Care Opportunity tier |
| Asuris (2024) | $20–$60 | scales with achieved star level |
| HPSM / Stellar (2026) | $30 | but only for moving uncontrolled → controlled; $6 to maintain |

CBP also carries **weight 3** in Star Ratings, and its national average (~81%) sits below
the ~84% needed for 4 stars in 2027 — the lowest average star of the five clinical
measures we considered.

HPSM's outcome tiering is the most interesting design in the set: it pays 5x more for an
actual control improvement than for filling in a missing value, which is the incentive
structure a quality program *should* have.

## Verified schedules

All four are in `tandem/econ/schedules.py` with source URLs.

1. **Asuris Northwest Health** (Cambia/Regence), 2024 MA QIP — **verified from PDF**.
   Per-gap unit price scales with the star level the provider's own rate achieves:
   CBP $20/$20/$40/$50/$60 across 1–5 stars; HbA1c $25→$70; COL $10→$40; EED and KED $5→$30.
   https://beonbrand.getbynder.com/m/78c24abf5faed86/original/QIP-program-overview.pdf
2. **BCBS Kansas**, 2025 Blue MA Stars Incentive — **verified**. Fixed dollars per star gap
   closed: AWV $300, CBP $200, KED $100 (newly added), $100 each for COL, BCS, EED, GSD,
   three medication-adherence measures, statins, TRC. Adherence doubled $50 → $100 in one year.
   https://www.bcbsks.com/latest-news/2025-blue-medicare-advantage-stars-incentive-program
3. **Health Plan of San Mateo** (administered via Stellar Health), 2026 — **verified**.
   One SVU = $1. Pays **per action**, splitting a gap into separately payable steps, so a
   practice is paid for progress even if the gap never closes. KED $32 max, EED $37,
   COL-E $48. Rates rose 20% in June 2025.
   ⚠️ Small county-organized plan on a D-SNP line; **not representative of national carriers.**
4. **UnitedHealthcare**, 2026 MA-PCPi Quality Care Bonus — **single-sourced, not
   re-verified**. Standard closure plus additive "Key Care Opportunity": CBP —/$150,
   KED $10/$150, COL-E $10/$150, EED $10/$250, OMW $100/$250, care-coordination measures
   up to $500. Plus a $100 Complete Care Bonus when all 11 eligible measures are addressed.
   One closure per member per year for most measures.
   **Re-fetch before putting these specific numbers in front of anyone.**
   https://www.uhcprovider.com/en/policies-protocols/medicare-advantage-policies/med-adv-pcpi/med-adv-annual-care-visit-bonus.html

## The star-rating transfer function, and its cliff

**Aetna 2026 MA Quality Incentive Program — verified from the PDF.** Domain 1 PMPM by the
group's own 16-measure Stars composite, with a 1.20x multiplier when annual wellness visit
completion is ≥50%:

| Composite | Base PMPM | With AWV multiplier |
|---|---|---|
| 5.0 | $12.00 | $14.40 |
| 4.5 | $9.50 | $11.40 |
| **4.0** | **$7.00** | **$8.40** |
| **3.9** | **$4.00** | **$4.80** |
| 3.5 | $3.00 | $3.60 |
| 3.4 | $1.75 | $2.10 |
| ≤3.0 | $0.00 | $0.00 |

Plus Domain 2: $1.00 PMPM only if **every** triple-weighted measure individually reaches
4.0 stars — all or nothing.

Aetna's own worked example: composite 3.9, AWV 58% → $4.80 + $1.00 = $5.80 PMPM ×
4,800 member months = **$27,840**.

**The cliff is the point.** Moving 3.9 → 4.0 jumps $4.00 → $7.00 PMPM, a 75% increase.
The payer is passing its own 4-star quality bonus cliff downstream to the practice. That
is the single most compelling economic argument for a tool that closes the marginal gap.

⚠️ **Flag before this goes on a slide:** this PDF is hosted publicly on aetna.com but is
marked "CONFIDENTIAL AND PROPRIETARY." Citing a publicly posted payer document is
defensible, but know the marking is there.
https://www.aetna.com/content/dam/aetna/pdfs/aetnacom/healthcare-professionals/documents-forms/medicare-advantage-quality-incentive-program.pdf

**UnitedHealthcare Performance Point Bonus 2026**, same idea as PMPY, gated: 100+ points →
$400 PMPY; 70–74 → $125; 40–44 → $20; **below 40 → $0**.

## Half-star value

**Verified verbatim, BCG, April 27, 2022:** "moving up from a 3.5- to 4-star rating is
worth an additional **$400 per member per year** on average for MA plans" — "an upside of
$60 million in revenue, for example, for a plan with 150,000 members."
https://www.bcg.com/publications/2022/how-to-secure-strong-medicare-advantage-star-ratings

⚠️ **Do not place BCG's $400 next to KFF's $381 as if they were the same thing.** BCG's
$400 is the *incremental* value of one half-star step; KFF's $381 is the *total*
bonus-attributable uplift per enrollee. The numerical similarity is coincidental. BCG is
also 2022 vintage, predating cut-point tightening and the Tukey change.

## Pass-through to providers: not published, but boundable

No source states what fraction of quality-bonus value plans pass to providers, and a
reliable published figure probably does not exist given how discretionary the structure is.

Derived bounds (our arithmetic on cited inputs, **not** published claims):
- Aetna tops out at $14.40 PMPM = $172.80/member/year ≈ 45% of KFF's $381 — but only at a
  5.0 composite. Aetna's own realistic worked example is $69.60/member/year ≈ 18%.
- UHC's Performance Point Bonus caps at $400 PMPY, which *exceeds* KFF's $381 — so at the
  top tier these programs are evidently funded from rebate/benchmark and MLR effects too,
  not quality bonus alone.

**Base case 15–25%, optimistic ceiling 45%, labelled as derived rather than sourced.**

## Figures that must NOT be used

- **MVP Health Care 2025 QIP** ($100–$500 per gap, $200 OMW, 2.5/5/7.5% thresholds) —
  page 404s, search snippets only. Unverified.
- **BCBSKS "$1,500 maximum per member"** (2024) — snippet, never fetched. Unverified.
- **Carenet "$20M+ per half-star"**, **PA Consulting "nearly 23%"**, a Substack
  "$35.75/$71.50 PMPM" model — none fetched. Unverified.
- **"UnitedHealthcare PATH"** — does not appear to exist under that name. The real program
  is MA-PCPi. An earlier research note suggesting PATH was a false lead.
- **Stellar Health's own per-action dollar claims** — terms page 403s. Note that the HPSM
  figures above are *not* vendor marketing: Stellar administers the platform, but HPSM
  publishes and sets the amounts. The only Stellar-attributable claim found is a vendor
  marketing claim in a Highmark press release (Oct 19, 2022) of "+0.63 MA Stars
  improvement" — self-reported, no control group, no audit. Not credible on its face.
- **CMS MMP quality-withhold schedule** (0/25/50/75/100%) — that is a Medicare-Medicaid
  duals demonstration, and the document states MMPs are **not** eligible for MA quality
  bonus payments. Structural analogue only.
- **MA quality-withhold percentages in provider contracts** — privately negotiated, not
  public. Only the definition at 42 CFR 422.208 is citable.
- **Humana's current per-measure amounts** — not public. Only a 2017 deck (2015 data) is
  retrievable.

## Structural takeaways

1. **Three coexisting payment geometries**, and Aetna and UHC each run two at once:
   (a) ungated per-gap bounty; (b) threshold-gated PMPM/PMPY; (c) star-indexed per-gap
   unit prices.
2. **Rates are escalating fast.** BCBS Nebraska flat $50 (2019) → UHC $10–$500 (2026);
   BCBSKS doubled adherence in one year; HPSM +20% in 2025.
3. **Keep HEDIS gap-closure money and HCC/risk-adjustment money in separate columns.**
   Every plan runs them as separate programs. Watch the emerging cross-link: UHC gates its
   risk-adjustment Superior Bonus on *quality* performance (55+ MA-PCPi points).
