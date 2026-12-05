import shutil
import subprocess
import sys
from pathlib import Path

import pytest


@pytest.mark.skipif(sys.platform != "darwin" or not shutil.which("swiftc"),
                    reason="Requires the macOS Swift toolchain used by Tandem iOS")
def test_native_coach_capture_storage_and_export(tmp_path):
    root = Path(__file__).resolve().parents[1]
    sources = root / "ios" / "Tandem"
    executable = tmp_path / "coach-tests"
    subprocess.run([
        "swiftc", "-parse-as-library",
        *(str(sources / name) for name in (
            "CoachCheckIn.swift", "CoachLanguage.swift", "CoachObservationSink.swift",
        )),
        str(root / "tests" / "coach_check_in.swift"),
        "-o", str(executable),
    ], cwd=root, check=True, capture_output=True, text=True)
    result = subprocess.run([str(executable), str(tmp_path)], check=True,
                            capture_output=True, text=True)
    assert "Coach capture, correction, goal and export passed" in result.stdout
