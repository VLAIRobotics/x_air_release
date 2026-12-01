# XArm SDK 使用入口

适用版本：Air、Pro、Max。请从解压后的 SDK 根目录打开终端；以下项目路径均相对于 SDK 根目录。

## 1. 环境准备

- Ubuntu 22.04、ROS2 Humble、Python 3.10。
- 安装系统构建工具、colcon 和 rosdep：

```bash
sudo apt update
sudo apt install build-essential cmake git python3-colcon-common-extensions python3-rosdep python3-pip
```

首次使用 rosdep 时执行 `sudo rosdep init`（已初始化则跳过），然后执行 `rosdep update`。
使用与 ROS2 兼容的 Python 环境。相机功能还需要 Intel RealSense 驱动、设备枚举工具和设备访问权限。

## 2. 整体编译

从 SDK 根目录执行：

```bash
# 首次部署：安装预编译遥操作库的 yaml-cpp 0.8 依赖
bash ./scripts/install_yaml_cpp_08.sh
source /opt/ros/humble/setup.bash
cd ./publish/modules
export XARM_SDK_ROOT="$(cd ../xarm_can/package && pwd)"
rosdep install --from-paths src --ignore-src -r -y --rosdistro humble
colcon build --cmake-args -DBUILD_TESTING=OFF
source ./install/setup.bash
cd ../..
```

也可用 `colcon build`，包含默认开启的测试构建。确认构建结束没有失败或中止的包后再继续。
整体编译覆盖当前版本提供的 ROS2 包；UI 等 Python 脚本无需编译，CAN SDK 使用随包提供的动态库。
如果 SDK 随附其他电脑的 build/install 目录，请在当前电脑重新构建；旧的 CMake 缓存路径冲突时，先移走旧 build/install/log 目录再构建。

## 3. 启动 UI

在上述同一终端、SDK 根目录执行：

```bash
python3 -m pip install -r ./publish/modules/src/xarm_ui/requirements.txt
python3 -c 'import flask, flask_socketio; print("UI 依赖正常")'
cd ./publish/modules/src/xarm_ui
bash start_ui.sh
```

打开 [http://localhost:5000](http://localhost:5000)，保持终端运行。按 `Ctrl+C` 停止 UI。
端口占用时，在 UI 目录使用 `XARM_UI_PORT=5001 bash start_ui.sh`，并访问对应端口。

新开终端后，从 SDK 根目录重新加载环境：

```bash
source /opt/ros/humble/setup.bash
source ./publish/modules/install/setup.bash
```

## 4. Pro/Max 相机检查与预览

Air 提供基础控制 UI；多相机管理与机械臂数据采集属于 Pro/Max。Air 跳过本节。
在已加载环境的终端执行：

```bash
python3 -c 'import rclpy, sensor_msgs, numpy, cv2; print("预览依赖正常")'
command -v rs-enumerate-devices
ros2 pkg prefix multi_realsense
ros2 run multi_realsense check_cameras.py
```

Python 检查通过不代表相机 ROS2 包已构建。若包不存在，先检查当前版本是否包含相机模块，并确认第 2 节编译、环境加载成功。
网页进入“数据采集”，依次点击“检查相机”、选择各位置序列号、“启动相机”，即可查看预览，无需开始录制。
刷新网页后可点击“开始 / 重连预览”。话题存在但 `Publisher count: 0` 表示仍无相机发布图像。

## 5. 分模块使用说明

- [CAN SDK](docs/用户使用文档/01_xarm_can_SDK使用文档.md)
- [ROS2 控制](docs/用户使用文档/02_xarm_ros2使用文档.md)
- [遥操作](docs/用户使用文档/03_xarm_teleop使用文档.md)
- [动作模块](docs/用户使用文档/04_xarm_action使用文档.md)
- [UI、相机预览与排查](docs/用户使用文档/06_xarm_ui使用文档.md)
- [MuJoCo](docs/用户使用文档/07_xarm_mujoco使用文档.md)
- [机器人模型](docs/用户使用文档/08_xarm_description使用文档.md)

## 可选：CAN Python 接口

在目标 CPython 3.10 环境、SDK 根目录执行 `bash ./scripts/install_can_python.sh`，
即可提供 `import xarm_can`（Linux x86_64/aarch64）。该步骤不运行电机，
也不安装 LeRobot；完整说明见 `publish/xarm_can/python/README.md`。
