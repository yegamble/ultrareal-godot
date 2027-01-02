"""Offline checks for the Linux walk sampler. Run with unittest discovery."""
import io
import json
import os
import sys
from contextlib import redirect_stderr, redirect_stdout
from unittest import TestCase, skipUnless
from unittest.mock import patch

import trace_walk_linux as trace


class WalkTraceTest(TestCase):
    def test_ipc_selects_only_the_high_walk(self):
        self.assertEqual(trace.parse_args(["--ipc"]).test, "test_sim_frametime:test_ipc_frametime_walk_people")
        self.assertEqual(trace.parse_args([]).test, "frametime_walk_laptop")
        self.assertEqual(trace.parse_args(["--minute"]).test, "frametime_walk_laptop")
        self.assertEqual(trace.parse_args(["--minute", "--crowd"]).test, "test_cpu_cost_50_and_128_people")
        for other in ("--minute", "--crowd"):
            with self.subTest(other=other), redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as err:
                trace.parse_args([other, "--ipc"])
            self.assertEqual(err.exception.code, 2)

    def test_high_selects_the_two_transport_walks_without_changing_duration(self):
        self.assertEqual(trace.parse_args(["--high"]).test, "frametime_walk_people")
        for other in ("--minute", "--crowd", "--ipc"):
            with self.subTest(other=other), redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                trace.parse_args(["--high", other])

    def test_flight_retains_peak_without_a_slow_frame_list(self):
        args = trace.parse_args(["--flight"])
        self.assertEqual(args.test, "frametime_suburb_flight")
        self.assertEqual(args.expected, 2)
        for other in ("--minute", "--high", "--crowd", "--ipc"):
            with self.subTest(other=other), redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                trace.parse_args(["--flight", other])
        frame = {"frame": 9, "frame_ms": 20, "unix_ms": 120, "process_ms": 5,
                 "between_ms": 3, "physics_callbacks_us": [500, 1000], "physics_gaps_us": [9000],
                 "after_physics_ms": 1.5}
        flight = {"transport": "native", "preset": "Low", "longest": frame}
        times = [99, 110, 121]
        rows = [(t, 0, 0, "R", "", 0, 0, None) for t in times]
        with redirect_stdout(io.StringIO()) as output:
            self.assertFalse(trace.report_walk(flight, rows[:-1], times[:-1]))
            self.assertTrue(trace.report_walk(flight, rows, times))
        data = json.loads(output.getvalue().removeprefix("WALK_SAMPLE "))
        self.assertEqual([(p["phase"], p["ms"]) for p in data["phases"]],
                         [("process", 5), ("between", 3), ("callbacks", 0.5),
                          ("gap", 9), ("callbacks", 1), ("after", 1.5)])

    def test_same_frame_number_needs_separate_high_walk_samples(self):
        peak = {"frame": 3, "unix_ms": 52, "frame_ms": 10}
        walk = {"preset": "High", "transport": "ipc", "longest": peak, "slow_frames": [peak]}
        native = dict(walk, transport="native", longest=dict(peak, unix_ms=120), slow_frames=[])
        times = [40, 55, 115, 124]
        rows = [(t, 0, 0, "R", "", 0, 0, None) for t in times]
        with redirect_stdout(io.StringIO()) as result:
            self.assertTrue(trace.report_walk(walk, rows[:-1], times[:-1]))
            self.assertFalse(trace.report_walk(native, rows[:-1], times[:-1]))
            self.assertTrue(trace.report_walk(native, rows, times))
        data = [json.loads(line.removeprefix("WALK_SAMPLE ")) for line in result.getvalue().splitlines()]
        self.assertEqual([(x["transport"], x["preset"], x["frame"]) for x in data],
                         [("ipc", "High", 3), ("native", "High", 3)])

    def report(self, rows, **extra):
        result = io.StringIO()
        with redirect_stdout(result):
            trace.report(dict(unix_ms=300, frame_ms=255.672, **extra), rows, [r[0] for r in rows])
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
        self.assertNotIn("max_sample_gap", data)

    def test_counter_intervals_preserve_late_accounting_and_brackets(self):
        rows = [(43, 1, 20, "R", "", 0, 0, None, 1000000, 0, 42),
                (50, 1, 20, "R", "", 0, 0, None, 2000000, 0, 47),
                (290, 1, 20, "R", "", 0, 0, None, 2000000, 0, 285),
                (305, 1, 24, "R", "", 0, 0, None, 26000000, 500000, 299)]
        with patch.object(os, "sysconf", return_value=100):
            parts = self.report(rows)["counter_intervals"]
        self.assertEqual([p["cpu_steal_ms"] for p in parts], [0, 0, 40])
        self.assertAlmostEqual(parts[0]["begin_ms"], -1.328)
        self.assertAlmostEqual(parts[-1]["read_start_ms"], 254.672)
        self.assertAlmostEqual(parts[-1]["end_ms"], 260.672)
        self.assertEqual(parts[-1]["thread_running_ms"], 24)
        self.assertEqual(parts[-1]["thread_queued_ms"], 0.5)

    def test_counter_intervals_skip_migration_reset_and_missing_values(self):
        rows = [(42, 0, 1, "R", "", 0, 0, None, 1000000, None),
                (50, 1, 25, "R", "", 0, 0, None, 2000000, 0),
                (120, 1, 21, "R", "", 0, 0, None, 1000000, 0),
                (305, 1, 21, "R", "", 0, 0, None)]
        a, b, c = self.report(rows)["counter_intervals"]
        self.assertNotIn("cpu_steal_ms", a)
        self.assertEqual(a["thread_running_ms"], 1)
        self.assertNotIn("thread_queued_ms", a)
        self.assertNotIn("cpu_steal_ms", b)
        self.assertNotIn("thread_running_ms", b)
        self.assertEqual(c["cpu_steal_ms"], 0)
        self.assertNotIn("read_start_ms", c)
        self.assertNotIn("thread_running_ms", c)

    def test_sample_gap_spans_both_frame_boundaries(self):
        # One 280 ms gap brackets the entire [44.328, 300] frame. Move the
        # start of the second read to either side of each frame boundary.
        for start, overlap in [(42, 255.672), (295, 5), (310, 0)]:
            with self.subTest(start=start):
                data = self.report([(40, 1, 0, "R", "", 0, 0, None, None, None, 39),
                                    (320, 1, 0, "R", "", 0, 0, None, None, None, start)])
                self.assertEqual(data["max_sample_gap_ms"], 280)
                gap = data["max_sample_gap"]
                self.assertEqual(gap["between_reads_ms"], start - 40)
                self.assertEqual(gap["read_ms"], 320 - start)
                self.assertAlmostEqual(gap["read_overlap_ms"], overlap)
                self.assertAlmostEqual(gap["between_reads_overlap_ms"], 255.672 - overlap)

    def test_sample_gap_uses_resident_interval(self):
        # The largest frame gap ends before this resident's [100, 200) update.
        rows = [(0, 1, 0, "R", "", 0, 0, None, None, None, 0),
                (95, 1, 0, "R", "", 0, 0, None, None, None, 93),
                (165, 1, 0, "R", "", 0, 0, None, None, None, 105),
                (210, 1, 0, "R", "", 0, 0, None, None, None, 206),
                (301, 1, 0, "R", "", 0, 0, None, None, None, 300)]
        resident = dict(start_us=55672, drive_us=60000, pose_us=10000, prep_us=20000, write_us=10000)
        data = self.report(rows, crowd_resident=resident)
        self.assertEqual(data["max_sample_gap_ms"], 95)
        self.assertEqual(data["max_sample_gap"]["read_ms"], 2)
        gap = data["resident_window"]["max_sample_gap"]
        self.assertEqual(gap["read_overlap_ms"], 60)
        self.assertAlmostEqual(gap["between_reads_overlap_ms"], 5)

    def test_missing_quota_and_migration(self):
        data = self.report([(43, 2, 8, "R", "", 0, 0, None),
                            (301, 3, 99, "R", "", 0, 0, None)])
        self.assertNotIn("cgroup_throttles", data)
        self.assertNotIn("cpu_steal_ms", data)
        self.assertEqual(data["major_faults"], 0)

    @skipUnless(sys.platform == "linux", "uses procfs")
    def test_sampler_stage_times_are_not_game_counters(self):
        # No observation ends inside the 100–200 ms resident. The sampling
        # thread spent 3 ms of CPU time on a 160 ms wall-clock read.
        clocks = [(95, 0), (97, 1000000), (99, 2000000),
                  (259, 5000000), (260, 6000000)]
        with patch.object(trace, "read_clock", side_effect=clocks):
            row = trace.sample(os.getpid(), None)
        rows = [(44, 1, 0, "R", "", 0, 0, None), row, (301, 1, 0, "R", "", 0, 0, None)]
        resident = dict(start_us=55672, drive_us=60000, pose_us=10000, prep_us=20000, write_us=10000)
        data = self.report(rows, crowd_resident=resident)
        self.assertEqual(data["resident_window"], {"interior_samples": 0})
        self.assertEqual(data["resident_gap"]["coverage"], "during_read")
        gap = data["resident_gap"]["max_sample_gap"]
        stages = gap["sampler_stages"]
        self.assertEqual(stages["cgroup"], dict(wall_ms=160, sampler_cpu_ms=3, overlap_ms=100))
        self.assertEqual(sum(x["wall_ms"] for x in stages.values()), gap["read_ms"])
        self.assertEqual(sum(x["overlap_ms"] for x in stages.values()), gap["read_overlap_ms"])
        self.assertEqual(data["max_sample_gap"]["sampler_stages"]["cgroup"]["overlap_ms"], 160)

    def test_unsampled_resident_distinguishes_one_read_from_time_between_reads(self):
        # No observation completes inside [100, 200). An observation at 200
        # brackets the end but does not supply a game state for the update.
        resident = dict(start_us=55672, drive_us=60000, pose_us=10000, prep_us=20000, write_us=10000)
        row = (200, 1, 0, "S", "futex", 2, 0, None, 90000000, 10000000)
        for start, expected in [(100, "during_read"), (100.001, "crossing_read_start"),
                                (200, "between_reads"), (39, "unknown"), (None, "unknown")]:
            with self.subTest(start=start):
                rows = [(40, 1, 0, "R", "", 0, 0, None, 0, 0),
                        row if start is None else row + (start,),
                        (301, 1, 0, "R", "", 3, 0, None, 91000000, 10000000)]
                data = self.report(rows, crowd_resident=resident)
                self.assertEqual(data["resident_window"], {"interior_samples": 0})
                self.assertEqual(data["resident_gap"]["coverage"], expected)
                self.assertEqual(data["resident_gap"]["duration_us"], 100000)
                self.assertNotIn("thread_running_ms", data["resident_gap"])
                self.assertEqual(data["thread_running_ms"], 91)

    def test_short_and_legacy_reads_do_not_invent_stage_timings(self):
        first = (44, 1, 0, "R", "", 0, 0, None)
        last = (301, 1, 0, "R", "", 0, 0, None, None, None, 300.8)
        for row in (last, last + (None,)):
            gap = self.report([first, row])["max_sample_gap"]
            self.assertNotIn("sampler_stages", gap)
            self.assertEqual(gap["read_overlap_ms"], 0)

    def test_read_completed_during_pose_cannot_assign_an_earlier_wait_to_pose(self):
        frame = dict(unix_ms=200, frame_ms=100, crowd_resident=dict(
            start_us=0, drive_us=20000, pose_us=80000, prep_us=0, write_us=0))
        rows = [(155, 2, 0, "S", "futex", 0, 0, None, None, None, 110),
                (165, 2, 0, "R", "", 0, 0, None, None, None, 161)]
        pose = trace.phase_samples(frame, rows)[1]
        self.assertEqual(pose["samples"], 2)
        self.assertEqual(pose["crossed_start"], 1)
        self.assertEqual(pose["waits"], {})
        self.assertEqual(pose["states"], {"R": 1})

    def test_stale_waits_and_end_boundary_are_excluded_from_window_states(self):
        rows = [(40, 2, 0, "R", "", 0, 0, None, None, None, 39),
                (70, 2, 0, "S", "futex", 0, 0, None, None, None, 42),
                (120, 2, 0, "S", "poll", 0, 0, None, None, None, 90),
                (140, 2, 0, "R", "", 0, 0, None, None, None, 135),
                (300, 2, 0, "S", "epoll", 2, 0, None, None, None, 298)]
        data = self.report(rows, longest_physics_start_us=60000, longest_physics_step_us=50000,
                           crowd_resident=dict(start_us=60000, drive_us=0, pose_us=50000,
                                               prep_us=0, write_us=0))
        self.assertEqual(data["wait_sites"], {"poll": 1})
        self.assertEqual(data["crossed_start"], 1)
        self.assertEqual(data["minor_faults"], 2)
        for name in ("physics_step_window", "resident_window"):
            self.assertEqual(data[name]["interior_samples"], 2)
            self.assertEqual(data[name]["crossed_start"], 1)
            self.assertEqual(data[name]["wait_sites"], {})
            self.assertEqual(data[name]["thread_states"], {"R": 1})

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

    def test_walk_handler_belongs_to_start_of_process(self):
        frame = dict(unix_ms=300, frame_ms=260, process_ms=120, between_ms=2,
                     physics_callbacks_us=[], after_physics_ms=138,
                     walk_steps_us=dict(record=1000, schedstat=39000, viewer=4000, capture=1000))
        rows = [(40, 1, 0, "R", ""), (41, 1, 0, "D", "io_schedule"),
                (81, 1, 0, "R", ""), (85, 1, 0, "S", "futex")]
        phases = trace.phase_samples(frame, rows)
        self.assertEqual([p["phase"] for p in phases[:5]],
                         ["walk_capture", "walk_schedstat", "walk_viewer", "walk_record", "process"])
        self.assertEqual([p["samples"] for p in phases[:5]], [1, 1, 1, 0, 1])
        self.assertEqual(phases[1]["waits"], {"io_schedule": 1})
        self.assertEqual(phases[4]["waits"], {"futex": 1})
        self.assertEqual(phases[4]["ms"], 75)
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

    def test_slowest_resident_has_its_own_bracket(self):
        # Resident spans [100, 200) within [44.328, 300].
        extra = dict(crowd_resident=dict(start_us=55672, drive_us=60000, pose_us=10000,
                                         prep_us=20000, write_us=10000),
                     steps_us={"people.crowd_slowest": 100000})
        rows = [(44, 2, 5, "R", "", 2, 0, None), (90, 1, 7, "S", "other", 5, 0, None),
                (110, 1, 7, "D", "io_schedule", 6, 0, None), (160, 1, 8, "R", "", 6, 0, None),
                (195, 1, 8, "R", "", 6, 0, None), (200, 1, 8, "S", "other", 6, 0, None),
                (301, 2, 6, "R", "", 9, 0, None)]
        data = self.report(rows, **extra)
        self.assertEqual([p["samples"] for p in data["phases"]], [1, 1, 0, 1])
        resident = data["resident_window"]
        self.assertEqual(resident["interior_samples"], 3)
        self.assertNotIn("resident_gap", data)
        self.assertEqual(resident["sample_window_ms"], 110)
        self.assertEqual(resident["minor_faults"], 1)
        self.assertEqual(resident["wait_sites"], {"io_schedule": 1})
        self.assertIn("cpu_steal_ms", resident)
        self.assertNotIn("cpu_steal_ms", data)
        gap = self.report(rows[:2] + rows[-2:], **extra)
        self.assertEqual(gap["resident_window"], {"interior_samples": 0})
        self.assertNotIn("resident_window", self.report(rows))

    def test_walk_preserves_both_callback_and_nested_resident_samples(self):
        # One resident covers [100, 200), inside the process callback.
        rows = [(44, 2, 5, "R", "", 2, 0, None), (105, 2, 5, "R", "", 3, 0, None),
                (175, 2, 5, "S", "futex", 4, 0, None), (245, 2, 6, "S", "other", 4, 0, None),
                (301, 2, 6, "R", "", 7, 0, None)]
        resident = dict(start_us=55672, drive_us=60000, pose_us=10000, prep_us=20000, write_us=10000)
        data = self.report(rows, process_ms=190.672, between_ms=5, physics_callbacks_us=[55000],
                           after_physics_ms=5, crowd_resident=resident)
        self.assertEqual([p["samples"] for p in data["phases"]], [2, 0, 1, 0])
        self.assertEqual([p["samples"] for p in data["resident_phases"]], [1, 0, 1, 0])
        self.assertEqual(data["resident_window"]["interior_samples"], 2)
        self.assertEqual(data["resident_window"]["wait_sites"], {"futex": 1})

    def test_physics_step_has_its_own_bracket_and_clipped_gaps(self):
        # Step [100, 200) includes its first sample and excludes the last.
        # The 94 ms frame gap ends before it. The 50 ms local gap lies inside.
        rows = [(0, 2, 0, "R", "", 0, 0, None), (94, 1, 1, "S", "other", 1, 0, None),
                (100, 1, 1, "D", "io_schedule", 2, 0, None), (150, 1, 2, "R", "", 2, 0, None),
                (180, 1, 2, "R", "", 2, 0, None), (200, 1, 2, "S", "other", 3, 0, None),
                (240, 2, 3, "R", "", 7, 0, None), (301, 2, 3, "R", "", 7, 0, None)]
        data = self.report(rows, longest_physics_start_us=55672, longest_physics_step_us=100000)
        step = data["physics_step_window"]
        self.assertEqual(step["interior_samples"], 3)
        self.assertEqual(step["sample_window_ms"], 106)
        self.assertEqual(step["wait_sites"], {"io_schedule": 1})
        self.assertEqual(step["minor_faults"], 2)
        self.assertEqual(step["frame_max_sample_gap_overlap_ms"], 0)
        self.assertEqual(step["max_sample_gap_overlap_ms"], 50)
        self.assertIn("cpu_steal_ms", step)
        self.assertNotIn("cpu_steal_ms", data)

    def test_unsampled_physics_step_retains_gap_without_counter_deltas(self):
        rows = [(40, 1, 0, "R", "", 0, 0, None, None, None, 39),
                (320, 1, 6, "R", "", 4, 0, None, None, None, 115)]
        resident = dict(start_us=0, drive_us=5, pose_us=6, prep_us=0, write_us=3)
        data = self.report(rows, crowd_resident=resident,
                           longest_physics_start_us=55672, longest_physics_step_us=81902)
        self.assertEqual(data["resident_window"], {"interior_samples": 0})
        step = data["physics_step_window"]
        self.assertEqual(step["interior_samples"], 0)
        self.assertEqual(step["max_sample_gap_ms"], 280)
        self.assertAlmostEqual(step["max_sample_gap_overlap_ms"], 81.902)
        self.assertAlmostEqual(step["frame_max_sample_gap_overlap_ms"], 81.902)
        self.assertAlmostEqual(step["max_sample_gap"]["read_overlap_ms"], 66.902)
        for key in ("cpu_steal_ms", "minor_faults", "thread_running_ms", "wait_sites"):
            self.assertNotIn(key, step)

    def test_legacy_or_invalid_physics_intervals_are_skipped(self):
        rows = [(44, 1, 0, "R", "", 0, 0, None), (301, 1, 1, "R", "", 0, 0, None)]
        self.assertNotIn("physics_step_window", self.report(rows, longest_physics_step_us=81902))
        for offset, duration in [(-1, 2), (0, 0), (10, 255663), (None, 2), (1, -1)]:
            data = self.report(rows, longest_physics_start_us=offset, longest_physics_step_us=duration)
            self.assertNotIn("physics_step_window", data)
            data = self.report(rows, collision_tick=dict(start_us=offset, duration_us=duration))
            self.assertNotIn("physics_step_window", data)

    def test_walk_retains_dispatch_collision_and_debris_frames_once(self):
        slow = [dict(frame=i, unix_ms=i) for i in range(128)]
        dispatch = dict(frame=135, unix_ms=200, frame_ms=10, dispatch=dict(count=1, slowest_us=950))
        collision = dict(frame=172, unix_ms=300, frame_ms=9, collision_tick=dict(start_us=2100, duration_us=500))
        debris = dict(frame=219, unix_ms=400, frame_ms=36)
        walk = dict(slow_frames=slow, dispatch_peak=dispatch, collision_peak=collision, debris_peak=debris,
                    people_peak=dict(frame=172, unix_ms=300, frame_ms=9), longest=slow[2])
        self.assertEqual(list(trace.walk_frames(walk)), slow + [dispatch, collision, debris])
        walk.update(dispatch_peak=slow[0], debris_peak=collision, collision_peak={})
        self.assertEqual(list(trace.walk_frames(walk)), slow + [collision])

    def test_walk_capsule_window_matches_the_same_tick_in_the_crowd_probe(self):
        # Only the middle observation belongs to [100, 140). The surrounding
        # callbacks have their own waits, and a dispatch duration has no start.
        rows = [(t, 1, 0, "S", wait, 0, 0, None) for t, wait in
                [(40, ""), (91, "before"), (106, "inside"), (140, "after"), (301, "")]]
        tick = dict(start_us=55672, duration_us=40000, targets=3, reused=3, write_us=0)
        dispatch = dict(count=1, slowest_us=1000)
        walk = self.report(rows, collision_tick=tick, dispatch=dispatch)
        crowd = self.report(rows, longest_physics_start_us=55672, longest_physics_step_us=40000)
        self.assertEqual(walk["physics_step_window"], crowd["physics_step_window"])
        self.assertEqual(walk["physics_step_window"]["wait_sites"], {"inside": 1})
        self.assertNotIn("dispatch_window", walk)
        gap = self.report(rows[:2] + rows[3:], collision_tick=tick)["physics_step_window"]
        self.assertEqual(gap["interior_samples"], 0)
        self.assertAlmostEqual(gap["max_sample_gap_overlap_ms"], 40)
        self.assertNotIn("wait_sites", gap)

    def test_keep_stats_check_and_request_even_outside_world_peak(self):
        peak = dict(frame=211, unix_ms=300)
        check = dict(frame=212, unix_ms=320, stats_request_us=None)
        request = dict(frame=213, unix_ms=340, stats_request_us=0)
        walk = dict(sim_world_peak=peak, stats_check_peak=check, stats_request_peak=request)
        self.assertEqual(list(trace.walk_frames(walk)), [peak, check, request])
        walk["stats_check_peak"] = request
        self.assertEqual(list(trace.walk_frames(walk)), [peak, request])

    def test_world_peak_retained_once_with_its_own_gap(self):
        sample = dict(sim_world_start_us=60000, world_systems_us={"sim_world.proc": 12000})
        peak = dict(frame=211, unix_ms=300, **sample)
        slow = [dict(frame=i, unix_ms=i) for i in range(128)]
        self.assertEqual(list(trace.walk_frames(dict(slow_frames=slow, sim_world_peak=peak,
                                                     client_peak=slow[0]))), slow + [peak])
        # The callback fits in one 90–140 ms gap. Neither the later
        # sleeping state nor the frame-wide counters describe the callback.
        rows = [(t, 1, 0, "S", "wait", 0, 0, None) for t in (40, 90, 140, 301)]
        data = self.report(rows, **sample)
        world = data["sim_world_window"]
        self.assertEqual(world["interior_samples"], 0)
        self.assertAlmostEqual(world["max_sample_gap_overlap_ms"], 12)
        self.assertEqual(world["frame_max_sample_gap_overlap_ms"], 0)
        self.assertNotIn("wait_sites", world)
        self.assertNotIn("minor_faults", world)
        self.assertNotIn("sim_world_window", self.report(rows, **dict(sample, sim_world_start_us=-1)))

    def test_world_stats_window_uses_only_contiguous_world_phases(self):
        rows = [(t, 1, 0, "S", wait, 0, 0, None) for t, wait in
                [(40, ""), (99, "interior"), (106, "stats"), (114, "tail"), (301, "")]]
        phases = dict(world_rebase_us=2000, world_viewer_us=1000, world_pending_us=2000,
                      world_horizon_us=2000, world_interior_us=3000, world_stats_us=12000, other=3000)
        sample = dict(sim_world_start_us=45672, world_systems_us={"sim_world.proc": 25000}, sim_world_us=phases)
        window = self.report(rows, **sample)["world_stats_window"]
        self.assertEqual(window["wait_sites"], {"stats": 1})
        for changes in (dict(other=0), dict(world_viewer_us=None), dict(world_stats_us=-1)):
            invalid = dict(sample, sim_world_us=dict(phases, **changes))
            self.assertNotIn("world_stats_window", self.report(rows, **invalid))

    def test_batch_setup_window_excludes_later_residents(self):
        rows = [(40, 1, 0, "R", "", 0, 0, None), (95, 1, 1, "R", "", 3, 0, None),
                (110, 1, 2, "S", "setup", 4, 0, None), (140, 1, 2, "S", "pose", 5, 0, None),
                (301, 1, 7, "R", "", 9, 0, None)]
        data = self.report(rows, batch_setup=dict(start_us=55672, duration_us=13451))
        self.assertEqual(data["batch_setup_window"]["wait_sites"], {"setup": 1})
        self.assertNotIn("batch_setup_window", self.report(rows, batch_us={"setup": 13451}))
        stale = dict(start_us=-1, duration_us=13451)
        self.assertNotIn("batch_setup_window", self.report(rows, batch_setup=stale))

    def test_visibility_window_excludes_the_rest_of_the_frame(self):
        # The [100, 140) scan is on one CPU. A later migration makes
        # a frame-wide steal delta unavailable.
        rows = [(40, 1, 0, "R", "", 0, 0, None), (95, 1, 1, "R", "", 3, 0, None),
                (110, 1, 2, "S", "park", 4, 0, None), (140, 1, 2, "S", "later", 5, 0, None),
                (301, 2, 7, "R", "", 9, 0, None)]
        data = self.report(rows, visibility=dict(start_us=55672, duration_us=40000))
        scan = data["visibility_window"]
        self.assertEqual(scan["interior_samples"], 1)
        self.assertEqual(scan["sample_window_ms"], 45)
        self.assertEqual(scan["minor_faults"], 2)
        self.assertEqual(scan["wait_sites"], {"park": 1})
        self.assertIn("cpu_steal_ms", scan)
        self.assertNotIn("cpu_steal_ms", data)

    def test_peak_write_uses_its_own_bracket_even_in_a_sample_gap(self):
        rows = [(40, 1, 0, "R", "", 0, 0, None), (95, 1, 1, "R", "", 3, 0, None),
                (110, 1, 2, "S", "later", 4, 0, None), (301, 1, 7, "R", "", 9, 0, None)]
        write = dict(start_us=55672, duration_us=9600, ordinal=7, frame_uploads=2)
        data = self.report(rows, crowd_write=write)
        window = data["crowd_write_window"]
        self.assertEqual(window["interior_samples"], 0)
        self.assertAlmostEqual(window["max_sample_gap_overlap_ms"], 9.6)
        self.assertNotIn("wait_sites", window)
        self.assertNotIn("cpu_steal_ms", window)
        resident = dict(start_us=55672, drive_us=5, pose_us=5, prep_us=2, write_us=9600)
        self.assertNotIn("crowd_write_window", self.report(rows, crowd_resident=resident))

    def test_individual_rig_excludes_other_updates(self):
        rows = [(40, 1, 0, "R", "", 0, 0, None), (95, 1, 1, "R", "", 3, 0, None),
                (110, 1, 2, "S", "rig", 4, 0, None), (130, 1, 2, "S", "next", 5, 0, None),
                (301, 2, 7, "R", "", 9, 0, None)]
        totals = {"people.near_rig": 60000}
        rig = dict(start_us=55672, duration_us=30000, ordinal=2)
        window = self.report(rows, near_rig=rig, steps_us=totals)["near_rig_window"]
        self.assertEqual(window["interior_samples"], 1)
        self.assertEqual(window["wait_sites"], {"rig": 1})
        self.assertNotIn("near_rig_window", self.report(rows, steps_us=totals))
        self.assertNotIn("near_rig_window", self.report(rows, near_rig={}))

    def test_near_drive_and_rig_keep_separate_windows(self):
        rows = [(40, 1, 0, "R", "", 0, 0, None), (95, 1, 1, "R", "", 3, 0, None),
                (110, 1, 2, "S", "drive", 4, 0, None), (130, 1, 2, "S", "rig", 5, 0, None),
                (301, 2, 7, "R", "", 9, 0, None)]
        drive = dict(start_us=55672, duration_us=30000, ordinal=1)
        rig = dict(start_us=85672, duration_us=10000, ordinal=2)
        data = self.report(rows, near_drive=drive, near_rig=rig)
        self.assertEqual(data["near_drive_window"]["interior_samples"], 1)
        self.assertEqual(data["near_drive_window"]["wait_sites"], {"drive": 1})
        self.assertEqual(data["near_rig_window"]["wait_sites"], {"rig": 1})
        self.assertNotIn("near_drive_window", self.report(rows, near_rig=rig, steps_us={"people.near_drive": 30000}))

    def test_webbing_peak_can_be_a_skipped_bag_check(self):
        rows = [(40, 1, 0, "R", "", 0, 0, None), (110, 1, 2, "S", "check", 4, 0, None),
                (130, 1, 2, "S", "later", 5, 0, None), (301, 2, 7, "R", "", 9, 0, None)]
        pose = dict(webbing_calls=1, webbing=dict(start_us=55672, duration_us=20000, called=False))
        data = self.report(rows, pose=pose)
        self.assertFalse(data["pose"]["webbing"]["called"])
        self.assertEqual(data["webbing_window"]["wait_sites"], {"check": 1})
        self.assertNotIn("webbing_window", self.report(rows, pose={"people.pose_webbing": 20.0}))

    def test_skipped_guide_and_rig_transform_are_separate_intervals(self):
        rows = [(40, 1, 0, "R", "", 0, 0, None), (110, 1, 2, "S", "guide", 4, 0, None),
                (130, 1, 2, "S", "rig", 5, 0, None), (301, 2, 7, "R", "", 9, 0, None)]
        pose = dict(guide_calls=2, guide=dict(start_us=55672, duration_us=20000, called=False),
                    rig_transform=dict(start_us=85672, duration_us=10000))
        data = self.report(rows, pose=pose)
        self.assertFalse(data["pose"]["guide"]["called"])
        self.assertEqual(data["guide_window"]["wait_sites"], {"guide": 1})
        self.assertEqual(data["rig_transform_window"]["wait_sites"], {"rig": 1})
        legacy = self.report(rows, pose={"people.pose_guide": 20, "rig_transform_ms": 10})
        self.assertNotIn("guide_window", legacy)
        self.assertNotIn("rig_transform_window", legacy)

    def test_gaze_step_boundaries_exclude_neighbours(self):
        rows = [(40, 1, 0, "R", "", 0, 0, None), (110, 1, 2, "S", "aim", 4, 0, None),
                (130, 1, 2, "S", "spine", 5, 0, None), (150, 1, 2, "S", "eyes", 6, 0, None),
                (301, 2, 7, "R", "", 9, 0, None)]
        parts = ("aim", "spine", "eyes")
        pose = {key: dict(start_us=55672 + 20000 * i, duration_us=20000) for i, key in enumerate(parts)}
        data = self.report(rows, pose=pose)
        for key in parts:
            self.assertEqual(data[key + "_window"]["wait_sites"], {key: 1})

    def test_upper_step_uses_one_call_even_if_the_longest_gaze_was_elsewhere(self):
        rows = [(40, 1, 0, "R", "", 0, 0, None), (110, 1, 2, "S", "step", 5, 0, None),
                (130, 1, 2, "S", "eyes", 6, 0, None), (301, 2, 7, "R", "", 9, 0, None)]
        pose = {"people.pose_upper": 52, "upper_probe_gap_ms": 12,
                "eyes": dict(start_us=75672, duration_us=15000)}
        self.assertNotIn("upper_window", self.report(rows, pose=pose))
        pose["upper"] = dict(start_us=55672, duration_us=20000)
        data = self.report(rows, pose=pose)
        self.assertEqual(data["upper_window"]["wait_sites"], {"step": 1})
        self.assertEqual(data["eyes_window"]["wait_sites"], {"eyes": 1})

    def test_upper_leg_gap_excludes_adjacent_solver_samples(self):
        rows = [(40, 1, 0, "R", "", 0, 0, None), (99, 1, 2, "S", "upper", 4, 0, None),
                (110, 1, 2, "S", "gap", 5, 0, None), (121, 1, 2, "S", "legs", 6, 0, None),
                (301, 2, 7, "R", "", 9, 0, None)]
        pose = dict(other_ms=80, upper_leg_gap_ms=50)
        self.assertNotIn("upper_leg_gap_window", self.report(rows, pose=pose))
        pose["upper_leg_gap"] = dict(start_us=55672, duration_us=20000)
        window = self.report(rows, pose=pose)["upper_leg_gap_window"]
        self.assertEqual(window["wait_sites"], {"gap": 1})

    def test_unsampled_or_invalid_near_drive_has_no_scheduler_deltas(self):
        rows = [(40, 1, 0, "R", "", 0, 0, None), (301, 1, 1, "S", "later", 3, 0, None)]
        drive = dict(start_us=55672, duration_us=32386)
        window = self.report(rows, near_drive=drive)["near_drive_window"]
        self.assertEqual(window["interior_samples"], 0)
        self.assertAlmostEqual(window["max_sample_gap_overlap_ms"], 32.386)
        self.assertNotIn("cpu_steal_ms", window)
        for invalid in ({}, dict(drive, start_us=-1), dict(drive, start_us=250000), dict(drive, duration_us=0)):
            self.assertNotIn("near_drive_window", self.report(rows, near_drive=invalid))

    def test_visibility_in_one_gap_preserves_only_timing(self):
        rows = [(40, 1, 0, "R", "", 0, 0, None), (301, 1, 1, "S", "later", 3, 0, None)]
        scan = self.report(rows, visibility=dict(start_us=55672, duration_us=40826))["visibility_window"]
        self.assertEqual(scan["interior_samples"], 0)
        self.assertAlmostEqual(scan["max_sample_gap_overlap_ms"], 40.826)
        self.assertNotIn("minor_faults", scan)
        self.assertNotIn("cpu_steal_ms", scan)
        self.assertNotIn("visibility_window", self.report(rows, steps_us={"people.visibility": 40826}))
        for offset in (-1, 250000):
            self.assertNotIn("visibility_window", self.report(rows, visibility=dict(start_us=offset, duration_us=40826)))

    def test_minute_requires_complete_population_and_window(self):
        row = dict(population=128, submitted_min=128, measured_s=60.003, frames=8000, frame_ms=100)
        self.assertIsNone(trace.check_minute(row, True, True))
        for changes in (dict(submitted_min=127), dict(measured_s=59.999), dict(frame_ms=100.001)):
            self.assertTrue(trace.check_minute(dict(row, **changes), True, True))
        self.assertTrue(trace.check_minute(row, True, False))
        self.assertTrue(trace.check_minute(None, True, False))

    def test_minute_uses_full_wall_peak_even_if_heartbeat_late(self):
        row = dict(measured_s=60.2, frames=8000, transport="native", preset="Laptop", people_visible_max=37,
                   frame_ms=dict(max_ms=255.671997), longest=dict(frame_ms=255.672, heartbeat_late_ms=252))
        self.assertIn("255.672", trace.check_minute(row, False, True))
        row["longest"]["frame_ms"] = 37.75
        self.assertIn("maximum", trace.check_minute(row, False, True))
        row["frame_ms"]["max_ms"] = 37.75
        self.assertIsNone(trace.check_minute(row, False, True))
        row["longest"]["frame_ms"] = 100
        row["frame_ms"]["max_ms"] = 100.00099945
        self.assertTrue(trace.check_minute(row, False, True))
