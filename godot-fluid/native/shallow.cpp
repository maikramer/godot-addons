// Finite-volume shallow water. Conserved state = (depth, qx, qz).
// Hydrostatic reconstruction balances a resting lake over an uneven bed.
#include "fluid.hpp"
namespace fluid {
constexpr float gravity = 9.81f;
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
static float pressure(float depth) { return .5f * gravity * depth * depth; }
void ShallowGrid::flux(int a, int b, int axis, float scale) {
  float sill = std::max(bed[a], bed[b]);
  auto reconstruct = [&](int i) {
    float h = state[i].x;
    float depth = std::max(0.f, h + (bed[i] - sill));
    return h > .00001f ? state[i] * (depth / h) : V();
  };
  V l = reconstruct(a), r = reconstruct(b);
  float u = l[axis] / std::max(.00001f, l.x),
        v = r[axis] / std::max(.00001f, r.x);
  float c = std::max(std::abs(u) + std::sqrt(gravity * l.x),
                     std::abs(v) + std::sqrt(gravity * r.x));
  V f = (l * u + r * v - (r - l) * c) * .5f;
  f[axis] += .5f * (pressure(l.x) + pressure(r.x));
  changes[a] -= f * scale;
  changes[b] += f * scale;
  changes[a][axis] -= (pressure(state[a].x) - pressure(l.x)) * scale;
  changes[b][axis] += (pressure(state[b].x) - pressure(r.x)) * scale;
}
void ShallowGrid::step(float seconds) {
  if (!n || !(seconds > 0 && seconds <= .25f))
    return;
  for (int k = 0; k < 256 && seconds > 0; k++) {
    float fastest = .01f;
    for (auto &q : state)
      if (q.x > 1e-5f)
        fastest =
            std::max(fastest, std::max(std::abs(q.y), std::abs(q.z)) / q.x +
                                  std::sqrt(gravity * q.x));
    float dt = std::min(seconds, .22f * dx / fastest), scale = dt / dx;
    seconds -= dt;
    std::fill(changes.begin(), changes.end(), V());
    for (int z = 0; z < n; z++)
      for (int x = 0; x < n; x++) {
        int i = z * n + x;
        if (x)
          flux(i - 1, i, 1, scale);
        if (z)
          flux(i - n, i, 2, scale);
        // Reflective domain walls.
        float p = pressure(state[i].x) * scale;
        if (x == 0)
          changes[i].y += p;
        if (x == n - 1)
          changes[i].y -= p;
        if (z == 0)
          changes[i].z += p;
        if (z == n - 1)
          changes[i].z -= p;
      }
    for (int i = 0; i < n * n; i++) {
      if (!exterior.empty() &&
          (i < n || i >= n * (n - 1) || i % n == 0 || i % n == n - 1)) {
        state[i] = exterior[i];
        continue;
      }
      V &q = state[i];
      q += changes[i];
      q.x = std::max(0.f, q.x);
      float drag = q.x < .0001f ? 0.f : 1.f / (1 + dt * .08f / q.x);
      q.y *= drag;
      q.z *= drag;
    }
  }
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
