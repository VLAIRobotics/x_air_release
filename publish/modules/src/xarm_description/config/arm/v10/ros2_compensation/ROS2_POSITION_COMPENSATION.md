# ROS2 位置模式补偿

本目录只使用 ros2_compensation.yaml。标定工具导出同名文件，内含左右臂 model、相机状态和各臂开关。替换后核对腕部相机和开关并重新启动。左右臂的启用状态以 YAML 为准。启用时分别配置倍率和 max_extra_nm。

动态摩擦使用 friction_fc_nm、friction_fv_nm_s_rad 和 friction_k_s_rad。每项按 J1 至 J7 排列。这些系数来自摩擦辨识，重力标定不会生成它们。位置模式只叠加一次基础 KDL、辨识差值和摩擦补偿。力矩模式由上层控制器供给力矩。

摩擦补偿先乘整臂倍率 friction_scale，再乘各关节的 friction_joint_enable 和 friction_joint_scale。默认沿用 X1 遥操作的 J1 关闭、J2 至 J7 开启和原有倍率。导出的重力结果会保留模板中的这两项。

X1 Max 的 `friction_model: teleop_joint` 复用单向遥操从臂的按关节摩擦模型。
两侧位置跟踪均使用从臂低速参数，位置控制仍受 `max_extra_nm` 限制。
`friction_model: tanh` 使用原有的统一 tanh 动态摩擦模型。
