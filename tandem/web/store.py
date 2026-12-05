"""A JSON-backed store for the localhost synthetic demo."""
from __future__ import annotations

import json
from copy import deepcopy
from pathlib import Path
from threading import RLock

from .integrations import timestamp

COLLECTIONS = ("appointments", "observations", "coachingSessions")


class DemoStore:
    def __init__(self, path: Path, seed: dict):
        self.path = path
        self.lock = RLock()
        self.data = (
            json.loads(path.read_text()) if path.exists()
            else {**seed, "reviews": {}, "observationHistory": []}
        )
        if not path.exists():
            self._save(self.data)

    def _save(self, data: dict) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        temporary = self.path.with_suffix(".tmp")
        temporary.write_text(json.dumps(data, allow_nan=False, separators=(",", ":")))
        temporary.replace(self.path)
        self.data = data

    def snapshot(self) -> dict:
        with self.lock:
            return deepcopy(self.data)

    def upsert(self, changes: dict, *, overwrite: bool = True) -> int:
        with self.lock:
            next_data = deepcopy(self.data)
            count = 0
            for collection in COLLECTIONS:
                existing = {item["id"]: item for item in self.data[collection]}
                for incoming in changes.get(collection, []):
                    count += 1
                    previous = existing.get(incoming["id"])
                    if previous is not None:
                        if previous == incoming or not overwrite:
                            continue
                        if previous["patientId"] != incoming["patientId"]:
                            raise ValueError("A record ID cannot move between patients")
                        key = "recordedAt" if collection == "observations" else "updatedAt"
                        if previous.get(key) and incoming.get(key) and timestamp(previous[key]) > timestamp(incoming[key]):
                            continue
                        if collection == "observations":
                            next_data["observationHistory"].append(previous)
                    existing[incoming["id"]] = incoming
                next_data[collection] = list(existing.values())
            if next_data != self.data:
                self._save(next_data)
            return count

    def review(self, review_id: str, reviewed: bool) -> str:
        status = "reviewed" if reviewed else "unreviewed"
        with self.lock:
            next_data = deepcopy(self.data)
            next_data["reviews"][review_id] = status
            self._save(next_data)
        return status
