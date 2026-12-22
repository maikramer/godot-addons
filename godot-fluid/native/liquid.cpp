// APIC on a staggered grid, based on bevy-fluid/liquid_ref (MIT).
// Positions are metres relative to the low corner. Grid faces have one ghost
// layer.
#include "fluid.hpp"
namespace fluid {
bool FluidGrid3D::configure(int side, float size, int cap, int it, bool edges) {
  if (side < 8 || side > 80 || !(size >= .05f && size <= 4) || cap < 1 ||
      cap > 500000 || it < 1 || it > 100)
    return false;
  n = side;
  stride = n + 3;
  capacity = cap;
  iterations = it;
  dx = size;
  open = edges;
  particles.clear();
  sources.clear();
  cells.assign(stride * stride * stride, {});
  solid.assign((n + 1) * (n + 1) * (n + 1), dx * 4);
  injected = escaped = elapsed = 0;
  seed = 42;
  return true;
}
bool FluidGrid3D::set_boundary(const PackedFloat32Array &values) {
  if (!n || values.size() != int64_t(solid.size()))
    return false;
  for (auto d : values)
    if (!std::isfinite(d))
      return false;
  std::copy_n(values.ptr(), solid.size(), solid.begin());
  return true;
}
float FluidGrid3D::sdf(V point) const {
  V p = point / dx;
  int a[3];
  float t[3];
  for (int i = 0; i < 3; i++) {
    a[i] = std::clamp(int(p[i]), 0, n - 1);
    t[i] = std::clamp(p[i] - a[i], 0.f, 1.f);
  }
  int s = n + 1, base = (a[2] * s + a[1]) * s + a[0];
  auto row = [&](int i) { return std::lerp(solid[i], solid[i + 1], t[0]); };
  auto plane = [&](int i) { return std::lerp(row(i), row(i + s), t[1]); };
  return std::lerp(plane(base), plane(base + s * s), t[2]);
}
bool FluidGrid3D::emitter(int id, V pos, V half, V velocity, float rate) {
  if (!n || id < 0 || id >= 32 || !(rate >= 0 && rate <= 10000) ||
      !pos.is_finite() || !half.is_finite() || !velocity.is_finite() ||
      velocity.length() > 60 || half.length() > dx * n ||
      pos.length() > dx * n * 2)
    return false;
  if (int(sources.size()) <= id)
    sources.resize(id + 1);
  sources[id] = {pos, half.abs(), velocity, rate, sources[id].carry};
  return true;
}
float FluidGrid3D::random() {
  seed ^= seed << 13;
  seed ^= seed >> 17;
  seed ^= seed << 5;
  return float(seed) / float(UINT32_MAX) * 2 - 1;
}
// Quadratic B-spline stencil around a MAC face (offset 0 along the component,
// 1/2 otherwise).
template <class F> static void transfer(V p, int axis, int stride, F fn) {
  V q = p - V(.5, .5, .5);
  q[axis] += .5f;
  V base = (q - V(.5, .5, .5)).floor();
  V f = q - base;
  V w[3] = {(V(1.5, 1.5, 1.5) - f) * (V(1.5, 1.5, 1.5) - f) * .5f,
            V(.75, .75, .75) - (f - V(1, 1, 1)) * (f - V(1, 1, 1)),
            (f - V(.5, .5, .5)) * (f - V(.5, .5, .5)) * .5f};
  int start =
      ((int(base.z) + 1) * stride + int(base.y) + 1) * stride + int(base.x) + 1;
  for (int k = 0; k < 3; k++)
    for (int j = 0; j < 3; j++)
      for (int i = 0; i < 3; i++)
        fn(start + (k * stride + j) * stride + i, w[i].x * w[j].y * w[k].z,
           V(i, j, k) - f);
}
void FluidGrid3D::project(float dt) {
  std::fill(cells.begin(), cells.end(), Cell{});
  for (auto &p : particles) {
    V q = p.p / dx;
    cells[index(int(q.x) + 1, int(q.y) + 1, int(q.z) + 1)].count++;
    for (int d = 0; d < 3; d++)
      transfer(q, d, stride, [&](int i, float w, V r) {
        cells[i].mass[d] += w;
        cells[i].velocity[d] += w * (p.v[d] + p.affine[d].dot(r));
      });
  }
  const int off[] = {1, stride, stride * stride};
  std::vector<int> active;
  for (int z = 0; z <= n + 1; z++)
    for (int y = 0; y <= n + 1; y++)
      for (int x = 0; x <= n + 1; x++) {
        int i = index(x, y, z);
        auto &c = cells[i];
        bool boundary = x == 0 || y == 0 || z == 0 || x > n || y > n || z > n;
        c.solid = boundary ? !open : sdf(V(x - .5f, y - .5f, z - .5f) * dx) < 0;
        if (!boundary && !c.solid && c.count > 0)
          active.push_back(i);
        for (int d = 0; d < 3; d++)
          if (c.mass[d] > 1e-8f) {
            c.velocity[d] /= c.mass[d];
            if (d == 1)
              c.velocity[d] -= 9.81f * dt;
          }
      }
  // In-place pressure projection. Solid faces impose zero normal velocity;
  // free surfaces have zero pressure. Correct overpacked cells only.
  for (int i : active)
    for (int d = 0; d < 3; d++) {
      if (cells[i - off[d]].solid)
        cells[i].velocity[d] = 0;
      if (cells[i + off[d]].solid)
        cells[i + off[d]].velocity[d] = 0;
    }
  for (int sweep = 0; sweep < iterations; sweep++)
    for (int i : active) {
      float divergence = 0;
      int faces = 0;
      for (int d = 0; d < 3; d++) {
        divergence += cells[i + off[d]].velocity[d] - cells[i].velocity[d];
        faces += !cells[i + off[d]].solid;
        faces += !cells[i - off[d]].solid;
      }
      if (!faces)
        continue;
      float bias = std::min(2.f, std::max(0.f, cells[i].count - 8) * .1f);
      float impulse = (divergence - bias) * 1.45f / faces;
      for (int d = 0; d < 3; d++) {
        if (!cells[i - off[d]].solid)
          cells[i].velocity[d] += impulse;
        if (!cells[i + off[d]].solid)
          cells[i + off[d]].velocity[d] -= impulse;
      }
    }
  for (auto &p : particles)
    for (int d = 0; d < 3; d++) {
      V affine;
      float v = 0;
      transfer(p.p / dx, d, stride, [&](int i, float w, V r) {
        float value = cells[i].velocity[d] * w;
        v += value;
        affine += r * value;
      });
      p.v[d] = v;
      p.affine[d] = affine * 4;
    }
}
void FluidGrid3D::advance(float dt) {
  float span = n * dx;
  auto outside = [&](V p) {
    return p.x <= 0 || p.y <= 0 || p.z <= 0 || p.x >= span || p.y >= span ||
           p.z >= span;
  };
  for (auto &s : sources) {
    s.carry += s.rate * dt / volume();
    int count = std::min(int(s.carry), capacity - int(particles.size()));
    s.carry -= std::floor(s.carry);
    for (int i = 0; i < count; i++) {
      V q = s.p + s.half * V(random(), random(), random());
      if (outside(q) || sdf(q) < .05f * dx)
        continue;
      particles.push_back({q, s.v});
      injected += volume();
    }
  }
  if (particles.empty())
    return;
  project(dt);
  std::erase_if(particles, [&](Particle &p) {
    p.v = p.v.limit_length(.85f * dx / dt);
    p.p += p.v * dt;
    float margin = .1f * dx;
    for (int i = 0; i < 3; i++) {
      float d = sdf(p.p);
      if (d >= margin)
        break;
      auto grad = [&](V a) { return sdf(p.p + a) - sdf(p.p - a); };
      float e = dx * .35f;
      V g(grad({e, 0, 0}), grad({0, e, 0}), grad({0, 0, e}));
      V normal = g.length_squared() > 1e-8f ? g.normalized() : V(0, 1, 0);
      p.p += normal * std::min(dx, margin - d);
      p.v -= normal * std::min(0.f, p.v.dot(normal));
    }
    if (open && outside(p.p)) {
      escaped += volume();
      return true;
    }
    if (!open)
      for (int d = 0; d < 3; d++) {
        float v = std::clamp(p.p[d], margin, span - margin);
        if (v != p.p[d])
          p.v[d] = 0;
        p.p[d] = v;
      }
    return false;
  });
}
void FluidGrid3D::step(float seconds) {
  if (!n || !(seconds > 0 && seconds <= .25f))
    return;
  float speed = 1;
  for (auto &p : particles)
    speed = std::max(speed, p.v.length());
  for (auto &s : sources)
    speed = std::max(speed, s.v.length());
  int steps = std::clamp(
      int(std::ceil(seconds * std::max(60.f, speed / (.8f * dx)))), 1, 32);
  for (int i = 0; i < steps; i++)
    advance(seconds / steps);
  elapsed += seconds;
}
void FluidGrid3D::impulse(V point, V velocity, float radius) {
  if (!point.is_finite() || !velocity.is_finite() || !(radius > 0))
    return;
  for (auto &p : particles)
    p.v += velocity.limit_length(30) *
           std::max(0.f, 1 - p.p.distance_to(point) / radius);
}
Dictionary FluidGrid3D::stats() const {
  Dictionary r;
  r["count"] = int(particles.size());
  r["volume"] = particles.size() * volume();
  r["injected"] = injected;
  r["escaped"] = escaped;
  r["seconds"] = elapsed;
  return r;
}
PackedVector3Array FluidGrid3D::positions() const {
  PackedVector3Array points;
  points.resize(particles.size());
  auto dst = points.ptrw();
  for (auto &p : particles)
    *dst++ = p.p;
  return points;
}
Dictionary FluidGrid3D::sample(V q) const {
  Dictionary r;
  if (!n || !q.is_finite())
    return r;
  float sum = 0;
  V velocity;
  for (auto &p : particles) {
    float weight = std::max(0.f, 1 - (p.p - q).length_squared() / (dx * dx));
    sum += weight;
    velocity += weight * p.v;
  }
  r["fraction"] = std::min(1.f, sum / 13.4f);
  r["velocity"] = sum > 0 ? velocity / sum : V();
  return r;
}
} // namespace fluid
