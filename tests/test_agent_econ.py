"""Agent layer and reward guardrail tests."""
import pytest

from tandem.agent import NoModel, draft_order, parse_reading, phrase_for_patient, prioritize
from tandem.econ import REWARD_RULES, offer_reward, value_panel
from tandem.measures import GAP, MET, UNVERIFIABLE, Gap, load_specs

SPECS = load_specs()
NONE = NoModel()


class EchoModel:
    name = "test-echo"

    def __init__(self, reply): self.reply = reply

    def complete(self, instruction, text, max_tokens=200): return self.reply


# ---------- prioritize ----------

def test_prioritize_ranks_bp_above_missing_lab():
    bp = Gap("p", "CBP", GAP, "high", detail={"systolic": 150, "diastolic": 95})
    ked = Gap("p", "KED", GAP, "missing uacr")
    order = [r.gap.measure_id for r in prioritize([ked, bp], SPECS)]
    assert order == ["CBP", "KED"]


def test_prioritize_boosts_stage2_and_explains():
    mild = prioritize([Gap("p", "CBP", GAP, "", detail={"systolic": 142, "diastolic": 88})], SPECS)[0]
    bad = prioritize([Gap("p", "CBP", GAP, "", detail={"systolic": 168, "diastolic": 104})], SPECS)[0]
    assert bad.score > mild.score and "stage 2" in bad.why


def test_prioritize_drops_closed_gaps():
    assert prioritize([Gap("p", "CBP", MET, "fine")], SPECS) == []


def test_prioritize_ranks_unverifiable_below_the_same_measure_gap():
    """Within a measure, an actionable gap beats one we can't yet score.

    Across measures it may not: a high-priority outcome measure with no data can
    outrank a low-priority process gap, which is intended.
    """
    unv = Gap("p", "CBP", UNVERIFIABLE, "no reading")
    gap = Gap("p", "CBP", GAP, "150/95", detail={"systolic": 150, "diastolic": 95})
    ranked = prioritize([unv, gap], SPECS)
    assert [r.gap.status for r in ranked] == [GAP, UNVERIFIABLE]
    assert "needs data" in ranked[-1].why


def test_prioritize_weights_are_explicit_across_measures():
    """Cross-measure order comes from the declared URGENCY/type weights, not a model."""
    unv_cbp = prioritize([Gap("p", "CBP", UNVERIFIABLE, "no reading")], SPECS)[0]
    gap_ked = prioritize([Gap("p", "KED", GAP, "missing")], SPECS)[0]
    assert unv_cbp.score > gap_ked.score  # CBP is an outcome + high-priority measure


def test_prioritize_is_deterministic():
    gaps = [Gap("p", "KED", GAP, ""), Gap("p", "CBP", GAP, "", detail={"systolic": 150, "diastolic": 95})]
    assert [r.score for r in prioritize(gaps, SPECS)] == [r.score for r in prioritize(gaps, SPECS)]


# ---------- patient phrasing ----------

def test_phrase_falls_back_to_template_without_a_model():
    g = Gap("p", "KED", GAP, "", detail={"patient_action": "You are due for a urine test."})
    out = phrase_for_patient(g, SPECS["KED"], NONE)
    assert out["text"] == "You are due for a urine test." and not out["is_model_draft"]


def test_phrase_uses_model_and_labels_it_as_draft():
    g = Gap("p", "KED", GAP, "", detail={"patient_action": "You are due for a urine test."})
    out = phrase_for_patient(g, SPECS["KED"], EchoModel("Time for a quick urine test!"))
    assert out["is_model_draft"] and out["source"] == "test-echo"
    assert out["fallback_text"]  # template retained for comparison


def test_phrase_rejects_runaway_model_output():
    g = Gap("p", "KED", GAP, "", detail={"patient_action": "Short template."})
    out = phrase_for_patient(g, SPECS["KED"], EchoModel("x" * 500))
    assert not out["is_model_draft"] and out["text"] == "Short template."


# ---------- order drafting ----------

def test_draft_order_cites_measure_and_requires_signoff():
    g = Gap("p", "KED", GAP, "", action="Order uACR.")
    o = draft_order(g, SPECS["KED"])
    assert o["order_text"] == "Order uACR." and o["requires_clinician_signoff"]
    assert "HEDIS KED" in o["satisfies"] and o["sources"]


# ---------- reading parse ----------

@pytest.mark.parametrize("text,expect", [
    ("128/82", (128, 82)), ("my bp was 130 over 85 this morning", (130, 85)),
    ("BP 142-90 at the pharmacy", (142, 90)), ("118 / 76", (118, 76)),
])
def test_parse_reading_formats(text, expect):
    r = parse_reading(text, NONE)
    assert (r.systolic, r.diastolic) == expect and r.confidence == "high"


@pytest.mark.parametrize("text", ["I feel fine today", "", "my weight is 180"])
def test_parse_reading_declines_when_absent(text):
    r = parse_reading(text, NONE)
    assert r.systolic is None and r.confidence == "none"


@pytest.mark.parametrize("text", ["900/50", "12/8", "80/120"])
def test_parse_reading_rejects_implausible(text):
    """A bad reading entering the record is worse than no reading."""
    assert parse_reading(text, NONE).systolic is None


def test_parse_reading_prefers_model_but_validates_it():
    assert parse_reading("bp was 130 over 85", EchoModel("130/85")).method.startswith("model")
    r = parse_reading("bp was 130 over 85", EchoModel("999/1"))
    assert (r.systolic, r.diastolic) == (130, 85) and r.method == "pattern match"


# ---------- reward guardrail ----------

def test_reward_offered_for_open_gap():
    d = offer_reward("KED", 0.0, gap_is_open=True)
    assert d.allowed and d.value_usd > 0 and d.item


def test_reward_refused_without_open_gap():
    d = offer_reward("KED", 0.0, gap_is_open=False)
    assert not d.allowed and "care plan" in d.reason


def test_reward_refused_at_annual_cap():
    cap = REWARD_RULES["annual_cap_usd_per_patient"]
    d = offer_reward("KED", cap, gap_is_open=True)
    assert not d.allowed and "cap" in d.reason and d.remaining_cap_usd == 0


def test_reward_never_exceeds_remaining_cap():
    cap = REWARD_RULES["annual_cap_usd_per_patient"]
    d = offer_reward("CBP", cap - 21.0, gap_is_open=True)
    assert d.allowed and d.value_usd <= 21.0


def test_reward_rules_stay_locked_down():
    """These flags are the compliance posture; a change here should break a test."""
    assert REWARD_RULES["annual_cap_usd_per_patient"] == 500.0
    assert REWARD_RULES["in_kind_preferred"] is True
    assert REWARD_RULES["must_tie_to_open_gap"] is True
    assert REWARD_RULES["may_condition_on_provider_choice"] is False
    assert REWARD_RULES["cash_equivalents_allowed"] is False
    assert "1001.952(hh)" in REWARD_RULES["citation"]


def test_every_reward_is_in_kind():
    from tandem.econ import REWARD_CATALOG
    assert all(o["kind"] == "in_kind" for opts in REWARD_CATALOG.values() for o in opts)


# ---------- panel economics ----------

def test_panel_value_is_a_range_never_a_point_estimate():
    econ = value_panel({"CBP": 8, "KED": 5})
    # A single number would imply a quote we cannot give. The spread across
    # published payer schedules is wide and that is the honest answer.
    assert econ.low_total_usd < econ.high_total_usd
    assert econ.low_total_usd > 0.0
    assert not hasattr(econ, "total_usd")


def test_every_valued_measure_names_its_payer_and_source():
    econ = value_panel({"CBP": 8, "KED": 5})
    assert len(econ.per_measure) == 2
    for m in econ.per_measure:
        assert m["available"] is True
        assert m["low_payer"] and m["high_payer"]
        assert m["low_source"].startswith("http")
        assert m["high_source"].startswith("http")
        # The per-measure totals must be the per-gap rate times the gap count.
        assert m["low_total"] == m["low_usd"] * m["open_gaps"]
        assert m["high_total"] == m["high_usd"] * m["open_gaps"]


def test_measure_with_no_schedule_is_excluded_not_guessed():
    econ = value_panel({"CBP": 8, "NOSUCH": 4})
    assert "NOSUCH" in econ.measures_without_schedule
    # Its four gaps contribute nothing to either bound.
    cbp_only = value_panel({"CBP": 8})
    assert econ.low_total_usd == cbp_only.low_total_usd
    assert econ.high_total_usd == cbp_only.high_total_usd
    assert any("rather than guessed" in c for c in econ.caveats)


def test_panel_value_scales_with_gap_count():
    one = value_panel({"CBP": 1})
    ten = value_panel({"CBP": 10})
    assert ten.high_total_usd == one.high_total_usd * 10
