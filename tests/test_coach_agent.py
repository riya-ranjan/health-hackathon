import json

from tandem.agent.coach import run_coach


class MockBackend:
    name = "test"

    def __init__(self, *answers):
        self.answers = iter(answers)
        self.rounds = []

    def chat(self, messages, tools):
        self.rounds.append((list(messages), tools))
        return next(self.answers)

    def complete(self, *args, **kwargs):
        raise AssertionError("The agent must use structured tool calling")


def call(name, **arguments):
    return {"id": name, "type": "function",
            "function": {"name": name, "arguments": json.dumps(arguments)}}


def test_agent_drafts_booking_reading_review_and_relays_approved_plan():
    text = "My BP was 128/82. Please book a visit, show my goal and ask my clinician to review."
    backend = MockBackend({"tool_calls": [
        call("log_reading", category="blood_pressure", value=128, value2=82, text="My BP was 128/82"),
        call("book_visit"), call("get_care_plan"), call("request_clinician_review"),
    ]}, {"content": "Test treatment advice must never be shown"})
    response = run_coach(backend, [{"role": "user", "content": text}], 30)
    assert response["mode"] == "openai"
    assert response["tool_calls"] == ["log_reading", "book_visit", "get_care_plan", "request_clinician_review"]
    assert response["proposed_observations"] == [
        {"category": "blood_pressure", "value": 128, "value2": 82, "text": "My BP was 128/82"}
    ]
    assert "until you confirm" in response["reply"]
    assert "30 minutes" in response["reply"]
    assert "Test treatment advice" not in response["reply"]
    assert json.loads(backend.rounds[1][0][-1]["content"]) == {"status": "patient_confirmation_required"}


def test_agent_tool_round_limit_and_unsupported_or_invented_values():
    tools = {"tool_calls": [
        call("log_reading", category="blood_pressure", value=180, value2=100, text="128/82"),
        call("log_reading", category="exercise", value=30, text="30 minutes"),
        call("change_care_plan"),
    ]}
    backend = MockBackend(tools, tools, tools)
    response = run_coach(backend, [{"role": "user", "content": "128/82. I did not walk for 30 minutes."}], None)
    assert len(backend.rounds) == 3
    assert response["tool_calls"] == []
    assert response["proposed_observations"] == []


def test_agent_falls_back_without_key_or_first_response():
    turns = [{"role": "user", "content": "I walked for 15 minutes"}]
    assert run_coach(None, turns, None) == {"mode": "mock"}
    assert run_coach(MockBackend(None), turns, None) == {"mode": "mock"}
