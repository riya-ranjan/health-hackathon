# FDA Clinical Decision Support line

**Status: VERIFIED** against the guidance PDF text.

## The guidance to cite

> "Clinical Decision Support Software — Guidance for Industry and Food and Drug
> Administration Staff. Document issued on **January 29, 2026**. This document
> supersedes 'Clinical Decision Support Software' issued on January 6, 2026."

Docket FDA-2017-D-6569, document GUI01400062.
Landing page: https://www.fda.gov/regulatory-information/search-fda-guidance-documents/clinical-decision-support-software
PDF: https://www.fda.gov/media/109618/download

Cite it **by date**. The commonly-referenced September 2022 guidance is superseded.

## The four criteria (§520(o)(1)(E)), quoted

A software function is excluded from the device definition if it is:

1. "not intended to acquire, process, or analyze a medical image or a signal from an
   in vitro diagnostic device or a pattern or signal from a signal acquisition system";
2. "intended for the purpose of displaying, analyzing, or printing medical information
   about a patient or other medical information (such as peer-reviewed clinical studies
   and clinical practice guidelines)";
3. "intended for the purpose of supporting or providing recommendations to a health care
   professional about prevention, diagnosis, or treatment of a disease or condition";
4. "intended for the purpose of enabling such health care professional to independently
   review the basis for such recommendations ... so that it is not the intent that such
   health care professional rely primarily on any of such recommendations to make a
   clinical diagnosis or treatment decision regarding an individual patient".

## Our provider view is squarely Non-Device CDS

The guidance's own examples under Criterion 4 are near-exact analogues:

> **Example 1:** "Software function that analyzes patient-specific medical information
> (e.g., end stage renal disease (ESRD) diagnosis, lab test results, and patient
> demographics from the patient's medical record) and provides an HCP with a list of
> treatment options for ESRD based on implementation of practice guidelines."

> **Example 3:** "Software function that analyzes a COPD patient's age and average number
> of steps walked per day in order to provide a list of follow-up options for the HCP to
> consider (e.g., office visit, chest CT, spirometry) to evaluate disease progression."

Example 3 combines EHR data with a wearable-derived metric and outputs a list of orders
for a clinician — structurally what Tandem's provider view does. FDA calls it non-device.

## 🔴 The patient view does NOT get this exemption

Quoted verbatim:

> "Software functions that support or provide recommendations to patients or caregivers –
> not HCPs – meet the definition of a device."

The §520(o)(1)(E) exemption runs to recommendations made **to a health care professional**,
full stop. FDA instead applies:

- [General Wellness: Policy for Low Risk Devices](https://www.fda.gov/regulatory-information/search-fda-guidance-documents/general-wellness-policy-low-risk-devices)
- [Policy for Device Software Functions and Mobile Medical Applications](https://www.fda.gov/regulatory-information/search-fda-guidance-documents/policy-device-software-functions-and-mobile-medical-applications)

**Consequence for us:** the patient side must stay in general-wellness / low-risk
territory — engagement, reminders, scheduling, and relaying what the care team already
decided. It must not independently tell a patient which test they need, nor interpret
their readings for them. Our existing rule ("patient-facing output refers to their care
team and never adjusts medication") is the right behaviour, but it is justified by this,
not by 520(o).

## Criterion 4 is a build checklist

FDA recommends four things of a non-device CDS function:

- **(a) State intended use, intended HCP user, and patient population.** And note:
  "FDA does not consider software functions intended for a critical, time-sensitive task
  or decision to meet Criterion 4, because an HCP is unlikely to have sufficient time to
  independently review the basis of the recommendations."
  → Label Tandem explicitly as **panel management / population health, not time-critical,
  not point-of-care acute decision support.** Cheapest compliance win available.
- **(b) Identify the required input medical information**, with plain-language
  instructions, relevance, and data-quality requirements.
- **(c) Plain-language description of algorithm development and validation, and identify
  the practice guidelines being implemented.**
  → This is our "specs are cited data; loading a spec with no `source` fails" rule.
  Surface the measure ID and source URL **in the UI**, not only in the repo.
- **(d) Output must provide** "relevant patient-specific information and other
  knowns/unknowns for consideration (e.g., missing, corrupted, or unexpected input data
  values)".
  → This is our `UNVERIFIABLE` state. **FDA requires it.** Showing "no uACR on file"
  rather than scoring it as closed is a compliance requirement, not just good taste.

Also: the basis must be "presented in a manner that promotes usability and avoids
information overload, including prioritizing the most decision-relevant information and
making additional detail available as appropriate" — which is the ranked worklist with
drill-down.

## Two nuances that changed from the 2022 guidance

**A single recommendation gets enforcement discretion, not automatic device status:**

> "in cases where a software function provides a specific preventive, diagnostic or
> treatment output or directive, the software function fails Criterion 3 ... **If only one
> option is clinically appropriate and the software function otherwise meets all criteria
> under section 520(o)(1)(E), FDA intends to exercise enforcement discretion.**"

So "order a uACR" as the one appropriate action is tolerated. Presenting a list of
options remains the safer design where a list is genuine.

**Home BP ingestion — a risk to keep an eye on.** Criterion 1 excludes analyzing a
"pattern ... from a signal acquisition system," and FDA reads *pattern* as "multiple,
sequential, or repeated measurements of a signal." It carves out:

> "discrete, episodic, or intermittent point-in-time physiological measurements (e.g.,
> routine vital signs obtained at discrete clinical encounters) generally do not, by
> themselves, constitute a pattern."

Individual home readings feeding a measure read as discrete point-in-time values. A
feature that interprets a *continuous stream or trend* to infer clinical status drifts
toward "pattern." Keep home BP as discrete recorded values, not trend interpretation.
(The quote is verified; applying it to home cuffs is our inference, not FDA's explicit
statement.)

## AI/LLM-specific rules: there are none here

The January 2026 CDS guidance mentions AI/ML exactly once, as an acceptable thing to
describe under Criterion 4(c): "e.g., meta-analysis of clinical studies, expert panel,
statistical modeling, AI/ML techniques." **No AI-specific CDS carve-out or extra
requirement appears in this guidance** (verified by full-text search).

**UNVERIFIED / still open:** the separate AI-Enabled Device Software Functions guidance,
Predetermined Change Control Plans, ONC HTI-1 §170.315(b)(11) decision-support
"source attributes," and state laws such as CA AB 3030.
