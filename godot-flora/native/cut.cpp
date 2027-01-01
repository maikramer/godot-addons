#include "geometry.hpp"
#include <algorithm>
#include <array>
#include <cmath>
namespace flora {
namespace {
// Intersect each wood triangle with a plane and keep its material and wind
// data.
struct Boundary {
  Vector3 normal;
  float plane;
  std::vector<std::pair<Vector3, Vector3>> edges;
  float side(Vector3 p) const { return p.dot(normal) - plane; }
  std::vector<Vertex> clip(const std::vector<Vertex> &polygon) {
    std::vector<Vertex> result;
    if (polygon.empty())
      return result;
    Vertex a = polygon.back();
    float da = side(a.p);
    Vector3 first;
    bool seen = false;
    for (auto b : polygon) {
      float db = side(b.p);
      if ((da >= 0) != (db >= 0)) {
        auto v = a.mix(b, da / (da - db));
        result.push_back(v);
        if (seen)
          edges.emplace_back(first, v.p);
        else {
          first = v.p;
          seen = true;
        }
      }
      if (db >= 0)
        result.push_back(b);
      a = b;
      da = db;
    }
    return result;
  }
  // Each half of a notch traces an open arc on the bark. Close it along
  // the crease or the triangle fan leaves a window through the trunk.
  void close_notch(float y) {
    Vector3 along = normal.cross(Vector3(0, 1, 0));
    float low = INFINITY, high = -INFINITY;
    Vector3 left, right;
    for (auto &[a, b] : edges) {
      for (auto p : {a, b}) {
        if (std::abs(p.y - y) > .00001f)
          continue;
        float x = along.dot(p);
        if (x < low) {
          left = p;
          low = x;
        }
        if (x > high) {
          right = p;
          high = x;
        }
      }
    }
    if (high > low)
      edges.emplace_back(left, right);
  }
  void cap(Surface &faces) {
    if (edges.empty())
      return;
    Vector3 centre;
    for (auto &[a, b] : edges)
      centre += a + b;
    centre /= float(edges.size() * 2);
    float radius = .001f;
    for (auto &[a, b] : edges)
      radius = std::max({radius, a.distance_to(centre), b.distance_to(centre)});
    Vector3 axis = normal.cross(Vector3(1, 0, 0)).normalized(),
            across = normal.cross(axis);
    auto make = [&](Vector3 p) {
      auto d = p - centre;
      return faces.add({p,
                        -normal,
                        Vector2(.5f, .5f) +
                            Vector2(d.dot(axis), d.dot(across)) / (2 * radius),
                        {radius, 1}});
    };
    int c = make(centre);
    for (auto [a, b] : edges) {
      if ((a - centre).cross(b - centre).dot(normal) < 0)
        std::swap(a, b);
      faces.tri(c, make(a), make(b));
    }
  }
};
} // namespace
void cut(Array surfaces, const Dictionary &q) {
  String op = q["op"];
  float y = q.get("cut", .7f);
  if (op != "notch" && op != "stump" && op != "log" && op != "fallen")
    return;
  if (surfaces[0].get_type() != Variant::ARRAY)
    return;
  Array a = surfaces[0];
  PackedVector3Array p = a[Mesh::ARRAY_VERTEX], n = a[Mesh::ARRAY_NORMAL];
  PackedVector2Array uv = a[Mesh::ARRAY_TEX_UV], uv2 = a[Mesh::ARRAY_TEX_UV2];
  PackedFloat32Array custom = a[Mesh::ARRAY_CUSTOM0];
  PackedColorArray color = a[Mesh::ARRAY_COLOR];
  PackedInt32Array ids = a[Mesh::ARRAY_INDEX];
  auto vertex = [&](int i) {
    Vertex v{p[i], n[i], uv[i], uv2[i]};
    if (color.size() > i)
      v.color = color[i];
    if (custom.size() >= 4 * i + 4)
      v.custom = {custom[i * 4], custom[i * 4 + 1], custom[i * 4 + 2],
                  custom[i * 4 + 3]};
    return v;
  };
  Surface wood, faces;
  std::vector<Boundary> boundaries;
  bool notch = op == "notch";
  if (notch) {
    Array toward = q.get("toward", Array());
    Vector3 dir =
        toward.size() == 2
            ? Vector3(float(toward[0]), 0, float(toward[1])).normalized()
            : Vector3();
    if (dir.is_zero_approx())
      dir = {1, 0, 0};
    float low = INFINITY, high = -INFINITY;
    for (int i = 0; i < ids.size(); i += 3)
      for (int j = 0; j < 3; ++j) {
        Vector3 v = p[ids[i + j]], w = p[ids[i + (j + 1) % 3]];
        if ((v.y <= y) == (w.y <= y))
          continue;
        float x = dir.dot(v.lerp(w, (y - v.y) / (w.y - v.y)));
        low = std::min(low, x);
        high = std::max(high, x);
      }
    if (high <= low)
      return;
    float d = high -
              (high - low) * std::clamp(float(q.get("depth", .3f)), .01f, .95f);
    for (int sign : {1, -1}) {
      Vector3 normal = (Vector3(0, sign, 0) - dir * .45f).normalized();
      boundaries.push_back(
          {normal, normal.dot(dir * d + Vector3(0, y, 0)), {}});
    }
  } else {
    float sign = op == "stump" ? -1 : 1;
    boundaries.push_back({{0, sign, 0}, sign * y, {}});
    if (op == "log")
      boundaries.push_back({{0, -1, 0}, -float(q.get("top", y + 2.f)), {}});
    if (op != "fallen") {
      surfaces[1] = Variant();
      surfaces[2] = Variant();
    }
  }
  // Keep original shared vertices wherever a triangle survives unchanged.
  std::vector<int> remap(p.size(), -1);
  auto original = [&](int i) {
    if (remap[i] < 0)
      remap[i] = wood.add(vertex(i));
    return remap[i];
  };
  auto emit = [&](const std::vector<Vertex> &polygon) {
    if (polygon.size() < 3)
      return;
    int first = wood.add(polygon.front());
    for (size_t i = 1; i < polygon.size(); ++i) {
      int next = wood.add(polygon[i]);
      if (i > 1)
        wood.tri(first, next - 1, next);
    }
  };
  for (int i = 0; i < ids.size(); i += 3) {
    int ia = ids[i], ib = ids[i + 1], ic = ids[i + 2];
    bool intact = true, discard = false;
    for (auto &b : boundaries) {
      int count =
          (b.side(p[ia]) >= 0) + (b.side(p[ib]) >= 0) + (b.side(p[ic]) >= 0);
      intact &= count == 3;
      discard |= count == 0;
    }
    if (!notch && discard)
      continue;
    if (intact) {
      wood.tri(original(ia), original(ib), original(ic));
      continue;
    }
    std::vector<Vertex> polygon{vertex(ia), vertex(ib), vertex(ic)};
    if (notch) {
      // The two sides of the wedge meet at the horizontal centre plane.
      for (int j = 0; j < 2; ++j) {
        float sign = j == 0 ? 1 : -1;
        Boundary half{{0, sign, 0}, sign * y, {}};
        emit(boundaries[j].clip(half.clip(polygon)));
      }
    } else {
      for (auto &b : boundaries)
        polygon = b.clip(polygon);
      emit(polygon);
    }
  }
  for (auto &b : boundaries) {
    if (notch)
      b.close_notch(y);
    b.cap(faces);
  }
  surfaces[0] = wood.build();
  surfaces[3] = faces.build();
}
} // namespace flora
