#pragma once
// Finite-volume solver shared by ShallowGrid and fixed-size targets.
// V = (depth, momentum X, momentum Z). All storage belongs to the caller.
namespace fluid {
template<class V, class Root> struct ShallowStep {
  int n;
  float dx;
  const float *bed;
  V *state, *changes;
  const V *exterior;
  Root root;
  static constexpr float gravity = 9.81f;
  static float larger(float a, float b) { return a < b ? b : a; }
  static float smaller(float a, float b) { return b < a ? b : a; }
  static float absolute(float a) { return a < 0 ? -a : a; }
  static float &component(V &v, int axis) { return axis == 1 ? v.y : v.z; }

  static float pressure(float depth) { return .5f * gravity * depth * depth; }
  void flux(int a, int b, int axis, float scale) {
    float sill = larger(bed[a], bed[b]);
    auto reconstruct = [&](int i) {
      float h = state[i].x;
      float depth = larger(0.f, h + (bed[i] - sill));
      return h > .00001f ? state[i] * (depth / h) : V();
    };
    V l = reconstruct(a), r = reconstruct(b);
    float u = component(l, axis) / larger(.00001f, l.x),
          v = component(r, axis) / larger(.00001f, r.x);
    float c = larger(absolute(u) + root(gravity * l.x),
                     absolute(v) + root(gravity * r.x));
    V f = (l * u + r * v - (r - l) * c) * .5f;
    component(f, axis) += .5f * (pressure(l.x) + pressure(r.x));
    changes[a] = changes[a] - f * scale;
    changes[b] = changes[b] + f * scale;
    component(changes[a], axis) -= (pressure(state[a].x) - pressure(l.x)) * scale;
    component(changes[b], axis) += (pressure(state[b].x) - pressure(r.x)) * scale;
  }
  void step(float seconds, int limit) {
    if (!n || !(seconds > 0 && seconds <= .25f))
      return;
    for (int k = 0; k < limit && seconds > 0; k++) {
      float fastest = .01f;
      for (int i = 0; i < n * n; ++i) {
        const V &q = state[i];
        if (q.x > 1e-5f)
          fastest =
              larger(fastest, larger(absolute(q.y), absolute(q.z)) / q.x +
                                    root(gravity * q.x));
      }
      float dt = smaller(seconds, .22f * dx / fastest), scale = dt / dx;
      seconds -= dt;
      for (int i = 0; i < n * n; i++) changes[i] = V{};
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
        if (exterior &&
            (i < n || i >= n * (n - 1) || i % n == 0 || i % n == n - 1)) {
          state[i] = exterior[i];
          continue;
        }
        V &q = state[i];
        q = q + changes[i];
        q.x = larger(0.f, q.x);
        float drag = q.x < .0001f ? 0.f : 1.f / (1 + dt * .08f / q.x);
        q.y *= drag;
        q.z *= drag;
      }
    }
  }
};
} // namespace fluid
