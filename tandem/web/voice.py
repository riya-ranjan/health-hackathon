"""Text to speech for the coach, proxied so the API key stays on the server.

Three rules shape this module.

The key never reaches the phone. An API key compiled into an iOS app can be
pulled straight out of the bundle, so the app asks this server to speak and the
server holds the credential. Nothing here is sent to the client but audio.

Only the app's own words are spoken. `speak()` refuses anything the caller has
not marked as assistant-authored, so a patient's reported symptoms or readings
are never shipped to a third party for synthesis. The coach reads its own
prompts aloud and nothing else.

And it degrades instead of failing. With no key configured the endpoint returns
a 503 carrying a reason, and the app falls back to on-device speech. A demo
without a key sounds worse; it does not break.
"""
from __future__ import annotations

import json
import os
import pathlib
import urllib.error
import urllib.request

ENDPOINT = "https://api.elevenlabs.io/v1/text-to-speech"

# The repository root, so .env is found however the server was started.
_ENV_FILE = pathlib.Path(__file__).resolve().parents[2] / ".env"


def _load_env_file() -> None:
    """Read .env into the environment without overwriting what is already set.

    Kept deliberately small: no dependency, no export syntax, no interpolation.
    A real key belongs in .env (which is gitignored) rather than in a shell
    history or a commit.
    """
    if not _ENV_FILE.is_file():
        return
    for line in _ENV_FILE.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        name, _, value = line.partition("=")
        name = name.strip()
        value = value.strip().strip('"').strip("'")
        if name and name not in os.environ:
            os.environ[name] = value

# Overridable so a different voice needs no code change.
FALLBACK_VOICE = "21m00Tcm4TlvDq8ikWAM"
FALLBACK_MODEL = "eleven_turbo_v2_5"


def default_voice() -> str:
    _load_env_file()
    return os.environ.get("ELEVENLABS_VOICE_ID", FALLBACK_VOICE)


def default_model() -> str:
    _load_env_file()
    return os.environ.get("ELEVENLABS_MODEL_ID", FALLBACK_MODEL)

# A spoken line is short by construction. This is a guard against a bug or a
# crafted payload turning into a large bill, not a product limit.
MAX_CHARS = 400


class VoiceUnavailable(Exception):
    """Raised with a reason the caller can show the user."""


def api_key() -> str | None:
    _load_env_file()
    key = os.environ.get("ELEVENLABS_API_KEY", "").strip()
    return key or None


def configured() -> bool:
    return api_key() is not None


def speak(text: str, *, assistant_authored: bool, voice_id: str | None = None,
          timeout: float = 12.0) -> bytes:
    """Return mp3 bytes for `text`, or raise VoiceUnavailable with a reason."""
    if not assistant_authored:
        raise VoiceUnavailable(
            "Only assistant-authored text is sent for synthesis. Patient-reported "
            "text is never sent to a third-party service.")

    text = (text or "").strip()
    if not text:
        raise VoiceUnavailable("Nothing to speak.")
    if len(text) > MAX_CHARS:
        raise VoiceUnavailable(f"Line is {len(text)} characters; the limit is {MAX_CHARS}.")

    key = api_key()
    if key is None:
        raise VoiceUnavailable(
            "ELEVENLABS_API_KEY is not set, so the server cannot synthesise speech. "
            "The app falls back to on-device speech.")

    body = json.dumps({
        "text": text,
        "model_id": default_model(),
        "voice_settings": {"stability": 0.5, "similarity_boost": 0.75},
    }).encode()

    request = urllib.request.Request(
        f"{ENDPOINT}/{voice_id or default_voice()}",
        data=body,
        headers={
            "xi-api-key": key,
            "Content-Type": "application/json",
            "Accept": "audio/mpeg",
        },
        method="POST",
    )

    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            audio = response.read()
    except urllib.error.HTTPError as error:
        # The upstream body can carry the key back in an echoed request; read
        # only the status and a short reason, and never log the key itself.
        detail = {400: "the request was rejected", 401: "the API key was rejected",
                  422: "the voice or model id is not valid",
                  429: "the rate limit or quota was reached"}.get(
                      error.code, f"HTTP {error.code}")
        raise VoiceUnavailable(f"Speech service: {detail}.") from None
    except urllib.error.URLError as error:
        raise VoiceUnavailable(f"Speech service unreachable: {error.reason}.") from None

    if not audio:
        raise VoiceUnavailable("Speech service returned no audio.")
    return audio
