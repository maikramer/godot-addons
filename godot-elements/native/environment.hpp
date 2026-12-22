#pragma once
#include <algorithm>
#include <chrono>
#include <cmath>
#include <godot_cpp/variant/variant.hpp>
#include <numbers>
#include <stdexcept>
#include <vector>
namespace elements {
using namespace godot;
using D = Dictionary;
using A = Array;
using V = Vector3;
using P = Vector2;
inline double val(const D &d, const char *k, double def = 0) {
  return d.get(k, def);
}
inline double unit(double x) { return std::clamp(x, 0., 1.); }
inline double smooth(double a, double b, double x) {
  auto t = unit((x - a) / (b - a));
  return t * t * (3 - 2 * t);
}
inline A arr(V p) { return A::make(p.x, p.y, p.z); }
inline A arr(P p) { return A::make(p.x, p.y); }
inline V vec(A a) {
  if (a.size() != 3)
    throw std::invalid_argument("Expected triple");
  return {a[0], a[1], a[2]};
}
inline P pair(A a) {
  if (a.size() != 2)
    throw std::invalid_argument("Expected pair");
  return {a[0], a[1]};
}
constexpr double pi = std::numbers::pi, rad = pi / 180.;
D celestial(const D &, double jd, double year, double cover, bool jump);
struct Environment {
  D state;
  bool restored = false;
  D run(const D &);
};
struct Land {
  struct Segment {
    P a, b;
    float width, rut;
    int type, path;
  };
  std::vector<Segment> segments;
  A stones;
  int size = 0;
  P origin;
  float step = 1;
  PackedFloat32Array heights, cover;
  D run(const D &);
  bool grid(int, float, P, const PackedFloat32Array &,
            const PackedFloat32Array &);
  PackedByteArray mask(int, float, P) const;
  float sample(P, int lane = 0) const;
};
} // namespace elements
