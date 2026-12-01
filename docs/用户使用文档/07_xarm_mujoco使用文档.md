# xarm_mujoco 仿真例程使用指南

---

## 目录

1. [模块概述](#1-模块概述)
2. [目录结构](#2-目录结构)
3. [运行前准备](#3-运行前准备)
4. [运行例程](#4-运行例程)
5. [常见问题排查](#5-常见问题排查)
6. [注意事项](#6-注意事项)

---

## 1. 模块概述

`xarm_mujoco` 提供 XAir 机械臂的 MuJoCo 仿真模型与查看例程，包含单臂和双臂两个例程，用于在仿真窗口中查看机械臂结构、检查关节活动范围。模块不依赖 CAN 硬件和 ROS2。

| 例程 | 模型文件 | 说明 | 关节数 |
|------|---------|------|:---:|
| 单臂 | `xarm_v10.xml` | 单臂 + 单夹爪 | 9 |
| 双臂 | `xarm_v10_bimanual.xml` | 双臂 + 双夹爪 + 身体 | 18 |

---

## 2. 目录结构

```text
publish/modules/src/xarm_mujoco/
├── README.md                    # 模块说明
├── view_model.py                # 例程：打开模型查看窗口
├── check_models.py              # 例程：模型加载自检
├── xarm_v10.xml                 # 单臂模型
├── xarm_v10_bimanual.xml        # 双臂模型
└── meshes/                      # 网格文件
```

> **注意**：XML 通过相对路径 `meshes/` 加载网格，**只能整体移动模块目录，不要单独复制 XML 文件**。

---

## 3. 运行前准备

### 3.1 环境要求

- Linux
- Python 3.10 或更高版本
- 支持 OpenGL 的图形环境

### 3.2 安装依赖

```bash
pip3 install "mujoco>=3.0"
```

### 3.3 验证安装

```bash
python3 -c "import mujoco; print(mujoco.__version__)"
```

期望输出形如 `3.12.0`。

---

## 4. 运行例程

以下命令均在 **x_air_sdk 仓库根目录**下执行。

### 4.1 单臂例程

```bash
python3 publish/modules/src/xarm_mujoco/view_model.py
```

不带参数时默认加载单臂模型，运行后会弹出查看窗口，关闭窗口即退出。

### 4.2 双臂例程

```bash
python3 publish/modules/src/xarm_mujoco/view_model.py xarm_v10_bimanual.xml
```

模型参数相对模块目录解析，直接写文件名即可，无需填写完整路径。

### 4.3 模型自检

不依赖图形环境，用于确认模型与网格文件完整：

```bash
python3 publish/modules/src/xarm_mujoco/check_models.py
```

该例程会加载两个模型并各运行 2000 步仿真。期望输出：

```text
xarm_v10.xml: OK (nq=9, nv=9, nu=9, bodies=11, geoms=12)
xarm_v10_bimanual.xml: OK (nq=18, nv=18, nu=18, bodies=20, geoms=25)
```

### 4.4 查看窗口操作

- 鼠标左键拖动：旋转视角
- 鼠标右键拖动：平移视角
- 滚轮：缩放
- 鼠标拖动模型刚体：施加扰动力，用于检查关节活动范围与碰撞

---

## 5. 常见问题排查

### 5.1 提示找不到 mesh 文件

**原因**：XML 被单独复制，或 `meshes/` 不在 XML 所在目录。

**解决**：保持整个 `xarm_mujoco/` 目录结构，不要单独移动 XML 文件。

### 5.2 提示 `No module named 'mujoco'`

**原因**：未安装 MuJoCo 依赖，或用错了 Python 环境。

**解决**：

```bash
pip3 install "mujoco>=3.0"
```

### 5.3 查看窗口无法打开

**现象**：出现 GLFW、OpenGL 或 `DISPLAY` 相关错误。

**原因**：当前环境没有图形桌面。

**排查步骤**：
1. 确认 `echo $DISPLAY` 有输出（如 `:0`）
2. 确认在图形桌面会话中运行，而不是纯 SSH 会话
3. 远程连接需配置 X11 转发或虚拟显示；无法配置时改用 4.3 节的模型自检

---

## 6. 注意事项

1. **路径**：`meshes/` 与 XML 必须保持同目录结构，整体移动模块，不要只复制 XML。
2. **例程为纯查看**：两个例程只负责显示模型，不施加任何控制，机械臂零位即自然垂挂姿态。
3. **拖动不等于控制**：窗口内拖动模型刚体施加的是外部扰动力，用于检查动力学与碰撞，不等同于关节位置控制。
4. **仿真用途**：本模块用于结构确认与算法验证，实际部署前请以真机测试为准。
