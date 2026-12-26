"""Exercise the actual Swift client and Go bridge over HTTPS on loopback."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time

from Simulator import new_phone, sim


def start_server(path):
    shutil.copytree("Bridge/web", path / "web", ignore=shutil.ignore_patterns("NOTICE", "even.js", "pretext.js"))
    for file in Path("Bridge").iterdir():
        if file.name == "go.mod" or (file.suffix == ".go" and not file.name.endswith("_test.go")):
            shutil.copyfile(file, path / file.name)
    shutil.copyfile("Tools/Interop/fixture_test.go", path / "fixture_test.go")
    subprocess.run(["go", "test", "-p=2", "-c", "-o", "fixture", "."], cwd=path, check=True)
    return subprocess.Popen(["./fixture", "-test.timeout=15m"], cwd=path)


def staging(path, process):
    for _ in range(150):
        if (path / "ready.json").exists():
            break
        if process.poll() is not None:
            raise RuntimeError("Local bridge stopped")
        time.sleep(0.1)
    data = json.loads((path / "ready.json").read_bytes())
    port = data["port"]
    if type(port) is not int or not (1024 <= port <= 65535) or not all(
            re.fullmatch("[0-9a-f]{64}", data[key]) for key in ("phone", "glasses")):
        raise RuntimeError("Invalid loopback fixture")
    for folder in ("ClawLens", "ClawLens.xcodeproj", "Tests"):
        shutil.copytree(folder, path / folder, ignore=shutil.ignore_patterns("xcuserdata", "*.xcworkspace"))
    for name in ("App.xcconfig", "Tests.xcconfig", "LICENSE"):
        shutil.copyfile(name, path / name)
    test = path / "Tests/App"
    shutil.copyfile("Tools/Interop/InteropTests.swift", test / "InteropTests.swift")
    (test / "Fixture.swift").write_text(
        f'let fixtureBase = "https://127.0.0.1:{port}"\n'
        f'let fixturePhone = "{data["phone"]}"\n'
        f'let fixtureGlasses = "{data["glasses"]}"\n'
    )


def exercise(path):
    # Trust is scoped to one newly created simulator, never an existing
    # simulator, connected phone or the host. The signer exists only in RAM.
    device = new_phone()
    try:
        sim("bootstatus", device, "-b")
        sim("keychain", device, "add-root-cert", str(path / "simulator.cer"))
        subprocess.run(["xcodebuild", "-jobs", "2", "-parallel-testing-enabled", "NO",
                        "-project", "ClawLens.xcodeproj", "-scheme", "ClawLens", "-configuration", "Debug",
                        "-destination", "platform=iOS Simulator,id=" + device, "-derivedDataPath", str(path / "Build"),
                        "-only-testing:ClawLensTests/InteropTests", "test"], cwd=path, timeout=720, check=True)
    finally:
        sim("shutdown", device, required=False)
        sim("delete", device)


def main():
    os.umask(0o077)
    os.environ.update(GOENV="off", GOWORK="off", GOPROXY="off", GOMAXPROCS="2", GOTOOLCHAIN="local")
    with tempfile.TemporaryDirectory(prefix="ClawLensLocal-") as directory:
        path = Path(directory).resolve()
        server = start_server(path)
        try:
            staging(path, server)
            exercise(path)
            (path / "done").touch()
            if server.wait(timeout=8) != 0:
                raise RuntimeError("The test agent did not receive the expected calls")
        finally:
            if server.poll() is None:
                server.terminate()
                server.wait(timeout=10)


if __name__ == "__main__":
    main()
