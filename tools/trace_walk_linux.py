"""Run the headless Laptop walk with external Linux CPU sampling.

Pass --crowd to profile the 50 and 128 walker stress test instead.
Use --ipc alone to trace the High preset walk over the IPC transport.
Use --flight for the IPC and native suburb flights, sampling each longest frame.
Use --high to run the IPC and native High walks together in suite order.
Use --minute for a strict 60 s trace (Laptop or 128 walkers) with a 100 ms wall limit.
Run tools/test_godot.sh once first to import the game. Set GODOT to the
editor path. Steal time is per virtual CPU, not per process. It can be
accounted late, so never subtract it from a frame or waive a failing test.
"""
import argparse
import bisect
from collections import Counter
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time


def quota_counter():
    # The child inherits our cgroup. Never substitute host-wide counters.
    try:
        for line in Path("/proc/self/cgroup").read_text().splitlines():
            if line.startswith("0::/") and ".." not in line.split("/"):
                path = Path("/sys/fs/cgroup") / line[4:] / "cpu.stat"
                if path.is_file():
                    return path
    except OSError:
        pass
    return None


def throttles(path):
    if path is not None:
        try:
            for line in path.read_text().splitlines():
                if line.startswith("nr_throttled "):
                    return int(line.split()[1])
        except OSError:
            pass
    return None


READ_STAGES = ("task", "schedstat", "cgroup", "cpu_stat")


def read_clock():
    # The CPU clock belongs to this sampling thread, never the game.
    return time.time_ns() / 1e6, time.thread_time_ns()


def sample(pid, quota):
    # Match the wall clock used to bracket the frame. The counters below
    # are read in sequence, so record both ends of that observation.
    begin = read_clock()
    # Field 39 is the last CPU. The comm field can contain spaces.
    fields = Path(f"/proc/{pid}/task/{pid}/stat").read_text().rsplit(")", 1)[1].split()
    cpu = int(fields[36])
    state = fields[0]
    # Only query the kernel wait site if the main thread is asleep. Some
    # hosts hide it (0). State and wait site are sampled, not durations.
    wait = ""
    if state in ("S", "D"):
        try:
            wait = Path(f"/proc/{pid}/wchan").read_text().strip()
        except OSError:
            pass
    # Task-local minor/major faults (fields 10 and 12), excluding workers.
    faults = int(fields[7]), int(fields[9])
    task = read_clock()
    # schedstat is task-local. Other game threads and unrelated processes
    # are excluded, even if the main thread migrated between CPUs.
    try:
        running, queued, _ = map(int, Path(f"/proc/{pid}/schedstat").read_text().split())
    except (OSError, ValueError):
        running = queued = None
    scheduler = read_clock()
    limited = throttles(quota)
    cgroup = read_clock()
    with open("/proc/stat") as stats:
        for line in stats:
            if line.startswith(f"cpu{cpu} "):
                steal = int(line.split()[8])
                break
        else:
            return None
    end = read_clock()
    # Retain details for slow observations only. A minute run can have
    # tens of thousands of ordinary sub-millisecond reads.
    stages = (begin, task, scheduler, cgroup, end) if end[0] - begin[0] >= 1.0 else None
    return end[0], cpu, steal, state, wait, *faults, limited, running, queued, begin[0], stages


RESIDENT_PHASES = ("drive", "pose", "prep", "write")


def local_states(inside, start):
    """Exclude stale state from reads that began before this interval."""
    return [row for row in inside if len(row) <= 10 or row[10] >= start]


def phase_samples(frame, rows, *, resident_only=False):
    """Correlate sampled waits to callback windows after the walk has finished.

    Timestamps are approximate near boundaries. Counts are observations,
    never milliseconds, and unsampled intervals remain visible.
    """
    start = frame["unix_ms"] - frame["frame_ms"]
    if "physics_callbacks_us" in frame and not resident_only:
        # The walk advances the viewer inside the previous signal handler.
        # Its four steps are the beginning of process, in timestamp order.
        spans = []
        if "walk_steps_us" in frame:
            spans = [("walk_" + key, frame["walk_steps_us"][key] / 1000)
                     for key in ("capture", "schedstat", "viewer", "record")]
        remainder = frame["process_ms"] - sum(ms for _, ms in spans)
        spans.extend([("process", remainder), ("between", frame["between_ms"])])
        for index, duration in enumerate(frame["physics_callbacks_us"]):
            if index:
                spans.append(("gap", frame["physics_gaps_us"][index - 1] / 1000))
            spans.append(("callbacks", duration / 1000))
        spans.append(("after", frame["after_physics_ms"]))
    elif "crowd_resident" in frame:
        resident = frame["crowd_resident"]
        start += resident["start_us"] / 1000
        spans = [(name, resident[name + "_us"] / 1000) for name in RESIDENT_PHASES]
    else:
        return []
    result = []
    for name, duration in spans:
        end = start + duration
        if duration > 0:
            window = [row for row in rows if start <= row[0] < end]
            # State is read near the beginning, not the end. Preserve the
            # number of completions but do not assign an earlier wait to
            # the callback in which a long observation finished.
            local = local_states(window, start)
            result.append(dict(phase=name, ms=duration, samples=len(window),
                               crossed_start=len(window) - len(local),
                               states=Counter(row[3] for row in local),
                               waits=Counter(row[4] for row in local if row[4] not in ("", "0"))))
        start = end
    return result


def largest_gap(window):
    return max(zip(window, window[1:]), key=lambda pair: pair[1][0] - pair[0][0])


def gap_stats(window, begin, end):
    left, right = largest_gap(window)
    result = dict(max_sample_gap_ms=right[0] - left[0])
    # Preserve the full gap and show how much of each part overlaps the
    # frame or resident. The sampler can be descheduled during either part.
    if len(right) > 10 and left[0] <= right[10] <= right[0]:
        read_start = right[10]
        result["max_sample_gap"] = dict(
            between_reads_ms=read_start - left[0], read_ms=right[0] - read_start,
            between_reads_overlap_ms=max(0, min(end, read_start) - max(begin, left[0])),
            read_overlap_ms=max(0, min(end, right[0]) - max(begin, read_start)))
        if len(right) > 11 and right[11]:
            # A read may straddle the entire update. Clip only wall overlap.
            # There is no basis for apportioning CPU time inside a stage.
            stages = right[11]
            result["max_sample_gap"]["sampler_stages"] = {
                name: dict(wall_ms=b - a, sampler_cpu_ms=(cpu_b - cpu_a) / 1e6,
                           overlap_ms=max(0, min(end, b) - max(begin, a)))
                for name, (a, cpu_a), (b, cpu_b) in zip(READ_STAGES, stages, stages[1:])
            }
    return result


def window_stats(window, inside, begin, end):
    """Counter deltas include the two bracketing observations."""
    cpus = {row[1] for row in window}
    local = local_states(inside, begin)
    result = dict(samples=len(window), cpus=sorted(cpus),
                  crossed_start=len(inside) - len(local),
                  thread_states=Counter(row[3] for row in local),
                  wait_sites=Counter(row[4] for row in local if row[4] and row[4] != "0"),
                  sample_window_ms=window[-1][0] - window[0][0],
                  **gap_stats(window, begin, end))
    # A throttle can affect any cgroup member.
    for column, name in enumerate(("minor_faults", "major_faults", "cgroup_throttles"), 5):
        start, stop = window[0][column], window[-1][column]
        if start is not None and stop is not None and stop >= start:
            result[name] = stop - start
    # Keep the bracket width and raw frame duration in the report.
    if len(window[0]) >= 10 and len(window[-1]) >= 10:
        for column, name in ((8, "thread_running_ms"), (9, "thread_queued_ms")):
            start, stop = window[0][column], window[-1][column]
            if start is not None and stop is not None and stop >= start:
                result[name] = (stop - start) / 1e6
    if len(cpus) == 1:
        ticks = window[-1][2] - window[0][2]
        result["cpu_steal_ms"] = ticks * 1000 / os.sysconf("SC_CLK_TCK")
    return result


def counter_intervals(window, start):
    """Keep the timing of counter advances, including both boundary reads.

    A steal tick belongs to a CPU and may be accounted late. Neither its
    exact time nor how much the game lost can be inferred from this delta.
    """
    tick_ms = 1000 / os.sysconf("SC_CLK_TCK")
    intervals = []
    for a, b in zip(window, window[1:]):
        item = dict(begin_ms=a[0] - start, end_ms=b[0] - start, cpu=b[1])
        if len(b) > 10 and a[0] <= b[10] <= b[0]:
            item["read_start_ms"] = b[10] - start
        if a[1] == b[1] and b[2] >= a[2]:
            item["cpu_steal_ms"] = (b[2] - a[2]) * tick_ms
        # Task counters follow the thread even when the CPU changes.
        for col, name in ((8, "thread_running_ms"), (9, "thread_queued_ms")):
            if (len(a) > col and len(b) > col and a[col] is not None
                    and b[col] is not None and b[col] >= a[col]):
                item[name] = (b[col] - a[col]) / 1e6
        intervals.append(item)
    return intervals


def world_stats_interval(frame):
    """Locate the stats check, including a request if one was due."""
    start = frame.get("sim_world_start_us")
    total = frame.get("world_systems_us", {}).get("sim_world.proc")
    phases = frame.get("sim_world_us", {})
    # SimWorld measures adjacent phases from the same start. The residual
    # 'other' is after stats and cannot be charged to the request.
    preceding = [phases.get(f"world_{k}_us") for k in ("rebase", "viewer", "pending", "horizon", "interior")]
    duration = phases.get("world_stats_us")
    tail = phases.get("other")
    if any(type(v) is not int or v < 0 for v in (start, total, *preceding, duration, tail)):
        return None, None
    if sum(preceding) + duration + tail != total or start + total > round(frame["frame_ms"] * 1000):
        return None, None
    return start + sum(preceding), duration


def report(frame, samples, times):
    end = frame["unix_ms"]
    start = end - frame["frame_ms"]
    first = bisect.bisect_left(times, start) - 1
    last = bisect.bisect_left(times, end)
    if first < 0 or last >= len(times):
        return
    window = samples[first:last + 1]
    inside = window[1:-1]  # The last observation is at or after the exclusive end.
    result = dict(frame, phases=phase_samples(frame, inside), **window_stats(window, inside, start, end))
    # Reporting runs after capture. Reuse the recorded reads without polling
    # the game any more frequently or changing the timing of the live loop.
    result["counter_intervals"] = counter_intervals(window, start)
    if "crowd_resident" in frame:
        # Short updates often fit between observations. Never reuse the
        # containing frame's scheduler deltas for an unsampled resident.
        # Walk records also carry process and physics windows. Keep both
        # timelines distinct, since the resident is inside the process step.
        if "physics_callbacks_us" in frame:
            result["resident_phases"] = phase_samples(frame, inside, resident_only=True)
        resident = frame["crowd_resident"]
        begin = start + resident["start_us"] / 1000
        duration_us = sum(resident[name + "_us"] for name in RESIDENT_PHASES)
        finish = begin + duration_us / 1000
        i = bisect.bisect_left(times, begin)
        j = bisect.bisect_left(times, finish)
        stats = {"interior_samples": j - i}
        if 0 < i < j < len(times):
            stats.update(window_stats(samples[i - 1:j + 1], samples[i:j], begin, finish))
        elif 0 < i == j < len(times) and finish > begin:
            # No completion inside the update. Compare endpoints directly:
            # subtracting epoch timestamps can round the overlap away from
            # the original duration. This describes the sampler, not a cause.
            gap = gap_stats(samples[i - 1:j + 1], begin, finish)
            coverage = "unknown"
            if "max_sample_gap" in gap:  # Valid read start, absent in older traces.
                read_start = samples[j][10]
                if read_start <= begin:
                    coverage = "during_read"
                elif read_start >= finish:
                    coverage = "between_reads"
                else:
                    coverage = "crossing_read_start"
            result["resident_gap"] = dict(gap, duration_us=duration_us, coverage=coverage)
        result["resident_window"] = stats
    visibility = frame.get("visibility", {})
    setup = frame.get("batch_setup", {})
    stats_start, stats_duration = world_stats_interval(frame)
    write = frame.get("crowd_write", {})
    drive = frame.get("near_drive", {})
    rig = frame.get("near_rig", {})
    pose = frame.get("pose", {})
    webbing = pose.get("webbing", {})
    guide = pose.get("guide", {})
    transform = pose.get("rig_transform", {})
    upper = pose.get("upper", {})
    aim = pose.get("aim", {})
    spine = pose.get("spine", {})
    eyes = pose.get("eyes", {})
    upper_leg_gap = pose.get("upper_leg_gap", {})
    # Both probes time the same PeopleSystem callback. Only the walk
    # nests its offset and duration inside the capsule counts.
    if "collision_tick" in frame:
        tick = frame["collision_tick"]
        step_start, step_us = tick.get("start_us"), tick.get("duration_us")
    else:
        step_start, step_us = frame.get("longest_physics_start_us"), frame.get("longest_physics_step_us")
    for name, offset, duration in (
        ("near_drive_window", drive.get("start_us"), drive.get("duration_us")),
        ("near_rig_window", rig.get("start_us"), rig.get("duration_us")),
        ("webbing_window", webbing.get("start_us"), webbing.get("duration_us")),
        ("guide_window", guide.get("start_us"), guide.get("duration_us")),
        ("rig_transform_window", transform.get("start_us"), transform.get("duration_us")),
        ("upper_window", upper.get("start_us"), upper.get("duration_us")),
        ("aim_window", aim.get("start_us"), aim.get("duration_us")),
        ("spine_window", spine.get("start_us"), spine.get("duration_us")),
        ("eyes_window", eyes.get("start_us"), eyes.get("duration_us")),
        ("upper_leg_gap_window", upper_leg_gap.get("start_us"), upper_leg_gap.get("duration_us")),
        ("crowd_write_window", write.get("start_us"), write.get("duration_us")),
        ("visibility_window", visibility.get("start_us"), visibility.get("duration_us")),
        ("batch_setup_window", setup.get("start_us"), setup.get("duration_us")),
        ("world_stats_window", stats_start, stats_duration),
        ("physics_step_window", step_start, step_us),
        ("sim_world_window", frame.get("sim_world_start_us"), frame.get("world_systems_us", {}).get("sim_world.proc")),
    ):
        if (type(offset) is not int or type(duration) is not int or offset < 0 or duration <= 0
                or offset + duration > round(frame["frame_ms"] * 1000)):
            continue
        begin = start + offset / 1000
        finish = min(end, start + (offset + duration) / 1000)
        i = bisect.bisect_left(times, begin)
        j = bisect.bisect_left(times, finish)
        bracket = samples[i - 1:j + 1]
        # A single gap can cover the entire step. Keep its timing even
        # when there is no interior observation to support scheduler deltas.
        stats = window_stats(bracket, samples[i:j], begin, finish) if i < j else gap_stats(bracket, begin, finish)
        stats["interior_samples"] = j - i
        # The largest gap of the frame can be outside the callback.
        left, right = largest_gap(window)
        stats["frame_max_sample_gap_overlap_ms"] = max(0, min(finish, right[0]) - max(begin, left[0]))
        stats["max_sample_gap_overlap_ms"] = max(
            min(finish, b[0]) - max(begin, a[0]) for a, b in zip(bracket, bracket[1:]))
        result[name] = stats
    print("WALK_SAMPLE", json.dumps(result))
    return True


def check_minute(row, crowd, sampled):
    """Never excuse slow frames or accept a partial/missing measurement."""
    if not row or not sampled:
        return "missing longest frame or bracketing scheduler samples"
    if not row["measured_s"] >= 60 or row["frames"] <= 0:
        return "incomplete 60 s trace"
    if crowd:
        if row["population"] != 128 or row["submitted_min"] != 128:
            return "incomplete crowd"
        maximum = row["frame_ms"]
    else:
        if row["transport"] != "native" or row["preset"] != "Laptop" or row["people_visible_max"] <= 0:
            return "expected populated native Laptop walk"
        maximum = row["longest"]["frame_ms"]
        if not abs(row["frame_ms"]["max_ms"] - maximum) < 0.001:
            return "phase sample does not cover maximum"
        maximum = max(maximum, row["frame_ms"]["max_ms"])
    if not 0 < maximum <= 100:
        return f"longest frame {maximum} ms outside (0, 100] ms"


def walk_frames(walk):
    """Retain peaks below 30 ms or beyond the slow-frame limit, once per frame."""
    frames = {f["frame"]: f for f in walk.get("slow_frames", [])}
    # A shared frame's full walk record carries physics timestamps that
    # the shorter people update omits. Prefer it when peaks coincide.
    for key in ("longest", "vegetation_peak", "client_peak", "receive_peak", "sim_world_peak",
                "stats_check_peak", "stats_request_peak", "dispatch_peak", "collision_peak", "debris_peak", "people_peak"):
        peak = walk.get(key, {})
        if "unix_ms" in peak:
            frames.setdefault(peak["frame"], peak)
    return frames.values()


def parse_args(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    route = parser.add_mutually_exclusive_group()
    route.add_argument("--crowd", action="store_true", help="sample both crowd test populations")
    route.add_argument("--ipc", action="store_true", help="sample the IPC High walk alone")
    route.add_argument("--flight", action="store_true", help="sample both Low flights in suite order")
    route.add_argument("--high", action="store_true", help="sample both High walks in one Godot process")
    parser.add_argument("--minute", action="store_true", help="require 60 s with no frame over 100 ms")
    args = parser.parse_args(argv)
    if args.minute and (args.ipc or args.high or args.flight):
        parser.error("--minute requires the Laptop or crowd test")
    args.expected = 2 if args.high or args.flight else 1
    if args.flight:
        args.test = "frametime_suburb_flight"
    elif args.high:
        args.test = "frametime_walk_people"
    elif args.ipc:
        args.test = "test_sim_frametime:test_ipc_frametime_walk_people"
    else:
        args.test = "test_cpu_cost_50_and_128_people" if args.crowd else "frametime_walk_laptop"
    return args


def report_walk(walk, samples, times):
    """Frame numbers restart for each transport. Only count this walk's own peak."""
    sampled = False
    for frame in walk_frames(walk):
        tagged = dict(frame, transport=walk["transport"], preset=walk["preset"])
        covered = report(tagged, samples, times)
        if frame["frame"] == walk["longest"]["frame"]:
            sampled = bool(covered)
    return sampled


def main():
    if sys.platform != "linux":
        sys.exit("Linux procfs required")
    args = parse_args()
    game = Path(__file__).resolve().parents[1] / "game"
    with tempfile.TemporaryDirectory() as tmp:
        env = dict(os.environ, XDG_DATA_HOME=tmp, ULTRAREAL_SAVE_ROOT=tmp + "/saves",
                   ULTRAREAL_UNATTENDED="1", ULTRAREAL_WALK_TRACE="1", ULTRAREAL_NO_SKIP="1")
        if args.minute:
            env["ULTRAREAL_WALK_S"] = "60"
        os.mkdir(env["ULTRAREAL_SAVE_ROOT"])
        cmd = [env.get("GODOT", "godot"), "--headless", "--log-file", tmp + "/godot.log",
               "--path", str(game), "-s", "res://tests/run_tests.gd", "--", args.test]
        samples = []
        quota = quota_counter()
        with tempfile.TemporaryFile(mode="w+") as log:
            with subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=log,
                                  stderr=subprocess.STDOUT, env=env) as proc:
                try:
                    while proc.poll() is None:
                        row = sample(proc.pid, quota)
                        if row:
                            samples.append(row)
                        time.sleep(0.002)
                except (FileNotFoundError, ProcessLookupError):
                    # A process can finish between poll and the procfs read.
                    proc.wait(timeout=2)
                finally:
                    if proc.poll() is None:
                        proc.terminate()
            log.seek(0)
            output = log.read()
        print(output, end="")
        times = [s[0] for s in samples]
        measurement = None
        sampled = False
        walks = []
        for line in output.splitlines():
            if line.startswith("CROWD_FRAME "):
                frame = json.loads(line.removeprefix("CROWD_FRAME "))
                covered = report(frame, samples, times)
                if args.crowd and frame["population"] == 128:
                    measurement, sampled = frame, covered
            elif line.startswith("CROWD_PEAK "):
                report(json.loads(line.removeprefix("CROWD_PEAK ")), samples, times)
            elif line.startswith("FRAMETIME " if args.flight else "WALK "):
                walk = json.loads(line.split(" ", 1)[1])
                covered = report_walk(walk, samples, times)
                if not args.crowd:
                    measurement, sampled = walk, covered
                walks.append((walk["transport"], walk["preset"], covered))
        preset = "Low" if args.flight else "High"
        if args.expected == 2 and walks != [("ipc", preset, True), ("native", preset, True)]:
            sys.stdout.flush()
            print(f"TRACE FAILED: expected both sampled {preset} routes, got {walks}", file=sys.stderr)
            return 1
        if args.minute:
            error = check_minute(measurement, args.crowd, sampled)
            if error:
                # Keep the final JSON record intact when both streams share a log.
                sys.stdout.flush()
                print("TRACE FAILED:", error, file=sys.stderr)
                return 1
        summary = f"{args.expected} passed, 0 failed, 0 skipped"
        if "SCRIPT ERROR" in output or not any(line.startswith(summary) for line in output.splitlines()):
            return 1
        return proc.returncode


if __name__ == "__main__":
    sys.exit(main())
