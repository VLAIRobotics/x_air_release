# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

"""
teleop.launch.py  —  xarm_teleop 统一启动文件

支持四种运行模式：
  unilateral      单边遥操作（Leader → Follower）
  bilateral       双边力反馈遥操作
  gravity         重力补偿示教模式
  unilateral_ros2 单边遥操作 + ROS2 关节状态发布

用法（由 start_xarm_teleop.sh 调用）：
  ros2 launch xarm_teleop teleop.launch.py \\
      mode:=unilateral arm_side:=right_arm \\
      leader_can:=can0 follower_can:=can2 \\
      config_dir:=/path/to/config

控制器启动时从 xarm_description 展开双臂 URDF。
"""

import os
import shutil
import hashlib
import subprocess
import tempfile

import yaml
from pathlib import Path


def workspace_root():
    package = Path(__file__).resolve().parents[1]
    if package.parent.name == "src":
        workspace = package.parents[1]
    else:
        root = next((p for p in package.parents if p.name in ("install", "prebuilt")), None)
        workspace = root.parent if root else package.parents[1]
    return workspace


def runtime_env():
    ws = workspace_root()
    arch = os.uname().machine
    paths = [ws.parent / "xarm_can/package/lib" / arch,
             ws / "src/xarm_can/sdk/package/lib" / arch,
             ws / "src/xarm_can/sdk/package/lib",
             ws / "src/xarm_teleop/prebuilt/xarm_teleop/lib" / arch,
             ws / "prebuilt/xarm_teleop/lib" / arch]
    entries = [str(p) for p in paths if p.is_dir()]
    entries.extend(filter(None, os.environ.get("LD_LIBRARY_PATH", "").split(":")))
    return {"LD_LIBRARY_PATH": ":".join(entries)}


def resolve_config(explicit=""):
    package = Path(__file__).resolve().parents[1]
    workspace = workspace_root()
    explicit = explicit or os.environ.get("XARM_TELEOP_CONFIG_DIR")
    candidates = [Path(explicit)] if explicit else [
        workspace / "src/xarm_teleop/config",
        workspace / "install/xarm_teleop/share/xarm_teleop/config",
        workspace / "prebuilt/xarm_teleop/share/xarm_teleop/config",
        workspace / "src/xarm_teleop/prebuilt/xarm_teleop/share/xarm_teleop/config",
        workspace / "share/xarm_teleop/config",
        package / "config",
    ]
    if not explicit and os.uname().machine in ("x86_64", "aarch64"):
        candidates = [folder / "plaintext" for folder in candidates] + candidates
    required = ("leader.yaml", "follower.yaml")
    for folder in candidates:
        if all((folder / name).is_file() for name in required):
            return folder.resolve()
    raise RuntimeError(f"配置目录缺少 {required}: {candidates}")


def generate_model(folder, output):
    if os.uname().machine not in ("x86_64", "aarch64") and (folder / "teleop_model.urdf").is_file():
        shutil.copyfile(folder / "teleop_model.urdf", output)
        runtime_config = output.parent / "runtime_config"
        runtime_config.mkdir(mode=0o700)
        for path in folder.glob("*.yaml"):
            shutil.copyfile(path, runtime_config / path.name)
        return hashlib.sha256(output.read_bytes()).hexdigest()

    workspace = workspace_root()
    # Use the source description when present, including its YAML and mesh paths.
    source = workspace / "src/xarm_description"
    with tempfile.TemporaryDirectory(prefix="xarm-description-") as overlay:
        prefix = Path(overlay)
        if (source / "urdf/robot/v10.urdf.xacro").is_file():
            index = prefix / "share/ament_index/resource_index/packages"
            index.mkdir(parents=True)
            (index / "xarm_description").touch()
            (prefix / "share/xarm_description").symlink_to(source, target_is_directory=True)
            cwd = workspace
            xacro = "src/xarm_description/urdf/robot/v10.urdf.xacro"
            env = dict(os.environ)
            env["AMENT_PREFIX_PATH"] = os.pathsep.join(
                filter(None, (overlay, env.get("AMENT_PREFIX_PATH"))))
        else:
            from ament_index_python.packages import get_package_share_directory
            cwd = Path(get_package_share_directory("xarm_description"))
            xacro = "urdf/robot/v10.urdf.xacro"
            env = os.environ.copy()
        output = Path(output).resolve()
        subprocess.run(["xacro", xacro, "bimanual:=true", "-o", str(output)],
                       cwd=cwd, env=env, check=True)
    digest = hashlib.sha256(output.read_bytes()).hexdigest()
    runtime_config = output.parent / "runtime_config"
    runtime_config.mkdir(mode=0o700)
    for role in ("leader", "follower"):
        cfg = yaml.safe_load((folder / f"{role}.yaml").read_text()) or {}
        if "GravityCalibrationFile" in cfg:
            path = cfg["GravityCalibrationFile"]
            if role != "leader" or not isinstance(path, str) or not path.strip():
                raise ValueError(f"{role}.yaml 的 GravityCalibrationFile 无效")
            cfg["GravityCalibrationFile"] = str((folder / path).resolve(strict=True))
        model_path = cfg.pop("GravityModelFile", None)
        if model_path is not None:
            if not isinstance(model_path, str) or not model_path or "GravityModel" in cfg:
                raise ValueError(f"{role}.yaml 的 GravityModelFile 无效或与 GravityModel 重复")
            model_file = folder / model_path
            cfg["GravityModel"] = yaml.safe_load(model_file.read_text())
        model = cfg.get("GravityModel")
        if model_path is not None and not isinstance(model, dict):
            raise ValueError(f"{role}.yaml 引用的辨识文件必须包含 GravityModel 的字段")
        if model is not None and not isinstance(model, dict):
            raise ValueError(f"{role}.yaml 的 GravityModel 必须是映射")
        if model is not None and model.get("arm_role") != role:
            raise ValueError(f"{role}.yaml 的 GravityModel 主从角色不匹配")
        (runtime_config / f"{role}.yaml").write_text(yaml.safe_dump(cfg, sort_keys=False))
    return digest


def dry_run(folder):
    with tempfile.TemporaryDirectory(prefix="xarm-teleop-check-") as directory:
        digest = generate_model(folder, Path(directory) / "teleop_model.urdf")
    print(f"config_dir={folder} urdf_source=xarm_description sha256={digest}")


# Shell launchers resolve the same paths before loading ROS or touching the SDK.
if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("--config-dir", default="")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--model-out", type=Path)
    args = parser.parse_args()
    folder = resolve_config(args.config_dir)
    if args.dry_run:
        dry_run(folder)
    elif args.model_out:
        generate_model(folder, args.model_out)
    else:
        print(folder)
    raise SystemExit(0)


from ament_index_python.packages import get_package_prefix
from launch import LaunchDescription
from launch.actions import DeclareLaunchArgument, ExecuteProcess, OpaqueFunction, RegisterEventHandler
from launch.event_handlers import OnShutdown
from launch.substitutions import LaunchConfiguration
from launch_ros.actions import Node


# ─────────────────────────────────────────────────────────────────────────────
# OpaqueFunction：根据 mode 参数决定启动哪个节点/进程
# ─────────────────────────────────────────────────────────────────────────────
def _launch_setup(context, *args, **kwargs):
    mode        = LaunchConfiguration("mode").perform(context)
    arm_side    = LaunchConfiguration("arm_side").perform(context)
    leader_can  = LaunchConfiguration("leader_can").perform(context)
    follower_can = LaunchConfiguration("follower_can").perform(context)
    config_dir  = LaunchConfiguration("config_dir").perform(context)
    home_position = LaunchConfiguration("home_position").perform(context)

    folder = resolve_config(config_dir)
    if LaunchConfiguration("dry_run", default="false").perform(context).lower() == "true":
        dry_run(folder)
        return []
    config_dir = str(folder)
    model_dir = tempfile.TemporaryDirectory(prefix="xarm-teleop-")
    context.register_event_handler(OnShutdown(on_shutdown=lambda *_: model_dir.cleanup()))
    model = Path(model_dir.name) / "teleop_model.urdf"
    generate_model(folder, model)
    config_dir = str(model.parent / "runtime_config")
    leader_urdf = follower_urdf = str(model)

    # 找到 xarm_teleop 可执行文件目录
    pkg_lib_dir = os.path.join(
        get_package_prefix("xarm_teleop"), "lib", "xarm_teleop"
    )

    print(f"[teleop.launch] 模式={mode}  臂侧={arm_side}  "
          f"Leader={leader_can}  Follower={follower_can}")

    if mode == "unilateral_ros2":
        # ── ROS2 节点模式：通过 parameters 传参 ──────────────────────────────
        return [Node(
            package="xarm_teleop",
            executable="unilateral_control_ros2",
            name="xarm_teleop_node",
            additional_env=runtime_env(),
            output="screen",
            parameters=[{
                "leader_urdf_path":   leader_urdf,
                "follower_urdf_path": follower_urdf,
                "arm_side":           arm_side,
                "leader_can_if":      leader_can,
                "follower_can_if":    follower_can,
                "config_dir":         config_dir,
                "home_position":      home_position,
            }],
        )]

    elif mode == "gravity":
        # gravity_comp <arm_side> <can_if> <urdf_path> [config_dir]
        exe = os.path.join(pkg_lib_dir, "gravity_comp")
        return [ExecuteProcess(
            cmd=[exe, arm_side, leader_can, leader_urdf, config_dir],
            additional_env=runtime_env(),
            output="screen",
        )]

    elif mode == "bilateral":
        # bilateral_control <leader_urdf> <follower_urdf> <arm_side>
        #                   <leader_can> <follower_can> [config_dir]
        exe = os.path.join(pkg_lib_dir, "bilateral_control")
        return [ExecuteProcess(
            cmd=[exe, leader_urdf, follower_urdf,
                 arm_side, leader_can, follower_can, config_dir],
            additional_env=runtime_env(),
            output="screen",
        )]

    else:
        # unilateral (默认)
        # unilateral_control <leader_urdf> <follower_urdf> <arm_side>
        #                    <leader_can> <follower_can> [config_dir]
        exe = os.path.join(pkg_lib_dir, "unilateral_control")
        return [ExecuteProcess(
            cmd=[exe, leader_urdf, follower_urdf,
                 arm_side, leader_can, follower_can, config_dir] + (["--home", home_position] if home_position else []),
            additional_env=runtime_env(),
            output="screen",
        )]


# ─────────────────────────────────────────────────────────────────────────────
# LaunchDescription
# ─────────────────────────────────────────────────────────────────────────────
def generate_launch_description():
    return LaunchDescription([
        DeclareLaunchArgument(
            "mode",
            default_value="unilateral",
            description="运行模式: unilateral | bilateral | gravity | unilateral_ros2",
        ),
        DeclareLaunchArgument(
            "arm_side",
            default_value="right_arm",
            description="机械臂侧别: right_arm | left_arm",
        ),
        DeclareLaunchArgument(
            "leader_can",
            default_value="can0",
            description="Leader 臂 CAN 接口，如 can0",
        ),
        DeclareLaunchArgument(
            "follower_can",
            default_value="can2",
            description="Follower 臂 CAN 接口，如 can2",
        ),
        DeclareLaunchArgument(
            "config_dir",
            default_value="",
            description="配置目录路径（留空按源码、安装、预编译顺序查找）",
        ),
        DeclareLaunchArgument("home_position", default_value=""),
        DeclareLaunchArgument("dry_run", default_value="false"),
        OpaqueFunction(function=_launch_setup),
    ])
