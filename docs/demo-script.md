# Tandem — 3-minute demo

Judging: Impact 30 · AI innovation & technical excellence 30 · Feasibility
(incl. safety/privacy/deployment) 25 · Presentation 15.

A working demo beats slides, so the app is on screen from second 15 to the end.

**Before you start:** two things on screen, because the two sides are two programs.

1. `./demo.sh web` — the provider panel in a browser, Jimmy Friesen already selected.
2. `./demo.sh` — the patient app on the simulator, already signed in.

Have both up and the simulator booted. Don't build on stage.

---

## 0:00 – 0:20 · The money is sitting there

> Medicare pays primary care practices bonuses for keeping patients healthy against
> exactly-specified quality measures. Blood pressure controlled. Kidneys checked in
> diabetes. The measures are public, the money is real — and practices leave it on the
> table, because finding which patient needs which test means someone combing an EHR by
> hand.

## 0:20 – 1:05 · The provider side *(browser)*

> A 100-patient panel, five measures, **45 open gaps**. Blood pressure control 62.5%.
> Kidney evaluation 54.5%.
>
> Here's what's interesting. *(point at KED)* **Every one of those five kidney gaps is
> the same shape: the blood test was done, the urine test was missed.** That's the
> real-world failure mode — eGFR rides along in a routine metabolic panel, but uACR has
> to be ordered on purpose. NCQA says fewer than half of diabetics get both. Nobody told
> the engine to look for that. It fell out of the data.

*(tap Jimmy Friesen)*

> Sixty-year-old man. BP 143/109, HbA1c 11.1%, stage 3 kidney disease — and he's one of
> the five whose kidney monitoring is half-finished.

## 1:05 – 1:50 · The agentic layer *(browser, scroll to the plan)*

> This is the part we'd point at. **Every recommendation here is built from this
> patient's own record, and none of it is a model guessing.**
>
> Medicare's new ACCESS model pays for reaching target **or** improving from where the
> patient started. So each gap carries which of those two routes is actually reachable —
> four points from goal is a different conversation from thirty-five.
>
> Then: what happens next. A lab order, a virtual visit, a cuff shipment, a message.
> **Every outward step is blocked on sign-off.** Nothing sends itself.
>
> And it's personalised from coded facts. *(point)* A patient with a transportation
> barrier gets a **mail-in urine kit instead of a lab slip.** Someone whose readings
> already arrive from a device doesn't get shipped another cuff. Someone allergic to
> lisinopril — and two patients here are — gets a plan that **declines to draft an ACE
> inhibitor and says so.** Desk job surfaces the plan's fitness benefit.
>
> **If there's no statin on the record, we draft no prescription at all.** Renewals,
> yes. Starting therapy is the clinician's decision, and the software shouldn't have an
> opinion.

## 1:50 – 2:10 · Why none of this is a model talking

> No language model computed anything you've seen. Denominator, numerator, exclusions,
> the route, the dollar value — all specified by CMS and NCQA, so it's arithmetic over a
> cited JSON spec. **A spec without a source URL fails to load.** The model does four
> narrow jobs: rank, phrase, draft order text, parse a typed reading. Constrained
> rewriting — which is why **this runs on a 3B on-device model.**
>
> *(point at "can't verify")* **A gap we can't verify is never reported as closed.**
> FDA's January 2026 guidance, Criterion 4(d), *requires* surfacing missing data.

## 2:10 – 2:35 · The patient side, deliberately dumber *(switch to the phone)*

> Same person, his phone. Two things to do. Plain language.
>
> Different program, different device. **This side is deliberately more constrained,
> because the law
> is different.** FDA's exemption covers recommendations to a *clinician.* Quote:
> "software functions that support or provide recommendations to patients — not HCPs —
> meet the definition of a device." So the patient side never tells him which test he
> needs. It relays what his care team already decided. We have a **test that scans every
> spec** for prescriptive phrasing, so that can't regress.

*(tap Support)*

> In-kind support against a $500 cap — a cuff and a collection kit, **not cash.** Paying
> patients a cut of incentive money is a Beneficiary Inducement problem, and cash is the
> one thing no safe harbor protects.
>
> So he gets money back the lawful way: **his cost-sharing is waived.** ACCESS offers
> that under a different safe harbor with **no dollar cap at all.** Better for the
> patient than the thing we'd have built if we hadn't read the rule.

## 2:35 – 2:50 · What it's worth, honestly

*(back to the browser, scroll to Open gap value)*

> Thirteen open gaps on this panel are worth **$73 to $2,350.**
>
> That's a range, not an estimate, and the range *is* the finding. Blood pressure pays
> six dollars a gap at one plan and two hundred at another. If we blended that into one
> number we'd misrank the worklist — and the worklist is the whole product. Every figure
> names its payer and links its source.

## 2:50 – 3:00 · Close

> Synthetic data throughout. One caveat we put **in the app**: Synthea can't generate
> poor glycemic control — a bug in its own source — so we synthesised the HbA1c
> distribution, seeded and reproducible, and the app shows that notice. A faked number
> that reads as real is worse than no number. Sixty-eight tests.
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
