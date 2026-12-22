#pragma once
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include "geometry.hpp"
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <random>
#include <sstream>
#include <stdexcept>
namespace fence {
using namespace godot;
struct Style {
  String kind = "rail", wood = "wood_oak_hewn", secondary = "";
  float height = 1.22f, spacing = 3, gap = .014f, low = 1.02f, high = 1.18f;
  int rails = 2, boards = 0;
  Shape post, rail{.12f, .08f, 0, .2f}, board{.155f, .032f, 0, .16f};
  std::vector<float> levels{.36, .78};
  explicit Style(Dictionary d) {
    String id = d.get("style", "pasture_rail");
    if (id == "paddock_3rail") {
      height = 1.28;
      spacing = 2.6;
      rails = 3;
      levels = {.28, .56, .85};
    } else if (id == "plank_board") {
      kind = "plank";
      height = 1.35;
      boards = 16;
    } else if (id == "picket") {
      kind = id;
      height = 1.05;
      board = {.085, .026, 0, .16};
      low = .84;
      high = .94;
      gap = .052;
    } else if (id == "palisade") {
      kind = id;
      height = 1.95;
      spacing = 2.5;
      post = {.19, .19, 8};
      rail = {.14, .09};
      levels = {.26, .70};
      board = {.16, .16, 8};
      low = 1.62;
      high = 2.08;
      wood = "wood_pine_dark";
    } else if (id == "wattle") {
      kind = id;
      height = 1.02;
      spacing = 2.2;
      post = {.095, .095, 7};
      rails = 0;
      wood = secondary = "wood_hazel_rod";
    } else if (id == "lattice") {
      kind = id;
      height = 1.48;
      spacing = 2.1;
      levels = {.08, .95};
      wood = "wood_lime_washed";
    } else if (id == "crossbuck") {
      kind = id;
      height = 1.32;
      levels = {.20, .88};
      wood = "wood_shelter_pine";
    } else if (id == "rope") {
      kind = id;
      height = .98;
      spacing = 2.5;
      post = {.16, .16, 8};
      levels = {.52, .86};
      wood = "wood_shelter_pine";
    } else if (id == "gate") {
      kind = id;
      height = 1.65;
      boards = 9;
      board = {.14, .034, 0, .18};
      low = 1.30;
      high = 1.42;
    } else if (id != "pasture_rail")
      throw std::invalid_argument("Unknown fence style");
    kind = d.get("kind", kind);
    if (!Array::make("rail", "plank", "picket", "palisade", "wattle", "lattice",
                     "crossbuck", "rope", "gate")
             .has(kind))
      throw std::invalid_argument("Unknown fence kind");
    if (kind == "rope")
      secondary = "rope_hemp";
    height = std::max(.2f, float(d.get("height", height)));
    spacing = std::max(.3f, float(d.get("spacing", spacing)));
    rails = std::clamp(int(d.get("rails", rails)), 1, 8);
    boards = std::clamp(int(d.get("boards", boards)), 0, 200);
    wood = d.get("material", wood);
    if (d.has("board_length")) {
      Array a = d["board_length"];
      if (a.size() != 2)
        throw std::invalid_argument("Invalid board lengths");
      low = std::max(.05f, float(a[0]));
      high = std::max(low, float(a[1]));
    }
    if (kind == "gate" && height < .5f)
      throw std::invalid_argument("Gate height must be at least 0.5 m");
    if (!std::isfinite(high) || height > 16 || spacing > 32)
      throw std::invalid_argument("Split this fence into shorter sections");
  }
  float fraction(int i) const {
    return rails <= int(levels.size())
               ? levels[i]
               : std::lerp(levels.front(), levels.back(),
                           float(i) / (rails - 1));
  }
};
inline Array row(V v) { return Array::make(v.x, v.y, v.z); }
inline std::vector<V> points(String text) {
  std::vector<V> out;
  auto parts = text.split(";", false);
  for (auto &part : parts) {
    std::istringstream input(part.utf8().get_data());
    input.imbue(std::locale::classic());
    std::vector<float> nums;
    float v;
    while (input >> v)
      nums.push_back(v);
    if (!input.eof())
      throw std::invalid_argument("Invalid coordinates");
    if (nums.empty())
      continue;
    if (nums.size() == 3 && text.contains(";"))
      out.emplace_back(nums[0], nums[1], nums[2]);
    else if (nums.size() % 2 == 0 &&
             (!text.contains(";") || nums.size() == 2)) {
      for (size_t i = 0; i < nums.size(); i += 2)
        out.emplace_back(nums[i], 0, nums[i + 1]);
    } else
      throw std::invalid_argument("Invalid coordinates");
  }
  return out;
}
struct Post {
  V p, dir, tip;
  Shape section;
  float h;
};
struct Layout {
  Style s;
  std::mt19937 rng;
  Array boxes, posts, ropes;
  Variant pivot;
  Mesh mesh[2][3];
  float jitter(float amount) {
    return (float(rng()) / float(rng.max()) * 2 - 1) * amount;
  }
  Mesh &part(int slot, float floor, bool moving = false) {
    auto &m = mesh[moving][slot];
    m.floor = floor;
    m.shift = jitter(1);
    m.tint = 1 + jitter(.095);
    if (s.kind == "palisade") {
      m.weather = .44f;
      m.stain = {.196f, .253f, .095f};
    }
    return m;
  }
  void box(V p, V d, V size) {
    boxes.append(Array::make(row(p), atan2f(-d.z, d.x), row(size)));
  }
  Layout(Dictionary req, Callable sample) : s(req["config"]) {
    Dictionary d = req["config"];
    for (auto k : d.keys())
      if (!Array::make("style", "kind", "height", "rails", "boards",
                       "board_length", "spacing", "material", "seed",
                       "collider", "follow", "open", "points", "closed")
               .has(k))
        throw std::invalid_argument("Unknown fence override");
    rng.seed(String(req.get("name", "")).hash() ^
             (uint32_t(d.get("seed", 51119)) << 1));
    auto pts = points(d.get("points", ""));
    int n = pts.size();
    bool closed = d.get("closed", false), gate = s.kind == "gate";
    String mode = d.get("collider", "segment");
    if (mode != "posts" && mode != "segment" && mode != "none")
      throw std::invalid_argument("Invalid collider");
    if (n < (closed ? 3 : 2) || (gate && (closed || n != 2)))
      throw std::invalid_argument("Invalid fence path");
    Array xyz = req.get("origin", Array::make(0, 0, 0));
    if (xyz.size() != 3)
      throw std::invalid_argument("Invalid origin");
    V origin(xyz[0], xyz[1], xyz[2]);
    float scale = std::max(.0001f, fabsf(req.get("scale", 1.f))),
          yaw = req.get("yaw", 0.f);
    std::vector<Post> path;
    for (int i = 0; i < n; ++i) {
      V a = pts[i], b = pts[(i + 1) % n], delta = flat(b - a);
      bool last = !closed && i == n - 1;
      if (!last && delta.length() < .05f)
        throw std::invalid_argument("Coincident fence points");
      if (!delta.is_finite() || (!last && delta.length() > s.spacing * 512) ||
          (gate && a.distance_to(b) > 32))
        throw std::invalid_argument("Fence too long");
      int steps = (last || gate) ? 1 : int(ceilf(delta.length() / s.spacing));
      V prev = flat(a - pts[(i + n - 1) % n]).normalized(),
        next = delta.normalized();
      if (!closed && !i)
        prev = next;
      if (last)
        next = prev;
      for (int j = 0; j < steps; ++j) {
        if (path.size() >= size_t(512 + !closed))
          throw std::invalid_argument("Too many posts");
        V p = a.lerp(b, float(j) / steps);
        if (sample.is_valid() &&
            String(d.get("follow", "terrain")) != "points") {
          V at = origin + (p * scale).rotated(up, yaw);
          Variant h = sample.call(at.x, at.z);
          if (h.get_type() != Variant::NIL && std::isfinite(float(h)))
            p.y = (float(h) - origin.y) / scale;
        }
        V along = j ? next : (prev + next).normalized();
        if (along.is_zero_approx())
          along = next;
        bool corner = !j && (gate || last || (!closed && !i) ||
                             prev.dot(next) < cosf(5 * pi / 180));
        Shape section = s.post;
        section.width *= (corner ? 1.25f : 1.f) * (1 + jitter(.04));
        section.depth *= (corner ? 1.25f : 1.f) * (1 + jitter(.04));
        float h = std::max(.2f, s.height + jitter(.015));
        V tip = p + up * h;
        if (!gate)
          tip += V(jitter(.03), 0, jitter(.03)) * h;
        path.push_back({p, along, tip, section, h});
        posts.append(row(p));
        if (mode == "posts" || (mode == "segment" && gate))
          box(p + up * (h * .5f), along,
              {section.width, h + .02f, section.depth});
      }
    }
    int spans = int(path.size()) - !closed;
    if (spans * s.boards > 8192)
      throw std::invalid_argument("Too many boards");
    for (auto &a : path) {
      auto &m = part(0, a.p.y);
      m.beam(a.p - up * .35f, a.tip - up * .035f, a.dir, a.section);
      m.beam(a.tip - up * .035f, a.tip, a.dir, a.section, .7f);
    }
    for (int i = 0; i < spans; ++i)
      span(path[i], path[(i + 1) % path.size()], mode == "segment");
  }
  void span(const Post &, const Post &, bool);
  void gate(const Post &, const Post &, V, V, bool);
  void weave(V, V, V, V, float);
  void lattice(V, V, V, V, float);
};
} // namespace fence
