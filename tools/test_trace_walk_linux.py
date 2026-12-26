"""Offline checks for the Linux walk sampler. Run with unittest discovery."""
import io
import json
from contextlib import redirect_stdout
from unittest import TestCase

import trace_walk_linux as trace


class WalkTraceTest(TestCase):
    def report(self, rows):
        result = io.StringIO()
        with redirect_stdout(result):
            trace.report({"unix_ms": 300, "frame_ms": 255.672}, rows, [r[0] for r in rows])
        return json.loads(result.getvalue().removeprefix("WALK_SAMPLE "))

    def test_bracketed_deltas_preserve_wall_time(self):
        data = self.report([(44, 1, 12, "R", "", 200, 7, 4),
                            (150, 1, 13, "D", "io_schedule", 205, 8, 4),
                            (301, 1, 13, "R", "", 207, 8, 6)])
        self.assertEqual(data["frame_ms"], 255.672)
        self.assertEqual(data["minor_faults"], 7)
        self.assertEqual(data["major_faults"], 1)
        self.assertEqual(data["cgroup_throttles"], 2)
        self.assertEqual(data["wait_sites"], {"io_schedule": 1})

    def test_missing_quota_and_migration(self):
        data = self.report([(43, 2, 8, "R", "", 0, 0, None),
                            (301, 3, 99, "R", "", 0, 0, None)])
        self.assertNotIn("cgroup_throttles", data)
        self.assertNotIn("cpu_steal_ms", data)
        self.assertEqual(data["major_faults"], 0)

    def test_waits_split_across_catch_up_steps(self):
        frame = dict(unix_ms=300, frame_ms=260, process_ms=5, between_ms=2,
                     physics_callbacks_us=[1000, 3000], physics_gaps_us=[245000],
                     after_physics_ms=4)
        rows = [(41, 1, 0, "R", ""), (48, 1, 0, "S", "futex"),
                (202, 1, 0, "S", "0"), (293, 1, 0, "R", "")]
        phases = trace.phase_samples(frame, rows)
        self.assertEqual([p["samples"] for p in phases], [1, 0, 0, 2, 1, 0])
        self.assertEqual(phases[3]["phase"], "gap")
        self.assertEqual(phases[3]["waits"], {"futex": 1})
        self.assertEqual(sum(p["ms"] for p in phases), 260)

    def test_main_thread_deltas_survive_migration(self):
        data = self.report([(44, 2, 1, "R", "", 0, 0, None, 1000000, 3000),
                            (302, 3, 9, "R", "", 1, 0, None, 9250000, 121003000)])
        self.assertEqual(data["frame_ms"], 255.672)
        self.assertEqual(data["sample_window_ms"], 258)
        self.assertEqual(data["thread_running_ms"], 8.25)
        self.assertEqual(data["thread_queued_ms"], 121)
        self.assertNotIn("cpu_steal_ms", data)

    def test_schedstat_unavailable(self):
        data = self.report([(44, 2, 1, "R", "", 0, 0, None, None, None),
                            (302, 2, 9, "R", "", 1, 0, None, 9250000, 121003000)])
        self.assertNotIn("thread_running_ms", data)
        self.assertNotIn("thread_queued_ms", data)
