// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <cstddef>

#include "friction.hpp"
namespace xarm_dynamics::friction_compensation {
inline double apply_scale_and_limit(double value, double scale, double torque_limit_nm) {
    if (!std::isfinite(value) || !std::isfinite(scale) || !std::isfinite(torque_limit_nm) ||
        scale < 0.0 || torque_limit_nm < 0.0) return 0.0;
    const double scaled = value * std::clamp(scale, 0.0, 1.0);
    if (!std::isfinite(scaled)) return 0.0;
    return torque_limit_nm > 0.0
        ? std::clamp(scaled, -torque_limit_nm, torque_limit_nm) : scaled;
}

inline double low_speed_model_weight(double velocity, double threshold = 0.1) {
    const double phase = std::min(std::abs(velocity) / threshold, 1.0);
    return phase * phase * (3.0 - 2.0 * phase);
}

inline double dm8009_raw(double velocity, bool positive) {
    const double speed = std::abs(velocity);
    const double ratio = speed / (positive ? 0.30313 : 0.25087);
    const double decay = std::exp(-ratio * ratio);
    return positive
        ? 0.36253 + 0.18139 * decay + 0.01018 * speed
        : -(0.39531 + 0.21376 * decay + 0.00922 * speed);
}

inline double calculate_dm8009_stribeck(double velocity, double scale, double limit) {
    if (!std::isfinite(velocity) || velocity == 0.0 || limit <= 0.0) return 0.0;
    const double weight = low_speed_model_weight(velocity, 0.20);
    const double raw = dm8009_raw(velocity, velocity > 0);
    return apply_scale_and_limit(weight * raw, scale, limit);
}

inline double low_speed_feedforward_gain(double velocity) {
    return 1.0 + 0.5 * (1.0 - low_speed_model_weight(velocity));
}

inline double evaluate_signed_quadratic(double velocity, const std::array<double, 3> &coefficients) {
    return coefficients[0] * std::copysign(1.0, velocity) + coefficients[1] * velocity
        + coefficients[2] * velocity * std::abs(velocity);
}

inline constexpr double kDm4310MinModelSpeed = 0.0762573615046241;
inline constexpr std::array<double, 3> kDm4310Quadratic{
    0.14308971629194175, 0.04738637036442579, -0.00208455255302184};

inline double dm4310_raw(double velocity) {
    const double speed = std::max(std::abs(velocity), kDm4310MinModelSpeed);
    return evaluate_signed_quadratic(std::copysign(speed, velocity), kDm4310Quadratic);
}

// Shared forward/reverse coefficients for 0.3-3.0 rad/s.
inline constexpr std::array<double, 3> k4340Positive{0.40540243, 0.37641507, -0.05633888};
inline constexpr std::array<double, 3> k4340Negative{-k4340Positive[0], k4340Positive[1], k4340Positive[2]};
inline double scaled_dm4340_quadratic(double velocity,
                                      const std::array<double, 3> &positive,
                                      const std::array<double, 3> &negative,
                                      double scale, double torque_limit_nm) {
    if (!std::isfinite(velocity) || !std::isfinite(scale) || !std::isfinite(torque_limit_nm) ||
        scale < 0.0 || torque_limit_nm < 0.0) return 0.0;
    for (double coefficient : positive) if (!std::isfinite(coefficient)) return 0.0;
    for (double coefficient : negative) if (!std::isfinite(coefficient)) return 0.0;
    if (velocity == 0.0) return 0.0;

    const double v = std::copysign(std::clamp(std::abs(velocity), 0.3, 3.0), velocity);
    // Reverse coefficients use a signed intercept.
    const double value = v > 0.0 ? evaluate_signed_quadratic(v, positive)
        : evaluate_signed_quadratic(v, {-negative[0], negative[1], negative[2]});
    if (!std::isfinite(value)) return 0.0;
    const double model = std::clamp(value * low_speed_model_weight(velocity), -1.0, 1.0);
    return apply_scale_and_limit(model, scale * low_speed_feedforward_gain(velocity),
                                 torque_limit_nm);
}

inline double scaled_dm4340_quadratic(double velocity, double scale, double torque_limit_nm) {
    return scaled_dm4340_quadratic(velocity, k4340Positive, k4340Negative, scale, torque_limit_nm);
}

struct TanhParameters {
    double Fc, k, Fv, Fo;

    bool valid() const {
        return std::isfinite(Fc) && std::isfinite(k) && std::isfinite(Fv) && std::isfinite(Fo);
    }

    double torque(double velocity, double scale, double limit) const {
        if (!valid() || !std::isfinite(velocity)) return 0.0;
        const double value = Fc * std::tanh(0.1 * k * velocity) + Fv * velocity + Fo;
        return apply_scale_and_limit(value, scale, limit);
    }

    double blend(double velocity, double target, double start, double end,
                 double scale = 1.0, double limit = 0.0) const {
        const double startup = torque(velocity, scale, limit);
        const double speed = std::max(0.0, std::abs(velocity) - start);
        const double weight = low_speed_model_weight(speed, end - start);
        return startup * (1.0 - weight) + target * weight;
    }

    // J5/J6 match both torque and slope at the ends of the transition.
    double wrist_transition(double velocity, double start, double end) const {
        const double direction = std::copysign(1.0, velocity);
        const double width = end - start;
        const double x = (std::abs(velocity) - start) / width;
        const double gain = 0.1 * k;
        const double t = std::tanh(gain * direction * start);
        const double from = Fc * t + Fv * direction * start + Fo;
        const double slope_from = Fc * gain * (1.0 - t * t) + Fv;
        const double to = evaluate_signed_quadratic(direction * end, kDm4310Quadratic);
        const double slope_to = kDm4310Quadratic[1] + 2.0 * kDm4310Quadratic[2] * end;
        const double w = x * x * (3.0 - 2.0 * x);
        return from + w * (to - from) + direction * width * x * (1.0 - x)
            * ((1.0 - x) * slope_from - x * slope_to);
    }
};

inline double dm4340_ramp_velocity(double velocity) {
    if (std::abs(velocity) >= 0.20) return velocity;
    const double remaining = 1.0 - std::abs(velocity) / 0.20;
    return velocity * (1.0 + 0.25 * remaining * remaining * remaining) * 0.5;
}

// Transition speeds in rad/s, ordered J5, J6, J7.
inline double calculate_dm4310_torque(double velocity, std::size_t index, bool leader,
                                      TanhParameters params) {
    constexpr std::array<double, 3> leader_start{0.10, 0.08, 0.28};
    constexpr std::array<double, 3> follower_start{0.05, 0.10, 0.28};
    constexpr std::array<double, 3> finish{0.65, 0.30, 0.80};
    constexpr std::array<double, 3> leader_k_scale{0.85, 0.80, 1.0};
    const auto wrist = index - 4;
    const double start = (leader ? leader_start : follower_start).at(wrist);
    const double end = finish[wrist];
    const double speed = std::abs(velocity);
    if (leader) params.k *= leader_k_scale[wrist];

    double torque = velocity == 0.0 ? 0.0 : dm4310_raw(velocity);
    if (speed < end) {
        torque = index != 6 && speed > start
            ? params.wrist_transition(velocity, start, end)
            : params.blend(velocity, torque, start, end);
    }
    return std::clamp(torque, -1.0, 1.0);
}

inline double calculate_arm_friction(std::size_t index, double velocity,
                                     const FrictionCompensationConfig &config,
                                     TanhParameters params, bool leader,
                                     std::array<bool, 3> &wrist_stopped) {
    if (!std::isfinite(config.scale) || config.scale < 0) return 0.0;
    const double scale = std::min(config.scale, 1.0);
    const double limit = config.torque_limit_nm;
    if (config.model == FrictionModel::kDm8009Stribeck) {
        const double torque = calculate_dm8009_stribeck(velocity, scale, limit);
        const double blend_end = index == 0 ? 0.40 : 0.20;
        return std::abs(velocity) < blend_end
            ? params.blend(velocity, torque, 0.0, blend_end, scale, limit) : torque;
    }
    if (config.model == FrictionModel::kDm4340Quadratic) {
        const bool is_joint4 = index == 3;
        const double speed = is_joint4 ? dm4340_ramp_velocity(velocity) : velocity;
        const double torque = scaled_dm4340_quadratic(speed, scale, limit);
        const double blend_end = is_joint4 ? 0.24 : 0.15;
        return std::abs(velocity) < blend_end
            ? params.blend(velocity, torque, is_joint4 ? 0.06 : 0.0, blend_end, scale, limit) : torque;
    }
    if (index < 4 || config.model != FrictionModel::kDm4310Quadratic) return 0.0;
    // A range or torque fault disables this wrist joint until the next session.
    constexpr double max_model_speed = 8.003725941950261;  // rad/s
    auto &stopped = wrist_stopped.at(index - 4);
    if (stopped) return 0.0;
    if (!std::isfinite(velocity) || std::abs(velocity) > max_model_speed) {
        stopped = true;
        return 0.0;
    }
    const double requested = calculate_dm4310_torque(velocity, index, leader, params) * scale;
    stopped = !std::isfinite(requested) || std::abs(requested) > limit;
    return stopped ? 0.0 : requested;
}

}  // namespace friction_compensation
