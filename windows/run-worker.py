# SPDX-License-Identifier: MIT
"""Run a packaged worker with the private Windows Python runtime."""

import runpy
import sys
from pathlib import Path


def main() -> None:
    component, module, *arguments = sys.argv[1:]
    if component not in {"app", "translator"} or not module.startswith("workers."):
        raise SystemExit("Invalid More News worker entry point")
    sys.path.insert(0, str(Path(__file__).resolve().parent / component))
    sys.argv = [module, *arguments]
    runpy.run_module(module, run_name="__main__", alter_sys=True)


if __name__ == "__main__":
    main()
