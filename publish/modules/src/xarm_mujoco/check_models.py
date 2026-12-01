#!/usr/bin/env python3
"""Load and simulate every converted XArm MJCF model."""

from pathlib import Path

import mujoco


def main() -> None:
    directory = Path(__file__).resolve().parent
    for path in sorted(directory.glob("*.xml")):
        model = mujoco.MjModel.from_xml_path(str(path))
        data = mujoco.MjData(model)
        for _ in range(2000):
            mujoco.mj_step(model, data)
        print(
            f"{path.name}: OK "
            f"(nq={model.nq}, nv={model.nv}, nu={model.nu}, "
            f"bodies={model.nbody}, geoms={model.ngeom})"
        )


if __name__ == "__main__":
    main()
