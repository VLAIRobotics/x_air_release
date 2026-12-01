# xarm_mujoco 模块使用指南

---

## 目录

1. [功能说明](#1-功能说明)
2. [安装准备](#2-安装准备)
3. [目录结构](#3-目录结构)
4. [启动模型](#4-启动模型)
5. [模型与控制接口](#5-模型与控制接口)
6. [Python 调用示例](#6-python-调用示例)
7. [模型检查](#7-模型检查)
8. [碰撞模型说明](#8-碰撞模型说明)
9. [常见问题排查](#9-常见问题排查)

---

## 1. 功能说明

`xarm_mujoco` 提供 XAir 机械臂的 MuJoCo MJCF 模型，可用于运动学验证、动力学仿真、控制算法开发和强化学习环境搭建。

模块包含两种固定基座模型：

| 模型文件 | 说明 | 关节自由度 | 执行器数量 |
|---|---|---:|---:|
| `xarm_v10.xml` | 单臂及夹爪 | 9 | 9 |
| `xarm_v10_bimanual.xml` | 双臂、双夹爪及身体 | 18 | 18 |

两个模型均启用重力：

```xml
gravity="0 0 -9.81"
```

## 2. 安装准备

### 2.1 环境要求

- Linux
- Python 3.10 或更高版本
- 支持 OpenGL 的图形环境
- MuJoCo Python 包 3.0 或更高版本

### 2.2 安装依赖

Python 依赖：

| 软件包 | 版本要求 |
|---|---|
| `mujoco` | `>= 3.0` |

安装命令：

```bash
cd /path/to/xarm_mujoco
python3 -m pip install "mujoco>=3.0"
```

验证 MuJoCo 是否可导入：

```bash
python3 -c "import mujoco; print(mujoco.__version__)"
```

## 3. 目录结构

```text
xarm_mujoco/
├── README.md
├── view_model.py
├── check_models.py
├── xarm_v10.xml
├── xarm_v10_bimanual.xml
└── meshes/
    ├── body_link0_symp.stl
    ├── finger.stl
    ├── hand.stl
    └── link0_symp.stl ... link7_symp.stl
```

MJCF 通过相对路径 `meshes/` 加载网格，因此可以整体移动模块目录。不要只复制 XML 文件。

## 4. 启动模型

### 4.1 单臂模型

```bash
cd /path/to/xarm_mujoco
python3 view_model.py
```

也可以显式指定模型：

```bash
python3 view_model.py xarm_v10.xml
```

### 4.2 双臂模型

```bash
python3 view_model.py xarm_v10_bimanual.xml
```

关闭 MuJoCo Viewer 窗口即可退出。

## 5. 模型与控制接口

### 5.1 单臂执行器顺序

```text
xarm_joint1
xarm_joint2
xarm_joint3
xarm_joint4
xarm_joint5
xarm_joint6
xarm_joint7
xarm_finger_joint1
xarm_finger_joint2
```

### 5.2 双臂执行器顺序

双臂模型依次排列：

1. `xarm_left_joint1` 到 `xarm_left_joint7`
2. `xarm_left_finger_joint1`、`xarm_left_finger_joint2`
3. `xarm_right_joint1` 到 `xarm_right_joint7`
4. `xarm_right_finger_joint1`、`xarm_right_finger_joint2`

模型当前使用 `motor` 执行器。`data.ctrl` 表示施加到关节的力或力矩，不是目标关节角度。控制值受到 XML 中 `ctrlrange` 和 `actuatorfrcrange` 限制。

## 6. Python 调用示例

以下示例加载单臂模型并运行 1000 个仿真步：

```python
from pathlib import Path

import mujoco

model_path = Path("/path/to/xarm_mujoco/xarm_v10.xml")
model = mujoco.MjModel.from_xml_path(str(model_path))
data = mujoco.MjData(model)

# data.ctrl[:] 可设置各关节的力或力矩输入
data.ctrl[:] = 0.0

for _ in range(1000):
    mujoco.mj_step(model, data)

print("关节位置:", data.qpos)
print("关节速度:", data.qvel)
```

查询执行器名称及顺序：

```python
import mujoco

for actuator_id in range(model.nu):
    name = mujoco.mj_id2name(
        model,
        mujoco.mjtObj.mjOBJ_ACTUATOR,
        actuator_id,
    )
    print(actuator_id, name)
```

## 7. 模型检查

运行发布包自带的检查脚本：

```bash
cd /path/to/xarm_mujoco
python3 check_models.py
```

脚本会加载单臂和双臂 MJCF，并分别运行 2000 个仿真步。正常输出示例：

```text
xarm_v10.xml: OK (...)
xarm_v10_bimanual.xml: OK (...)
```

## 8. 碰撞模型说明

- 机械臂 link 和夹爪使用简化 STL 网格参与碰撞。
- 相邻关节外壳之间存在设计重叠，MJCF 已通过 `<contact><exclude>` 排除对应的机构内部碰撞。
- 双臂身体的原始 STL 是非凸网格，仅用于显示。
- 身体碰撞使用隐藏胶囊体，避免非凸网格整体凸包造成异常吸附和接触抖动。
- 双臂模型在胸部下方增加了一根灰色方形支撑柱（截面 60 mm × 60 mm，与胸部底面等大），从地面连接到胸部底面。
- 模型使用 Newton 求解器、隐式快速积分和软化接触参数，以提高接触稳定性。

身体胶囊体是原始身体轮廓的近似。如果应用需要更精确的身体碰撞范围，可以将身体拆分为多个 box、capsule 或凸网格，但应避免直接用一个复杂非凸 mesh 参与碰撞。

## 9. 常见问题排查

### 9.1 提示找不到 mesh 文件

**原因：** XML 被单独复制，或者 `meshes/` 不在 XML 所在目录。

**解决：** 保持整个 `xarm_mujoco/` 目录结构，不要单独移动 XML。

### 9.2 Viewer 无法打开

如果出现 GLFW、OpenGL 或 `DISPLAY` 相关错误，请确认当前系统存在图形桌面，并在图形终端中运行。远程连接时需要正确配置 X11、Wayland 转发或虚拟显示。

### 9.3 机械臂启动后受重力运动

当前执行器是力矩电机，默认控制输入为 0，不会自动保持初始姿态。需要由上层程序提供重力补偿、PD 控制或轨迹控制。

### 9.4 鼠标拖动与关节控制不同

MuJoCo Viewer 中的鼠标拖动会向选中的刚体施加扰动力，主要用于检查动力学和碰撞。它不会修改执行器目标，也不等同于关节位置控制。

---
