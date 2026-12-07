#!/usr/bin/env python3
"""Compile every top-level .sol file and dump ABI plus bytecode into build/."""

import json
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "build"


def require_solc() -> str:
    binary = shutil.which("solc")
    if binary is None:
        sys.exit("solc not found on PATH; install solc 0.8.20 or newer")
    return binary


def solc_version(binary: str) -> str:
    result = subprocess.run(
        [binary, "--version"], check=True, capture_output=True, text=True
    )
    return result.stdout.strip().splitlines()[-1]


def compile_source(binary: str, source: Path) -> dict:
    result = subprocess.run(
        [binary, "--combined-json", "abi,bin", str(source)],
        check=True,
        capture_output=True,
        text=True,
    )
    return json.loads(result.stdout)


def load_abi(raw) -> list:
    if isinstance(raw, str):
        return json.loads(raw)
    return raw


def main() -> int:
    binary = require_solc()
    print(f"solc {solc_version(binary)}")
    BUILD.mkdir(exist_ok=True)

    sources = sorted(ROOT.glob("*.sol"))
    if not sources:
        sys.exit("no .sol sources found next to scripts/")

    for source in sources:
        payload = compile_source(binary, source)
        for key, artifact in payload["contracts"].items():
            name = key.rsplit(":", 1)[-1]
            abi = load_abi(artifact["abi"])
            binary_hex = artifact["bin"]
            (BUILD / f"{name}.abi").write_text(json.dumps(abi, indent=2) + "\n")
            (BUILD / f"{name}.bin").write_text(binary_hex + "\n")
            print(f"{name}: {len(abi)} abi entries, {len(binary_hex) // 2} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
