"""Recover one stalled Flutter simulator VM discovery before playback starts."""

import os
import plistlib
import queue
import signal
import subprocess
import sys
import threading
import time


def launch():
    return subprocess.Popen(
        ["flutter", "test", "--no-pub", "integration_test/playback_test.dart",
         "-d", os.environ["SIMULATOR"], "--reporter", "expanded", "--verbose"],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
        errors="replace", start_new_session=True,
    )


def runner_alive():
    udid = os.environ["SIMULATOR"]
    return subprocess.run(
        ["pgrep", "-f", f"/Devices/{udid}/.*/Runner[.]app/Runner( |$)"],
        stdout=subprocess.DEVNULL, timeout=5,
    ).returncode == 0


def stop_flutter(proc):
    os.killpg(proc.pid, signal.SIGKILL)


def terminate_runner():
    with open("build/ios/iphonesimulator/Runner.app/Info.plist", "rb") as plist:
        bundle = plistlib.load(plist)["CFBundleIdentifier"]
    subprocess.run(
        ["xcrun", "simctl", "terminate", os.environ["SIMULATOR"], bundle],
        check=True, timeout=15,
    )


def read_lines(stream, lines):
    for line in stream:
        lines.put(line)
    lines.put(None)


# Never echo verbose Flutter output: it includes environment and VM credentials.
STAGES = {
    "Xcode build done": "Xcode build complete",
    "simctl install ": "installing",
    "simctl launch ": "launching",
    "Waiting for VM Service port to be available": "waiting for VM",
    "VM Service URL on device": "VM discovered",
    "Starting Dart Development Service": "starting DDS",
    "Connecting to vm service": "connecting to VM",
    "Finding the correct isolate": "locating test isolate",
    "(setUpAll)": "test setup",
    "plays, pauses, skips next and previous": "playback",
    "restores the queue when": "queue restore",
    "Some tests failed": "tests failed",
    "EXCEPTION CAUGHT BY": "test exception",
    "All tests passed!": "tests passed",
}


def run(timeout=90):
    start = time.monotonic()
    for attempt in (1, 2):
        deadline = None
        attached = False
        lines = queue.Queue()
        with launch() as proc:
            threading.Thread(target=read_lines, args=(proc.stdout, lines), daemon=True).start()
            while True:
                try:
                    remaining = None if deadline is None else deadline - time.monotonic()
                    if remaining is not None and remaining <= 0:
                        raise queue.Empty
                    line = lines.get(timeout=remaining)
                except queue.Empty:
                    if proc.poll() is not None:
                        return proc.returncode
                    try:
                        alive = runner_alive()
                    finally:
                        # Stop the Flutter tool and its simulator log reader.
                        if proc.poll() is None:
                            stop_flutter(proc)
                        else:
                            alive = False
                    print(f"VM discovery timed out; Runner alive: {alive}", flush=True)
                    if not alive or attempt == 2:
                        return 1
                    terminate_runner()
                    print("::warning::Retrying stalled iOS VM discovery once", flush=True)
                    break
                if line is None:
                    return proc.wait()
                for marker, stage in STAGES.items():
                    if marker not in line:
                        continue
                    print(f"iOS {attempt} +{time.monotonic() - start:.1f}s: {stage}", flush=True)
                    if stage == "waiting for VM" and not attached and deadline is None:
                        deadline = time.monotonic() + timeout
                    elif stage not in ("Xcode build complete", "installing",
                                        "launching", "waiting for VM"):
                        attached = True
                        deadline = None
                    break


if __name__ == "__main__":
    sys.exit(run())
