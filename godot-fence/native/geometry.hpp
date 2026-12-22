#pragma once
#include <godot_cpp/variant/vector2.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/vector3.hpp>
#include <numbers>
#include <vector>
namespace fence {
using V = godot::Vector3;
using UV = godot::Vector2;
using Color = godot::Color;
constexpr auto pi = std::numbers::pi_v<float>;
constexpr V up{0, 1, 0};
inline V flat(V p) {
  p.y = 0;
  return p;
}
struct Shape {
  float width = .16f, depth = .16f;
  int sides = 0;
  float chamfer = .22f;
  std::vector<UV> outline() const {
    float x = width * .5f, y = depth * .5f,
          k = std::min(width, depth) * chamfer;
    if (!sides)
      return {{x, -y + k}, {x, y - k},   {x - k, y},   {-x + k, y},
              {-x, y - k}, {-x, -y + k}, {-x + k, -y}, {x - k, -y}};
    std::vector<UV> ring;
    for (int i = 0; i < sides; ++i) {
      float a = 2 * pi * i / sides;
      ring.emplace_back(x * cosf(a), y * sinf(a));
    }
    return ring;
  }
};
struct Mesh {
  std::vector<V> pos, norm;
  std::vector<UV> uv, bind;
  std::vector<Color> colors;
  std::vector<float> tangent;
  std::vector<int32_t> indices;
  float floor = 0, weather = .34f, tint = 1, shift = 0;
  Color stain{.2747f, .25295f, .1473f};
  void vertex(V p, V normal, UV tex, V t, UV binding, float light) {
    pos.push_back(p);
    norm.push_back(normal);
    uv.push_back(tex);
    bind.push_back(binding);
    tangent.insert(tangent.end(), {t.x, t.y, t.z, 1});
    Color c = stain.lerp(Color(1, 1, 1),
                         std::clamp((p.y - floor) / weather, 0.f, 1.f)) *
              light * tint;
    c.a = binding.y >= 0 ? std::max(0.f, sinf(pi * binding.x)) : 0;
    colors.push_back(c);
  }
  // Extrude the section with independent faces so that bevels have hard
  // normals.
  void beam(V a, V b, V across, Shape s, float end_scale = 1,
            float start_scale = 1, int line = -1, float u = 0, float v = 0) {
    V axis = (b - a).normalized();
    if (axis.is_zero_approx())
      return;
    V z = axis.cross(across).normalized();
    if (z.is_zero_approx())
      z = axis.cross(V{.1f, 1, .3f}).normalized();
    V x = z.cross(axis).normalized();
    auto ring = s.outline();
    int n = ring.size();
    auto offset = [&](int i) {
      auto p = ring[i % n];
      return x * p.x + z * p.y;
    };
    float span = a.distance_to(b) / 1.2f, side = shift;
    for (int i = 0; i < n; ++i) {
      V l = offset(i), r = offset(i + 1), edge = r - l;
      V t = edge.normalized(),
        normal = t.cross(b - a + l * (end_scale - start_scale)).normalized();
      float next = side + edge.length() / 1.2f, light = 1.f + .065f * normal.y;
      int k = pos.size();
      vertex(a + l * start_scale, normal, {side, shift}, t, {u, float(line)},
             light);
      vertex(a + r * start_scale, normal, {next, shift}, t, {u, float(line)},
             light);
      vertex(b + r * end_scale, normal, {next, shift + span}, t,
             {v, float(line)}, light);
      vertex(b + l * end_scale, normal, {side, shift + span}, t,
             {v, float(line)}, light);
      indices.insert(indices.end(), {k, k + 2, k + 1, k, k + 3, k + 2});
      side = next;
    }
    for (int end = 0; end <= 1; ++end) {
      if (line >= 0 && ((end && v < 1) || (!end && u > 0)))
        continue;
      int k = pos.size();
      for (int i = 0; i < n; ++i)
        vertex((end ? b : a) + offset(i) * (end ? end_scale : start_scale),
               end ? axis : -axis, ring[i], x, {end ? v : u, float(line)}, .8f);
      for (int i = 2; i < n; ++i)
        indices.insert(indices.end(), {k, k + i - (1 - end),
                                       k + i - end});
    }
  }
};
} // namespace fence
