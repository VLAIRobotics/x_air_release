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
HOME_ARGS=()

# 收集第 4 个参数起的 --home 选项
shift 3 || true
while [[ $# -gt 0 ]]; do
    case "$1" in
        --home)
            HOME_ARGS+=(--home "$2")
            shift 2
            ;;
        *)
            shift
            ;;
    esac
done

if [[ "$ARM_SIDE" != "right_arm" && "$ARM_SIDE" != "left_arm" ]]; then
    echo "[ERROR] Invalid arm_side: $ARM_SIDE"
    echo "Usage: $0 <arm_side: right_arm|left_arm> [leader_can_if] [follower_can_if] [--home j1,j2,j3,j4,j5,j6,j7]"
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
if [[ -f "$ROS_SETUP" ]]; then
    set +u
    # shellcheck source=/dev/null
    source "$ROS_SETUP"
    set -u
fi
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

add_ld_path "/usr/local/lib"
add_ld_path "$WS_DIR/install/xarm_teleop/lib"
add_ld_path "$PREBUILT_CANDIDATE_A/lib"
add_ld_path "$PREBUILT_CANDIDATE_B/lib"
add_ld_path "$PREBUILT_CANDIDATE_C/lib"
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

BIN_PATH=""
for p in \
    "$WS_DIR/install/xarm_teleop/lib/xarm_teleop/unilateral_control" \
    "$PREBUILT_CANDIDATE_A/bin/unilateral_control" \
    "$PREBUILT_CANDIDATE_B/bin/unilateral_control" \
    "$PREBUILT_CANDIDATE_C/bin/unilateral_control"; do
    if [[ -f "$p" ]]; then
        BIN_PATH="$p"
        break
    fi
done
if [[ -z "$BIN_PATH" ]]; then
    echo "[ERROR] unilateral_control not found in install or prebuilt directories."
    exit 1
fi

# Check binary
if [ ! -f "$BIN_PATH" ]; then
    echo "[ERROR] Compiled binary not found at: $BIN_PATH"
    exit 1
fi

if [ ! -x "$BIN_PATH" ]; then
    echo "[WARN] Binary is not executable, trying: chmod +x $BIN_PATH"
    if ! chmod +x "$BIN_PATH"; then
        echo "[ERROR] Failed to make binary executable: $BIN_PATH"
        exit 1
    fi
fi

# Source ROS 2
set +u
# shellcheck source=/dev/null
if [[ -f "$WS_DIR/install/setup.bash" ]]; then source "$WS_DIR/install/setup.bash"; fi
set -u

# 在 ROS 环境加载完毕后，优先使用与安装版可执行文件配套的控制库。
if [[ "$BIN_PATH" == "$WS_DIR/install/xarm_teleop/lib/xarm_teleop/unilateral_control" ]]; then
    add_ld_path "$WS_DIR/install/xarm_teleop/lib"
fi
add_ld_path "$PREBUILT_CANDIDATE_A/lib/$(uname -m)"
add_ld_path "$WS_DIR/src/xarm_teleop/prebuilt/xarm_teleop/lib/$(uname -m)"
add_sdk_root "$WS_DIR/../xarm_can/package"
echo "[INFO] Launching unilateral control: $BIN_PATH"
model_dir=$(mktemp -d)
MODEL_PATH="$model_dir/teleop_model.urdf"
trap 'python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$model_dir"' EXIT
python3 "$resolver" --config-dir "$CONFIG_DIR" --model-out "$MODEL_PATH"
CONFIG_DIR="$model_dir/runtime_config"
"$BIN_PATH" \
    "$MODEL_PATH" "$MODEL_PATH" \
    "$ARM_SIDE" "$LEADER_CAN_IF" "$FOLLOWER_CAN_IF" \
    "$CONFIG_DIR" "${HOME_ARGS[@]+"${HOME_ARGS[@]}"}"
