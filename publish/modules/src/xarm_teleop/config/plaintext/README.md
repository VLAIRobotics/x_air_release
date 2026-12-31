# X1 Teleop 辨识

将标定工具导出的 `leader.calibration.yaml` 复制到此目录或该机械臂专用的配置目录，
在同目录的 `leader.yaml` 设置 `GravityCalibrationFile: leader.calibration.yaml`。
启动时可通过 `--config-dir` 为不同主臂选择不同目录。默认使用基础 KDL。
从臂使用 `follower.yaml` 的控制参数。x86_64 与 aarch64 均使用对应架构的一对预编译库。
