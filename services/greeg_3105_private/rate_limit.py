"""Bounded sliding-window limiter for each Render instance.

Limits apply to unauthenticated API traffic before license validation.
Use a provider WAF/shared Redis for fleet-wide quotas across replicas.
Never log raw license keys or device IDs.
"""
from __future__ import annotations

import threading
import time
from collections import deque


class SlidingWindowLimiter:
    def __init__(self, window_seconds: float = 60.0, max_subjects: int = 8192):
        self.window_seconds = window_seconds
        self.max_subjects = max_subjects
        self._buckets: dict[str, deque[float]] = {}
        self._lock = threading.Lock()

    def allow(self, subject: str, limit: int, now: float | None = None) -> bool:
        tick = time.monotonic() if now is None else now
        with self._lock:
            # Opportunistic pruning prevents attackers from filling memory
            # with unbounded distinct key/device identifiers.
            if len(self._buckets) > self.max_subjects // 2:
                for name, observations in list(self._buckets.items()):
                    while observations and observations[0] <= tick - self.window_seconds:
                        observations.popleft()
                    if not observations:
                        del self._buckets[name]
            if subject not in self._buckets and len(self._buckets) >= self.max_subjects:
                return False
            observations = self._buckets.setdefault(subject, deque())
            while observations and observations[0] <= tick - self.window_seconds:
                observations.popleft()
            if len(observations) >= limit:
                return False
            observations.append(tick)
            return True
