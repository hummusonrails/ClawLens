"""Use a fresh simulator so tests can never alter a developer's local shelf or credentials."""
import json
from pathlib import Path
import subprocess
import uuid


def sim(*args, required=True):
    return subprocess.run(["xcrun", "simctl", *args], check=required, capture_output=True, text=True,
                          timeout=240).stdout.strip()


def new_phone():
    devices = json.loads(sim("list", "devices", "available", "--json"))["devices"]
    prefix = "com.apple.CoreSimulator.SimRuntime.iOS-"
    choices = []
    for runtime, inventory in devices.items():
        if not runtime.startswith(prefix):
            continue
        version = tuple(int(v) for v in runtime[len(prefix):].split("-") if v.isdigit())
        for phone in inventory:
            model = phone.get("deviceTypeIdentifier", "")
            if ".iPhone-" in model and version >= (26,):
                choices.append((version, "Pro-Max" in model, model, runtime))
    if not choices:
        raise SystemExit("Add an iOS 26 or later iPhone simulator in Xcode and run this command again.")
    _, _, model, runtime = max(choices)
    name = "ClawLens tests " + str(uuid.uuid4())
    return str(uuid.UUID(sim("create", name, model, runtime))).upper()


def main():
    device = new_phone()
    try:
        sim("bootstatus", device, "-b")
        subprocess.run(["xcodebuild", "-jobs", "2", "-parallel-testing-enabled", "NO",
                        "-project", "ClawLens.xcodeproj", "-scheme", "ClawLens", "-configuration", "Debug",
                        "-destination", "platform=iOS Simulator,id=" + device,
                        "-derivedDataPath", str(Path(".build/Local/DerivedData")), "test"], check=True)
    finally:
        sim("shutdown", device, required=False)
        sim("delete", device)


if __name__ == "__main__":
    main()
