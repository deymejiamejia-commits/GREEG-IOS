"""No credentials, device identifiers or request bodies in rate-limit buckets."""
from __future__ import annotations
import unittest
from services.greeg_3105_private.rate_limit import SlidingWindowLimiter


class ProtectedRateLimitingTests(unittest.TestCase):
    def test_rejects_after_limit_and_recovers_after_window(self):
        limit = SlidingWindowLimiter(window_seconds=60)
        self.assertTrue(limit.allow("key:hash", limit=2, now=100))
        self.assertTrue(limit.allow("key:hash", limit=2, now=101))
        self.assertFalse(limit.allow("key:hash", limit=2, now=102))
        self.assertTrue(limit.allow("key:hash", limit=2, now=161))

    def test_bounded_memory_and_separate_subjects(self):
        limit = SlidingWindowLimiter(window_seconds=60, max_subjects=2)
        self.assertTrue(limit.allow("first", limit=2, now=0))
        self.assertTrue(limit.allow("second", limit=2, now=0))
        self.assertFalse(limit.allow("third", limit=2, now=1))
        self.assertTrue(limit.allow("third", limit=2, now=61))


if __name__ == "__main__":
    unittest.main()
