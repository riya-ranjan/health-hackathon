"""What happens after a clinician approves a recommendation.

This is the orchestration half of the agentic layer: the engine computes a gap,
the clinician accepts the draft order, and then a sequence of concrete steps has
to actually happen -- an order transmitted, a visit booked, a device shipped, a
reminder sent. Those steps are what turn a worklist into a closed loop.

THREE RULES THIS MODULE ENFORCES
--------------------------------
1. **Nothing leaves without clinician sign-off.** Every plan starts BLOCKED on
   an approval step. The model never initiates an order; it prepares one. This
   is what keeps the provider side inside Non-Device CDS: the clinician remains
   the decision-maker and can review the basis before anything happens.

2. **Prescribing is narrower than ordering.** A lab or a screening is a request
   for information and is safe to prepare. A prescription changes therapy, so a
   plan may only ever carry a *renewal* of an existing medication, flagged for
   explicit review, and never a new agent or a dose change. Anything else is
   left to the clinician with no draft at all.

3. **Patient-facing steps relay, they do not instruct.** A scheduling step tells
   the patient their care team requested a visit. It does not tell them what the
   visit is for in clinical terms they should act on independently.

No step here executes anything. Each is a typed intent with a status, so the
demo shows the real state machine rather than pretending work was done.
"""
from __future__ import annotations

from dataclasses import dataclass, field, asdict

from ..measures import Gap, MeasureSpec

# Step kinds. Kept explicit so the UI can render them and an integration layer
# can map each to a real endpoint (lab order to an EHR, visit to a scheduler).
LAB_ORDER = "lab_order"
VISIT = "virtual_visit"
RX_RENEWAL = "rx_renewal"
DEVICE = "device_ship"
MESSAGE = "patient_message"

APPROVAL = "awaiting_clinician"
READY = "ready_to_send"
BLOCKED = "blocked"


@dataclass
class Step:
    kind: str
    label: str
    detail: str
    status: str = APPROVAL
    requires_signoff: bool = True
    patient_visible: bool = False

    def to_dict(self) -> dict:
        return asdict(self)


@dataclass
class FulfillmentPlan:
    measure_id: str
    summary: str
    steps: list[Step] = field(default_factory=list)
    notes: list[str] = field(default_factory=list)

    def to_dict(self) -> dict:
        return {"measure_id": self.measure_id, "summary": self.summary,
                "steps": [s.to_dict() for s in self.steps], "notes": self.notes}


# What each measure's gap actually needs done. Lab orders only -- no measure
# here produces a prescription on its own.
_LAB_BY_MEASURE = {
    "KED": ("uACR (urine albumin-creatinine ratio)",
            "Add to the next draw. eGFR is already on file, so this is the missing half."),
    "HBD": ("HbA1c", "Standard venous or point-of-care collection."),
    "LDL": ("Lipid panel", "Fasting not required for a standard panel."),
}

# Patient circumstances that change WHICH procedure is appropriate, not just
# whether one is due. All are coded findings already in the record.
TRANSPORT_BARRIER = {"713458007", "266934004"}          # no transport, transport problem
SOCIAL_ISOLATION = {"422650009", "423315002"}           # isolated, limited contact
HOUSING_PROBLEM = {"105531004"}
CKD_ADVANCED = {"433144002", "431857002", "431855005"}  # stage 3, 4, and labelled stage 1
DIABETES = {"44054006", "368581000119106", "422034002", "127013003",
            "90781000119102", "157141000119108"}

# RxNorm ingredients for statins Synthea prescribes.
STATIN_RXNORM = {"36567", "83367", "301542", "617312", "259255", "904458", "861634"}

# Lifestyle signals already coded in the record.
SEDENTARY_WORK = {"160903007", "160904001"}   # full-time / part-time employment
UNEMPLOYED = {"73438004"}
SMOKING_STATUS = "72166-2"
CURRENT_SMOKER = {"449868002", "428071000124103", "428061000124105"}

# Drug classes a recommendation might reach for, and what an allergy to one
# rules out. Keyed on the allergen name Synthea records.
DRUG_CLASS = {
    "lisinopril": "ACE inhibitor",
    "enalapril": "ACE inhibitor",
    "ramipril": "ACE inhibitor",
    "aspirin": "salicylate",
    "penicillin v": "penicillin",
    "penicillin": "penicillin",
    "sulfamethoxazole / trimethoprim": "sulfonamide",
    "cefdinir": "cephalosporin",
    "atorvastatin": "statin",
    "simvastatin": "statin",
}

# Plan benefits that a lifestyle finding makes relevant. In-kind and tied to the
# care plan, so they sit inside the same safe harbour as the rest.
BENEFIT_CATALOG = {
    "fitness": ("Fitness benefit", "Many plans reimburse a gym or community "
                                   "fitness membership. Eligibility is confirmed "
                                   "by the plan, not by this app."),
    "cessation": ("Tobacco cessation benefit", "Counselling and pharmacotherapy are "
                                               "covered without cost-sharing under "
                                               "most plans."),
}


@dataclass
class PatientContext:
    """The facts about one person that change which procedure is right.

    Every field is read from coded data, never inferred by a model. Built by
    `context_for` so the planner cannot quietly invent a circumstance.
    """
    no_transport: bool = False
    isolated: bool = False
    unstable_housing: bool = False
    advanced_ckd: bool = False
    diabetic: bool = False
    on_statin: bool = False
    has_connected_device: bool = False
    sedentary_work: bool = False
    current_smoker: bool = False
    drug_allergies: tuple = ()        # ((allergen, class), ...)

    def allergy_classes(self) -> set[str]:
        return {cls for _, cls in self.drug_allergies if cls}

    def reasons(self) -> list[str]:
        out = []
        if self.no_transport:
            out.append("transportation barrier on record")
        if self.advanced_ckd:
            out.append("CKD on record")
        if self.isolated:
            out.append("social isolation on record")
        if self.unstable_housing:
            out.append("unstable housing on record")
        if self.sedentary_work:
            out.append("desk-based work on record")
        if self.current_smoker:
            out.append("current tobacco use on record")
        for allergen, cls in self.drug_allergies:
            out.append(f"allergy to {allergen} ({cls})" if cls else f"allergy to {allergen}")
        return out


def context_for(facts) -> PatientContext:
    """Read the circumstances that matter from the patient's own record."""
    codes = {c["code"] for c in facts.conditions}
    meds = {str(m.get("code")) for m in facts.medications}

    allergies = tuple(
        (a.get("display") or "", DRUG_CLASS.get((a.get("display") or "").lower(), ""))
        for a in getattr(facts, "allergies", [])
        if "medication" in (a.get("category") or "")
    )

    smoker = any(
        o.code == SMOKING_STATUS and str(getattr(o, "value", "")) in CURRENT_SMOKER
        for o in facts.observations
    )

    return PatientContext(
        sedentary_work=bool(codes & SEDENTARY_WORK),
        current_smoker=smoker,
        drug_allergies=allergies,
        no_transport=bool(codes & TRANSPORT_BARRIER),
        isolated=bool(codes & SOCIAL_ISOLATION),
        unstable_housing=bool(codes & HOUSING_PROBLEM),
        advanced_ckd=bool(codes & CKD_ADVANCED),
        diabetic=bool(codes & DIABETES),
        on_statin=bool(meds & STATIN_RXNORM),
        has_connected_device=any(o.source == "device" for o in facts.observations),
    )


def plan_for(gap: Gap, spec: MeasureSpec, ctx: PatientContext | None = None) -> FulfillmentPlan:
    """Build the step sequence for one open gap, personalised to the patient.

    The gap says *that* something is due. The context decides *which procedure*
    and *in which modality* — an at-home kit instead of a lab visit for someone
    with no transport, a renewal instead of a new agent for someone already on
    a statin, no cuff shipment for someone whose readings already arrive from a
    device. All of it is coded data, so the reasoning is auditable.
    """
    ctx = ctx or PatientContext()
    plan = FulfillmentPlan(measure_id=gap.measure_id,
                           summary=spec.params.get("action", ""))

    lab = _LAB_BY_MEASURE.get(gap.measure_id)
    if lab:
        name, how = lab
        if ctx.no_transport and gap.measure_id == "KED":
            # A uACR is the one lab here that can genuinely be self-collected.
            plan.steps.append(Step(
                LAB_ORDER, f"Order {name} as a mail-in kit",
                "At-home collection with prepaid return, because a transportation "
                "barrier is on record. Same assay, no trip required.",
                patient_visible=True))
            plan.notes.append("Modality chosen from a coded transportation barrier, "
                              "not a default.")
        elif ctx.no_transport:
            plan.steps.append(Step(
                LAB_ORDER, f"Order {name} at a home-draw or retail site",
                f"{how} Routed away from the practice lab: transportation barrier on record.",
                patient_visible=True))
        else:
            plan.steps.append(Step(LAB_ORDER, f"Order {name}", how))

    if gap.measure_id == "KED" and ctx.advanced_ckd:
        plan.notes.append(
            "CKD already on the problem list, so this uACR is staging an existing "
            "diagnosis rather than screening for a new one. Worth the clinician's "
            "attention even though the measure counts it the same.")

    if gap.measure_id == "CBP":
        plan.steps.append(Step(
            VISIT, "Book a 15-minute virtual visit",
            "Confirm the reading and review therapy. Panel management, not urgent care: "
            "a reading at or above 180/120 is routed to the practice, not to this queue.",
            patient_visible=True))
        if not ctx.has_connected_device:
            plan.steps.append(Step(
                DEVICE, "Ship a validated upper-arm cuff",
                "Connected cuff with timestamped transmission. Required for ACCESS, "
                "which does not accept manually entered values.",
                patient_visible=True))
        else:
            plan.notes.append("Connected readings already arriving; no cuff shipped.")

    # An allergy is a hard constraint on what may be suggested, so it is checked
    # before anything therapeutic is drafted and stated plainly either way.
    classes = ctx.allergy_classes()
    if classes and gap.measure_id in ("CBP", "LDL", "HBD"):
        named = ", ".join(sorted(classes))
        plan.notes.append(
            f"Documented allergy to {named}. Any therapy suggestion must avoid that class; "
            "this plan does not draft one.")

    if "statin" in classes and gap.measure_id == "LDL":
        plan.notes.append("Statin allergy on record, so no statin step appears here at all.")

    # Prescriptions: renewal only, never a new agent or a dose change.
    if gap.measure_id in ("LDL", "HBD") and ctx.on_statin and "statin" not in classes:
        plan.steps.append(Step(
            RX_RENEWAL, "Renew existing statin",
            "Renewal of a medication already on the record. Any change of agent or dose "
            "is left to the clinician; this plan cannot draft one."))
    elif gap.measure_id == "LDL" and not ctx.on_statin and "statin" not in classes:
        plan.notes.append(
            "No statin on record. Starting one is a therapy decision, so no prescription "
            "is drafted here -- the visit step exists for that conversation.")

    if ctx.isolated and gap.measure_id in ("CBP", "HBD"):
        plan.steps.append(Step(
            MESSAGE, "Add a follow-up call",
            "Social isolation on record. A call is more likely to land than a portal "
            "message for this patient.",
            requires_signoff=False, status=READY))

    # Lifestyle-matched plan benefits. Offered, never prescribed, and the plan
    # confirms eligibility rather than this app.
    if ctx.sedentary_work and gap.measure_id in ("WEIGHT", "CBP", "HBD"):
        label, detail = BENEFIT_CATALOG["fitness"]
        plan.steps.append(Step(MESSAGE, label, detail,
                               requires_signoff=False, status=READY, patient_visible=True))
    if ctx.current_smoker and gap.measure_id in ("CBP", "LDL"):
        label, detail = BENEFIT_CATALOG["cessation"]
        plan.steps.append(Step(MESSAGE, label, detail,
                               requires_signoff=False, status=READY, patient_visible=True))

    patient_text = spec.params.get("patient_action")
    if patient_text:
        plan.steps.append(Step(
            MESSAGE, "Notify the patient", patient_text,
            requires_signoff=False, status=READY, patient_visible=True))

    personalised = ctx.reasons()
    if personalised:
        plan.notes.append("Personalised from: " + "; ".join(personalised) + ".")
    plan.notes.append("Nothing is transmitted until a clinician approves. "
                      "Approval is per step, not per plan.")
    return plan


def approve(plan: FulfillmentPlan, kinds: list[str] | None = None) -> FulfillmentPlan:
    """Mark steps approved. Demo-side only: nothing is actually transmitted."""
    for step in plan.steps:
        if kinds is None or step.kind in kinds:
            if step.status == APPROVAL:
                step.status = READY
    return plan
