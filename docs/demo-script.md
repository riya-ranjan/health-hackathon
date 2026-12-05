# Tandem — 3-minute demo

Judging: Impact 30 · AI innovation & technical excellence 30 · Feasibility
(incl. safety/privacy/deployment) 25 · Presentation 15.

A working demo beats slides, so the app is on screen from second 15 to the end.

**Before you start:** `./demo.sh detail` — opens on Jimmy Friesen. Have the simulator
already booted; don't build on stage.

---

## 0:00 – 0:20 · The money is sitting there

> Medicare pays primary care practices bonuses for keeping patients healthy against
> exactly-specified quality measures. Blood pressure controlled. Kidneys checked in
> diabetes. The measures are public, the money is real — and practices leave it on the
> table, because finding which patient needs which test means someone combing an EHR by
> hand.

## 0:20 – 1:10 · The provider side *(swipe back to the panel)*

> This is a 100-patient panel. Blood pressure control is at 62.5%. Kidney evaluation in
> diabetes is at 54.5%.
>
> Here's what's interesting. *(point at KED)* **Every single one of those five kidney
> gaps is the same shape: the blood test was done, the urine test was missed.** That's
> the real-world failure mode — eGFR rides along inside a routine metabolic panel, but
> uACR has to be ordered on purpose. NCQA says fewer than half of diabetics get both.
> Nobody told the engine to look for that pattern. It fell out of the data.

*(tap Jimmy Friesen)*

> Sixty-year-old man. BP 143 over 109, rising for two years. He has stage 3 kidney
> disease — and he's one of the five whose kidney monitoring is half-finished.
>
> Tandem gives the clinician a **draft order**, names the measure it satisfies, and
> requires sign-off. It recommends. It never decides.

## 1:10 – 1:50 · The part that makes it defensible

> Two things we want you to notice.
>
> **First: no language model computed anything on this screen.** Whether he's in the
> denominator, whether the numerator is met, what it's worth — all of that is exactly
> specified by CMS and NCQA, so it's arithmetic over a cited JSON spec. A spec without a
> source URL *fails to load.* The model does four narrow jobs only: rank his gaps,
> phrase the patient language, draft the order text, parse a typed-in reading. All
> constrained rewriting tasks — which is why **this runs on a 3-billion-parameter
> on-device model.** The hard part was never the model's job.
>
> **Second** *(point at the "1 can't verify")* — **a gap we can't verify is never
> reported as closed.** That's not politeness. FDA's January 2026 CDS guidance,
> Criterion 4(d), *requires* surfacing missing input data to stay outside device
> regulation.

## 1:50 – 2:25 · The patient side, and why it's deliberately dumber *(switch to Patient)*

> Same person, his phone. Two things to do. Plain language.
>
> This side is **deliberately more constrained than the provider side, because the law
> is different.** FDA's exemption covers recommendations to a *clinician.* Quote:
> "software functions that support or provide recommendations to patients — not HCPs —
> meet the definition of a device." So the patient side never tells him which test he
> needs. It relays what his care team already decided. We have a **test that scans every
> spec** for prescriptive phrasing, so that can't regress.

*(tap Support)*

> He's earned $70 of a $500 annual cap. **In kind — a cuff and a collection kit, not
> cash.** Paying patients a cut of incentive money is a Beneficiary Inducement problem,
> so this follows the 42 CFR safe harbor: capped, tied to the care plan, never
> conditioned on which doctor he picks. The cap is on screen, not buried in a policy doc.

## 2:25 – 2:50 · What it's worth, honestly

*(swipe back to the panel, scroll to Open gap value)*

> Thirteen open gaps on this panel are worth **$73 to $2,350.**
>
> That's a range, not an estimate, and the range *is* the finding. Blood pressure pays
> six dollars a gap at one plan and two hundred at another. If we blended that into one
> number we'd misrank the worklist — and the worklist is the whole product. Every figure
> names its payer and links its source.

## 2:50 – 3:00 · Close

> Synthetic data throughout. Two measures shipped, not six — Synthea's HbA1c tops out at
> 7.6%, so we documented that instead of faking a gap. Sixty tests.
>
> The measures are public. The money is public. What was missing was the thing that
> turns one into the other.

---

## Questions to expect, and the short answers

**"Is this a medical device?"** The provider side is Non-Device CDS under §520(o)(1)(E);
FDA's Jan 29 2026 guidance has an example that combines EHR data with a wearable step
count to output tests for a clinician — structurally us. The patient side *doesn't* get
that exemption, so we constrained it to General Wellness. We'd rather tell you that than
have you find it.

**"What if the LLM hallucinates a patient's status?"** It can't. It never sees the
decision. Statuses come from the engine; the model only rewrites text that sits on top.
The agent layer has a deterministic fallback for all four tasks and currently runs with
no model at all — the demo you just saw is the fallback path.

**"Why not just use the EHR's built-in registry?"** They exist and they're bad at
ranking: they list everyone who's overdue, not who's worth calling first. Ranking by
realizable value against the actual payer schedule is the contribution.

**"Is the economics real?"** The schedules are, and they're cited. What we don't know —
and say so — is the pass-through fraction from plan to practice, which isn't published.
We bound it at 15–25% and label it derived.

**"Could you get the data?"** Bulk FHIR `$export` is the path, and we verified an
unauthenticated end-to-end export against the SMART reference server. Epic asserts
US Core 6.1.0 today.

**"What's the biggest hole?"** Whether NCQA counts a home BP reading toward MY2026 CBP.
Volume 2 is paywalled and we couldn't confirm it. So provenance is a first-class field
and payer acceptance is a config flag per spec — the engine doesn't assume an answer.
