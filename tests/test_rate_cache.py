"""Pruebas sin llamadas a Games Kinbo ni consumo de cuota."""
import asyncio
import os
import unittest
from unittest.mock import AsyncMock, patch

import httpx
import main


def example_profile():
    return {
        "success": True,
        "uid": "2033719139",
        "nickname": "Jugador",
        "region": "US",
        "clothes": [205000070, 211000754],
        "slots": {"shoes": 205000070, "head": 211000754},
        "error": None,
    }


class QuotaSafetyTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.api_key = patch.dict(os.environ, {"GAMESKINBO_API_KEY": "nonsecret-test-placeholder"})
        self.api_key.start()
        main._profile_cache.clear()
        main._inflight.clear()
        main._next_provider_request_at = 0
        main._provider_pause_until = 0
        main._provider_pause_reason = "rate"

    async def asyncTearDown(self):
        self.api_key.stop()

    async def test_repeated_uid_reuses_verified_cache(self):
        with patch.object(main, "fetch_region", new_callable=AsyncMock) as fetch:
            fetch.return_value = (example_profile(), "", 200, 0, "ok")
            first = await main._player_impl("2033719139", "AUTO")
            second = await main._player_impl("2033719139", "AUTO")
        self.assertTrue(first["success"])
        self.assertEqual(second["uid"], "2033719139")
        self.assertTrue(second["cached"])
        self.assertEqual(fetch.await_count, 1)

    async def test_simultaneous_uid_requests_share_one_upstream_call(self):
        async def slow(*_args):
            await asyncio.sleep(0.03)
            return example_profile(), "", 200, 0, "ok"

        with patch.object(main, "fetch_region", side_effect=slow) as fetch:
            results = await asyncio.gather(
                main._player_impl("2033719139", "US"),
                main._player_impl("2033719139", "US"),
                main._player_impl("2033719139", "US"))
        self.assertEqual(fetch.await_count, 1)
        self.assertTrue(all(result["success"] for result in results))

    async def test_429_has_retry_after_and_prevents_new_provider_request(self):
        with patch.object(main, "fetch_region", new_callable=AsyncMock) as fetch:
            fetch.return_value = (None, "Games Kinbo HTTP 429", 429, 180, "rate")
            first = await main._player_impl("2033719139", "US")
            second = await main._player_impl("2033719139", "US")
            third = await main._player_impl("2033719140", "US")
        self.assertEqual(first.status_code, 429)
        self.assertEqual(second.status_code, 429)
        self.assertEqual(third.status_code, 429)
        self.assertGreaterEqual(int(first.headers["Retry-After"]), 1)
        self.assertEqual(fetch.await_count, 1)

    async def test_single_provider_spacing_applies_across_uids(self):
        with patch.object(main, "fetch_region", new_callable=AsyncMock) as fetch:
            fetch.return_value = (example_profile(), "", 200, 0, "ok")
            first = await main._player_impl("2033719139", "US")
            second = await main._player_impl("2033719140", "US")
        self.assertTrue(first["success"])
        self.assertEqual(second.status_code, 429)
        self.assertEqual(fetch.await_count, 1)

    async def test_invalid_uid_does_not_consume_provider_quota(self):
        with patch.object(main, "fetch_region", new_callable=AsyncMock) as fetch:
            response = await main._player_impl("abc", "AUTO")
        self.assertEqual(response.status_code, 400)
        fetch.assert_not_awaited()

    def test_quota_vs_temporary_rate_limit(self):
        quota = httpx.Response(429, json={
            "error": "API limit exceeded. Please upgrade your plan.",
            "used": 50, "limit": 50})
        temporary = httpx.Response(429, json={
            "error": "Rate limit exceeded. Please slow down."})
        self.assertTrue(main.quota_exhausted(quota))
        self.assertFalse(main.quota_exhausted(temporary))
        self.assertEqual(main.retry_after_seconds("120", 180), 120)
        self.assertEqual(main.retry_after_seconds(None, 180), 180)


if __name__ == "__main__":
    unittest.main()
