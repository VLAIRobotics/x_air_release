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

namespace xarm_dynamics {
enum class FrictionModel {
    kNone,
    kDm4340Quadratic,
    kDm4310Quadratic,
    kDm8009Stribeck,
};

struct FrictionCompensationConfig {
    bool enabled = false;
    FrictionModel model = FrictionModel::kNone;
    double scale = 0.0;
    double torque_limit_nm = 0.0;
};

namespace friction_compensation {

inline FrictionCompensationConfig joint_config(std::size_t index, bool enabled, double scale) {
    if (index < 2) return {enabled, FrictionModel::kDm8009Stribeck, scale, 54.0};
    if (index < 4) return {enabled, FrictionModel::kDm4340Quadratic, scale, 28.0};
    return {enabled, FrictionModel::kDm4310Quadratic, scale, 0.5};
}


} // namespace friction_compensation
__attribute__((visibility("default"))) double computeFeedforwardFriction(
    std::size_t index, double velocity, const FrictionCompensationConfig& config,
    std::array<double, 4> startup, bool leader, std::array<bool, 3>& stopped) noexcept;
} // namespace xarm_dynamics
