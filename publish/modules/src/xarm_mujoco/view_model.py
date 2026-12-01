#!/usr/bin/env python3
"""Open one of the converted XArm MJCF models in the MuJoCo viewer."""

from __future__ import annotations

import argparse
from pathlib import Path

import mujoco
import mujoco.viewer


HERE = Path(__file__).resolve().parent


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "model",
        nargs="?",
        default="xarm_v10.xml",
        help="MJCF filename or path (default: xarm_v10.xml)",
    )
    args = parser.parse_args()

    model_path = Path(args.model)
    if not model_path.is_absolute():
        model_path = HERE / model_path

    model = mujoco.MjModel.from_xml_path(str(model_path))
    data = mujoco.MjData(model)
    mujoco.viewer.launch(model, data)


if __name__ == "__main__":
    main()
