#!/usr/bin/env python3
"""Run core and bridge tests with synthetic data inside this checkout."""
import sys

sys.dont_write_bytecode = True
from common import META, SOURCE, WORK, run, tool


def main():
    WORK.mkdir(parents=True, exist_ok=True)
    for crate in ["rust-core", "rust-bridge"]:
        output = run([tool("cargo"), "+" + META["rust_version"], "test", "--offline", "--locked"],
                     cwd=SOURCE / crate, log=WORK / (crate + "-tests.log"))
        print(crate)
        for line in output.splitlines():
            if line.startswith("test result:"):
                print(line)


if __name__ == "__main__":
    main()
