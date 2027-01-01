// Finite-volume shallow water. Conserved state = (depth, qx, qz).
// Hydrostatic reconstruction balances a resting lake over an uneven bed.
#include "fluid.hpp"
#include "../addons/godot_fluid/shallow_step.h"
namespace fluid {
bool ShallowGrid::configure(int side, float size,
                            const PackedFloat32Array &floor,
                            const PackedFloat32Array &depth) {
  if (side < 3 || side > 1024 || !(size >= .05f && size <= 100) ||
      floor.size() != side * side || depth.size() != floor.size())
    return false;
  for (auto v : depth)
    if (!(v >= 0 && v < 1000))
      return false;
  for (auto v : floor)
    if (!std::isfinite(v))
      return false;
  n = side;
  dx = size;
  exterior.clear();
  changes.resize(n * n);
  state.resize(n * n);
  set_bed(floor);
  for (int i = 0; i < n * n; i++)
    state[i] = {depth[i], 0, 0};
  return true;
}
bool ShallowGrid::set_bed(const PackedFloat32Array &floor) {
  if (!n || floor.size() != n * n)
    return false;
  for (auto v : floor)
    if (!std::isfinite(v))
      return false;
  bed.assign(floor.ptr(), floor.ptr() + n * n);
  return true;
}
// Dirichlet collar for a local domain embedded in a larger river.
// Each sample is (depth, velocity_x, velocity_z). Empty = reflective walls.
bool ShallowGrid::set_reservoir(const PackedVector3Array &values) {
  if (values.is_empty()) {
    exterior.clear();
    return true;
  }
  if (!n || values.size() != n * n)
    return false;
  for (auto q : values)
    if (!q.is_finite() || q.x < 0 || q.x > 1000)
      return false;
  exterior.resize(n * n);
  for (int i = 0; i < n * n; i++) {
    V q = values[i];
    exterior[i] = {q.x, q.y * q.x, q.z * q.x};
  }
  state = exterior;
  return true;
}
void ShallowGrid::step(float seconds) {
  auto root = [](float v) { return std::sqrt(v); };
  ShallowStep<V, decltype(root)> solver{n, dx, bed.data(), state.data(),
      changes.data(), exterior.empty() ? nullptr : exterior.data(), root};
  solver.step(seconds, 256);
}
void ShallowGrid::add_water(int x, int z, float amount, Vector2 v) {
  if (x < 0 || x >= n || z < 0 || z >= n || !std::isfinite(amount) ||
      !v.is_finite())
    return;
  V &q = state[x + z * n];
  float h = amount / (dx * dx);
  if (h >= 0)
    q += V(1, v.x, v.y) * h;
  else if (q.x > 0)
    q *= std::max(0.f, 1 + h / q.x);
}
V ShallowGrid::sample(int x, int z) const {
  if (x < 0 || x >= n || z < 0 || z >= n)
    return {};
  V q = state[z * n + x];
  return q.x > 1e-5f ? V(q.x, q.y / q.x, q.z / q.x) : V(q.x, 0, 0);
}
double ShallowGrid::volume() const {
  double sum = 0;
  for (auto q : state)
    sum += q.x;
  return sum * dx * dx;
}
} // namespace fluid
