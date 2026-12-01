# xarm_description 描述模块使用指南

---

## 目录

1. [模块概述](#1-模块概述)
2. [目录结构](#2-目录结构)
3. [生成 URDF](#3-生成-urdf)
4. [修改说明](#4-修改说明)
5. [在线可视化](#5-在线可视化)
6. [常见问题排查](#6-常见问题排查)
7. [注意事项](#7-注意事项)

---

## 1. 模块概述

`xarm_description` 是 XAir 机械臂的 ROS 2 描述包，用 xacro 定义机器人的连杆、关节、惯量、网格与 `ros2_control` 接口。

单臂和双臂两个模型由**同一个** xacro 文件生成，通过参数切换：

| 模型 | 生成文件 | 说明 | 连杆数 |
|------|---------|------|:---:|
| 单臂 | `v10_generated.urdf` | 单臂 + 单夹爪 | 13 |
| 双臂 | `v10_bimanual_generated.urdf` | 双臂 + 双夹爪 + 身体 | 26 |

---

## 2. 目录结构

```text
publish/modules/src/xarm_description/
├── urdf/
│   ├── robot/v10.urdf.xacro        # 生成入口，单臂/双臂都从这里生成
│   ├── robot/xarm_robot.xacro      # 机器人总体组装宏
│   ├── arm/                        # 机械臂连杆与关节宏
│   ├── body/                       # 身体宏
│   ├── ee/                         # 末端夹爪宏
│   └── ros2_control/               # ros2_control 标签
├── config/                         # 关节限位、惯量、运动学参数（YAML）
│   ├── arm/v10/
│   ├── body/v10/
│   └── hand/xarm_hand/
├── meshes/                         # 网格文件（visual 用 .dae，collision 用 .stl）
├── launch/display_xarm.launch.py   # RViz 显示脚本
├── rviz/                           # RViz 配置
├── v10_generated.urdf              # 单臂生成产物
└── v10_bimanual_generated.urdf     # 双臂生成产物
```

---

## 3. 生成 URDF

### 3.1 环境准备

需要 ROS 2 Humble。xacro 文件内使用 `$(find xarm_description)` 定位配置与网格，因此必须先让 ROS 能够找到这个包。

**若 `publish/modules/install/` 已存在**（预置或已构建过），只需 source：

```bash
# 在 SDK 根目录打开终端
source /opt/ros/humble/setup.bash
source publish/modules/install/setup.bash
```

**若不存在**（全新克隆），先构建一次：

```bash
cd ./publish/modules
source /opt/ros/humble/setup.bash
colcon build --base-paths src/xarm_description
source install/setup.bash
```

### 3.2 生成单臂与双臂

以下命令在 **x_air_sdk 仓库根目录**下执行：

```bash
# 在 SDK 根目录打开终端
source /opt/ros/humble/setup.bash
source publish/modules/install/setup.bash

D=publish/modules/src/xarm_description

# 单臂
xacro $D/urdf/robot/v10.urdf.xacro > $D/v10_generated.urdf

# 双臂
xacro $D/urdf/robot/v10.urdf.xacro bimanual:=true > $D/v10_bimanual_generated.urdf
```

### 3.3 验证生成结果

```bash
grep -c '<link ' publish/modules/src/xarm_description/v10_generated.urdf
grep -c '<link ' publish/modules/src/xarm_description/v10_bimanual_generated.urdf
```

按上述默认参数生成时，期望输出分别为 `13` 和 `26`。修改模型或启用其他组件后，连杆数可能变化。

---

## 4. 修改说明

生成的 `.urdf` 每次都会被重新生成覆盖，**不要直接编辑它**，也不要手工维护。两种简单修改方式如下。

### 4.1 通过 xacro 参数

| 参数 | 默认值 | 说明 |
|------|--------|------|
| `bimanual` | `false` | 改为 `true` 生成双臂 |
| `ee_type` | `xarm_hand` | 改为 `none` 则不安装夹爪 |

例如生成不带夹爪的单臂：

```bash
xacro $D/urdf/robot/v10.urdf.xacro ee_type:=none > $D/v10_no_ee.urdf
```

> **注意**：`v10.urdf.xacro` 中还声明了 `xyz`、`rpy`、`parent` 等参数，但它们并未传入组装宏，**改了不起作用**。

### 4.2 通过 config/ 下的 YAML

| 文件 | 作用 | 对应 URDF 字段 |
|------|------|---------------|
| `config/arm/v10/joint_limits.yaml` | 7 个关节的位置/速度/力矩限位 | `<limit lower upper velocity effort>` |
| `config/arm/v10/inertials.yaml` | 各连杆质量、质心、惯量 | `<inertial><mass><inertia>` |
| `config/body/v10/` | 身体参数 | 同上 |
| `config/hand/xarm_hand/` | 夹爪参数 | 同上 |

例如把 `joint1` 的上限从 `3.490659` 改为 `2.0`：

```yaml
joint1:
  limit:
    lower: -1.396263
    upper: 2.0          # 修改此值
    velocity: 16.754666
    effort: 40
```

> **重要**：xacro 从**已安装目录**（`publish/modules/install/`）读取这些 YAML，不是从源码目录读取。所以修改后**必须重新构建**，否则生成结果不会变化：

```bash
cd ./publish/modules
source /opt/ros/humble/setup.bash
colcon build --base-paths src/xarm_description
source install/setup.bash
```

重新构建后再按第 3.2 节生成，改动即会生效。

---

## 5. 在线可视化

使用 [Robot Viewer](https://viewer.robotsfan.com/) 可以在浏览器中直接查看机器人模型，无需安装 ROS 或 RViz。

### 5.1 操作步骤

1. 先按第 3 节生成两个 URDF 文件
2. 打开 https://viewer.robotsfan.com/
3. 点击 **Load Folder**，或直接把整个 `xarm_description` 目录拖入页面
4. 在 **Files** 面板中双击 `v10_generated.urdf` → 显示单臂模型
5. 在 **Files** 面板中双击 `v10_bimanual_generated.urdf` → 显示双臂模型

### 5.2 查看窗口操作

- 左键拖动：旋转视角
- 右键拖动：平移视角
- 滚轮：缩放
- 点击模型上的关节后拖动：控制该关节角度
- 顶部可切换 Visual / Collision / Inertia / Axes / Joint Axes 等显示模式

### 5.3 使用要点

- **必须导入整个 `xarm_description` 目录**，不能只导入 URDF 文件。URDF 中的网格使用 `package://xarm_description/meshes/...` 引用，查看器需要同目录下的 `meshes/` 才能显示外观，否则模型会缺少网格。
- 这是第三方在线服务；如需保密请改用本地工具（如 RViz）。
- 导入目录后不会自动显示模型，需要在 Files 面板中双击对应的 URDF 文件才会加载。

---

## 6. 常见问题排查

### 6.1 报 `package 'xarm_description' not found`

**原因**：没有 source 工作空间，或 `publish/modules/install/` 不存在。

**解决**：按 3.1 节 source `publish/modules/install/setup.bash`；若该目录不存在，先执行 `colcon build --base-paths src/xarm_description` 构建一次。

### 6.2 改了 config 下的 YAML 但生成结果没变化

**原因**：xacro 从 `publish/modules/install/` 读取 YAML，源码改动未安装。

**解决**：重新执行 `colcon build --base-paths src/xarm_description` 并 source，然后重新生成。

### 6.3 在线查看器中模型没有外观，只有线框或空白

**原因**：只导入了 URDF 文件，没有导入 `meshes/` 目录。

**解决**：改为导入整个 `xarm_description` 目录（见 5.3 节）。

### 6.4 在线查看器中双击 URDF 没有反应

**原因**：文件未成功导入，或双击的不是 URDF 文件。

**解决**：确认 Files 面板中能看到 `v10_generated.urdf` 与 `v10_bimanual_generated.urdf`；若为空，重新执行 5.1 节的导入步骤。

---

## 7. 注意事项

1. **不要直接编辑生成的 URDF**：`v10_generated.urdf` 与 `v10_bimanual_generated.urdf` 都是 xacro 生成产物，修改会被下次生成覆盖，改动应落到 xacro 或 `config/` 下的 YAML。
2. **改配置后必须重新构建**：xacro 从 `publish/modules/install/` 读取 YAML 与网格，源码改动需 `colcon build` 后才生效。
3. **在线可视化需整目录导入**：URDF 的网格使用 `package://` 引用，缺少 `meshes/` 时模型无法显示外观。
4. **生成产物需一并提交**：两个 `.urdf` 文件已纳入版本管理，重新生成后请连同改动一起提交。
