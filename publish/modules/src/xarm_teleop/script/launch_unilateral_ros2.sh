#!/usr/bin/env bash
set -euo pipefail

# Resolve explicit config independently of positional CAN and --home arguments.
config_arg="${XARM_TELEOP_CONFIG_DIR:-}"
dry_run=false
positional=()
while (( $# )); do
    case "$1" in
        --config-dir) config_arg="${2:?missing config directory}"; shift ;;
        config_dir:=*) config_arg="${1#config_dir:=}" ;;
        --dry-run) dry_run=true ;;
        *) positional+=("$1") ;;
    esac
    shift
done
set -- "${positional[@]}"
ARM_SIDE=${1:-right_arm}
LEADER_CAN_IF=${2:-}
FOLLOWER_CAN_IF=${3:-}

if [[ "$ARM_SIDE" != "right_arm" && "$ARM_SIDE" != "left_arm" ]]; then
    echo "[ERROR] Invalid arm_side: $ARM_SIDE"
    echo "Usage: $0 <arm_side: right_arm|left_arm> [leader_can_if] [follower_can_if]"
    exit 1
fi

if [[ -z "$LEADER_CAN_IF" ]]; then
    LEADER_CAN_IF=$([[ "$ARM_SIDE" == "right_arm" ]] && echo "can0" || echo "can1")
fi
if [[ -z "$FOLLOWER_CAN_IF" ]]; then
    FOLLOWER_CAN_IF=$([[ "$ARM_SIDE" == "right_arm" ]] && echo "can2" || echo "can3")
fi

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
PKG_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
resolver="$PKG_ROOT/launch/teleop.launch.py"
if $dry_run; then
    exec python3 "$resolver" --config-dir "$config_arg" --dry-run
fi
CONFIG_DIR=$(python3 "$resolver" --config-dir "$config_arg")

WS_DIR=$(cd "$PKG_ROOT/../.." && pwd)
if [[ "$PKG_ROOT" == */install/xarm_teleop/share/xarm_teleop ]]; then
    WS_DIR=$(cd "$PKG_ROOT/../../../.." && pwd)
fi
PKG_PARENT2=$(cd "$PKG_ROOT/../.." 2>/dev/null && pwd || true)
PREBUILT_CANDIDATE_A="$WS_DIR/prebuilt/xarm_teleop"
PREBUILT_CANDIDATE_B="$WS_DIR"
PREBUILT_CANDIDATE_C="$PKG_PARENT2"
MODULES_ROOT_CANDIDATE=$(cd "$WS_DIR/../.." 2>/dev/null && pwd || true)
PUBLISH_SDK_ROOT_A=$(cd "$PKG_ROOT/../../../xarm_can/package" 2>/dev/null && pwd || true)
PUBLISH_SDK_ROOT_B=$(cd "$MODULES_ROOT_CANDIDATE/../xarm_can/package" 2>/dev/null && pwd || true)
SOURCE_SDK_ROOT_A="$WS_DIR/xarm_can/sdk/package"
SOURCE_SDK_ROOT_B="$PKG_ROOT/../xarm_can/sdk/package"

ROS_SETUP="/opt/ros/${ROS_DISTRO:-humble}/setup.bash"
if [[ ! -f "$ROS_SETUP" ]]; then
    echo "[ERROR] ROS setup not found: $ROS_SETUP"
    exit 1
fi
set +u
# shellcheck source=/dev/null
source "$ROS_SETUP"
set -u
for setup in \
    "$WS_DIR/install/setup.bash" \
    "$MODULES_ROOT_CANDIDATE/install/setup.bash" \
    "$MODULES_ROOT_CANDIDATE/../install/setup.bash" \
    "$MODULES_ROOT_CANDIDATE/../../install/setup.bash"; do
    if [[ -f "$setup" ]]; then
        set +u
        # shellcheck source=/dev/null
        source "$setup"
        set -u
    fi
done

add_ld_path() {
    local p="$1"
    if [[ -d "$p" ]]; then
        export LD_LIBRARY_PATH="$p${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    fi
}

add_sdk_root() {
    local root="$1"
    local lib_dir="$root/lib"
    if [[ -d "$lib_dir/$(uname -m)" ]]; then lib_dir="$lib_dir/$(uname -m)"; fi
    if [[ -f "$lib_dir/libxarm_can_sdk.so" ]]; then
        if [[ ! -f "$lib_dir/libxarm_can_sdk.so.1" ]]; then
            ln -sf libxarm_can_sdk.so "$lib_dir/libxarm_can_sdk.so.1"
        fi
        add_ld_path "$lib_dir"
    fi
}

add_ld_path "$WS_DIR/install/xarm_teleop/lib"
add_ld_path "$PREBUILT_CANDIDATE_A/lib"
add_ld_path "$PREBUILT_CANDIDATE_B/lib"
add_ld_path "$PREBUILT_CANDIDATE_C/lib"
add_ld_path "$PREBUILT_CANDIDATE_A/lib/$(uname -m)"
add_ld_path "$WS_DIR/src/xarm_teleop/prebuilt/xarm_teleop/lib/$(uname -m)"
add_sdk_root "$WS_DIR/src/xarm_can/sdk/package"
add_sdk_root "$WS_DIR/../xarm_can/package"
add_sdk_root "$SOURCE_SDK_ROOT_A"
add_sdk_root "$SOURCE_SDK_ROOT_B"
if [[ -n "$PUBLISH_SDK_ROOT_A" ]]; then
    add_sdk_root "$PUBLISH_SDK_ROOT_A"
fi
if [[ -n "$PUBLISH_SDK_ROOT_B" ]]; then
    add_sdk_root "$PUBLISH_SDK_ROOT_B"
fi

if ! ros2 pkg executables xarm_teleop | grep -q unilateral_control_ros2; then
    echo "[ERROR] ROS2 executable not found: xarm_teleop/unilateral_control_ros2"
    echo "Please build xarm_teleop first."
    exit 1
fi

echo "[INFO] Launching unilateral control ROS2 node..."
model_dir=$(mktemp -d)
MODEL_PATH="$model_dir/teleop_model.urdf"
trap 'python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$model_dir"' EXIT
python3 "$resolver" --config-dir "$CONFIG_DIR" --model-out "$MODEL_PATH"
CONFIG_DIR="$model_dir/runtime_config"
ros2 run xarm_teleop unilateral_control_ros2 --ros-args \
    -p leader_urdf_path:="$MODEL_PATH" \
    -p follower_urdf_path:="$MODEL_PATH" \
    -p arm_side:="$ARM_SIDE" \
    -p leader_can_if:="$LEADER_CAN_IF" \
    -p follower_can_if:="$FOLLOWER_CAN_IF" \
    -p config_dir:="$CONFIG_DIR"
