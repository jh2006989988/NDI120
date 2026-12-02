import unittest
from receive_probe import summarize


def rows(fps, seconds=10, advertised=120):
    return [{"elapsed_s": i / fps, "pts100ns": round(i * 10_000_000 / fps),
             "sequence": i + 1, "advertised_rate_n": advertised}
            for i in range(round(fps * seconds))]


class ThroughputTests(unittest.TestCase):
    def test_real_120_passes(self):
        self.assertEqual(summarize(rows(120), duration=10, target=120)["result"], "PASS")

    def test_60_advertised_as_120_fails(self):
        result = summarize(rows(60), duration=10, target=120)
        self.assertEqual(result["result"], "FAIL")
        self.assertEqual(result["received_fps"], 60)

    def test_repeated_timestamps_fail_even_at_120_arrivals(self):
        frames = rows(120)
        for i in range(1, len(frames), 2):
            frames[i]["pts100ns"] = frames[i - 1]["pts100ns"]
        self.assertEqual(summarize(frames, duration=10, target=120)["result"], "FAIL")

    def test_a_stopped_stream_is_not_reported_as_120(self):
        self.assertEqual(summarize(rows(120, 2), duration=10, target=120)["result"], "FAIL")

    def test_missing_metadata_is_unverified(self):
        frames = rows(120)
        for frame in frames:
            frame["sequence"] = ""
        self.assertEqual(summarize(frames, duration=10, target=120)["result"], "FAIL")

    def test_sequence_restart_is_rejected(self):
        frames = rows(120)
        for i, frame in enumerate(frames[600:]):
            frame["sequence"] = i + 1
        self.assertEqual(summarize(frames, duration=10, target=120)["result"], "FAIL")

    def test_no_video_is_a_failure(self):
        self.assertEqual(summarize([], duration=10, target=120)["result"], "FAIL")


if __name__ == "__main__":
    unittest.main()
