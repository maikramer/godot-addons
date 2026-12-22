#include "geometry.hpp"
#include "random.hpp"
#include <algorithm>
#include <array>
#include <bit>
#include <cmath>
#include <map>
#include <string>

namespace flora {
namespace {
constexpr float pi = 3.14159265359f, tau = pi * 2, rad = pi / 180;
constexpr int max_nodes = 4096;
const Vector3 up(0, 1, 0);
float mix(float a, float b, float t) { return a + t * (b - a); }
float unit(float t) { return std::clamp(t, 0.f, 1.f); }
Vector3 side(Vector3 dir) {
  return dir.cross(fabsf(dir.y) < .9f ? up : Vector3(1, 0, 0)).normalized();
}
Vector3 radial(Vector3 dir, float angle) {
  auto a = side(dir);
  return a * cosf(angle) + dir.cross(a) * sinf(angle);
}
Vector4 vec(Vector3 v, float w = 0) { return {v.x, v.y, v.z, w}; }
struct Node {
  int parent, depth;
  Vector3 start, dir;
  float length, base, tip, attach, ratio;
  float birth = 0, duration = 1, progress = 1, thickness = 1;
  Vector3 origin{};
  bool terminal = true, strand = false;
};
struct Tree {
  int32_t seed;
  Random rng;
  std::map<std::string, float, std::less<>> values;
  String shape, leaf_style;
  bool leader, leader_branches, split_enabled, undergrowth;
  std::vector<Node> nodes;
  float height, radius, maturity;
  bool leaves, fruit, flowers, floor;
  std::vector<Vector3> leaf_points;
  std::vector<float> skeleton, capsules;
  Array fruits;
  Vector3 low{}, high{};
  int trunk = 0;
  float f(const char *key, float fallback = 0) const {
    auto hit = values.find(key);
    return hit == values.end() ? fallback : hit->second;
  }
  float range(float a, float b) { return mix(a, b, rng.unit()); }
  explicit Tree(const Dictionary &p)
      : seed(int64_t(p["seed"])), rng(seed, 0), height(p["height"]),
        radius(p["radius"]), maturity(p["mature"]) {
    Dictionary fields = p["fields"];
    for (auto k : fields.keys())
      values[String(k).utf8().get_data()] = float(fields[k]);
    Dictionary traits = p["switches"];
    shape = traits.get("branches.crown_shape", "");
    leaf_style = traits.get("foliage.style", "");
    leader = traits.get("trunk.termination", "") == "LeaderBranch";
    leader_branches =
        traits.get("trunk.leader_has_branches", "false") == "true";
    split_enabled = traits.get("split.enabled", "false") == "true";
    undergrowth = p["under"];
    leaves = traits.get("foliage.enabled", "true") == "true";
    floor = traits.get("branches.floor_avoidance", "false") == "true";
    fruit = p["fruit"].get_type() != Variant::NIL;
    flowers = p["bloom"].get_type() != Variant::NIL;

    nodes.reserve(256);
  }
  float trunk_radius(float t) const {
    return radius * mix(f("trunk.flare"), f("trunk.taper"),
                        powf(unit(t), std::max(.001f, f("trunk.taper_curve"))));
  }
  Vector3 trunk_at(float t) const {
    float s = f("trunk.randomness") * t * height * .3f;
    return {s * sinf(t * pi + seed * .1f), height * t,
            s * cosf(t * 2.718281828f + seed * .2f)};
  }
  Vector3 point(const Node &n, float t) const {
    if (n.parent < 0)
      return trunk_at(t);
    float bend =
        f("branches.gravity_strength") * (1.f - f("branches.stiffness")) * .55f;
    float wave = sinf(t * tau + seed * .01f) * sinf(t * pi) *
                 f("branches.sinuosity") * .065f;
    auto position =
        n.start +
        (n.dir * t - up * (bend * t * t) + side(n.dir) * wave) * n.length;
    if (floor)
      position.y = std::max(f("branches.floor_level"), position.y);
    return position;
  }
  int add(Node n) {
    if (n.parent >= 0) {
      auto &parent = nodes[n.parent];
      parent.terminal = false;
      n.start = point(parent, n.attach);
      n.birth = parent.birth + n.attach * parent.duration;
      n.duration = n.parent == 0
                       ? maturity * f("growth.branch_fraction")
                       : parent.duration * f("growth.child_duration_scale");
      n.duration = std::max(.001f, std::min(maturity - n.birth, n.duration));
    }
    nodes.push_back(n);
    return int(nodes.size()) - 1;
  }
  Node child(int parent, int depth, Vector3 dir, float length, float attach,
             float ratio, float r) {
    float base = std::min(r, std::max(f("branches.min_twig_radius"),
                                      r * f("branches.radius_ratio")));
    float tip = std::min(base, std::max(f("branches.min_twig_radius") * .5f,
                                        base * (1 - f("branches.taper"))));
    return {parent, depth, {}, dir, length, base, tip, attach, ratio};
  }
  void subs(int index) {
    auto parent = nodes[index];
    if (parent.depth >= std::min(8.f, f("branches.recursion")) ||
        parent.length <= .001f)
      return;
    for (int i = 0;
         i < f("branches.sub_branch_count") && nodes.size() < max_nodes; ++i) {
      if (f("branches.break_chance") > 0 &&
          rng.unit() < f("branches.break_chance"))
        continue;
      float t = range(.3f, .8f), bias = f("branches.sub_branch_position_bias");
      t = mix(t, bias > 0 ? .8f : .3f, fabsf(bias));
      Vector3 tangent =
          (point(parent, t + .01f) - point(parent, t - .01f)).normalized();
      float span = range(30, 60) * rad, rotation = range(0, tau);
      Vector3 offset = radial(tangent, rotation);
      float length = parent.length * f("branches.sub_branch_scale") *
                     (1 - f("branches.apical_dominance") * parent.ratio * .4f);
      Vector3 start = point(parent, t);
      auto direction = [&](float sign) {
        Vector3 v = tangent * cosf(span) + offset * (sign * sinf(span));
        v.y *= 1 - f("branches.flatness");
        return v.normalized();
      };
      Vector3 dir = direction(1);
      for (int j = 1; j <= 10; ++j) {
        Vector3 p = start + dir * (length * j * .1f);
        if (p.y > 0 && p.y < height &&
            p.distance_to(trunk_at(p.y / height)) <
                trunk_radius(p.y / height)) {
          dir = direction(-1);
          break;
        }
      }
      if (floor && start.y + dir.y * length < f("branches.floor_level") &&
          dir.y < -.3f)
        continue;
      auto branch = child(index, parent.depth + 1, dir, length, t, parent.ratio,
                          mix(parent.base, parent.tip, t));
      subs(add(branch));
    }
  }
  float crown(float t) const {
    if (shape == "Conical")
      return 1 - .8f * t;
    if (shape == "Spherical")
      return .2f + .8f * sinf(pi * t);
    if (shape == "Hemispherical")
      return .2f + .8f * sinf(.5f * pi * t);
    if (shape == "InverseConical")
      return .2f + .8f * t;
    if (shape == "TaperedCylindrical")
      return 1 - .5f * t;
    if (shape == "Flame")
      return t < .7f ? .3f + t : 1 - .8f * (t - .7f) / .3f;
    return 1;
  }
  void sprout() {
    Node base{-1, 0, {}, up, height, trunk_radius(0), trunk_radius(1), 0, 0};
    base.duration = std::max(.001f, f("growth.trunk_fraction") * maturity);
    add(base);
    std::vector<Node> primaries;
    float start = height * f("branches.start"),
          zone = height * f("branches.end") - start,
          step = 1 / (f("branches.density") + .001f), angle = 0;
    Random crown_rng(seed, 0x43524f57u);
    float opening = crown_rng.unit() * tau,
          breadth = mix(-.13f, .09f, crown_rng.unit()),
          lobes = crown_rng.unit() * tau, tiers = mix(4, 7, crown_rng.unit());
    float strength = unit(f("branches.length_variation") * 6.f) *
                     (undergrowth ? 1.f : unit(2 - f("branches.length")));
    for (int i = 0; i < floorf(zone / step) && i < max_nodes; ++i) {
      float y = start + step * i + range(0, step * .5f);
      if (y > start + zone)
        break;
      if (f("branches.break_chance") > 0 &&
          rng.unit() < f("branches.break_chance"))
        continue;
      angle += f("branches.phyllotaxis_angle") + range(-10, 10);
      float t = y / height, ratio = (y - start) / zone, azimuth = angle * rad;
      float slope =
          unit((f("branches.angle") +
                f("branches.crown_angle_variation") * (ratio - .5f) * 30) /
               90);
      auto outward = Vector3(cosf(azimuth), 0, sinf(azimuth));
      auto dir = up.lerp(outward, slope);
      if (f("branches.flatness") > 0) {
        dir.y *= 1 - f("branches.flatness");
        dir.normalize();
      }
      Vector3 noise{range(-1, 1), range(-1, 1), range(-1, 1)};
      dir = (dir + noise.normalized() * f("branches.randomness") +
             up * f("branches.up_attraction"))
                .normalized();
      float relief = shape == "Conical"
                         ? .18f * cosf(ratio * tiers * tau + lobes)
                         : .12f * cosf(3 * azimuth + lobes + 2 * ratio);
      float reach =
          1 + strength *
                  std::clamp(breadth + .17f * cosf(azimuth - opening) + relief,
                             -.38f, .24f) *
                  (1 - .5f * ratio);
      float length = height * f("branches.length") *
                     mix(1, crown(ratio), f("branches.crown_influence")) *
                     (1 - f("branches.apical_dominance") * ratio * .5f) *
                     range(1 - f("branches.length_variation"), 1) * reach;
      dir.y += sinf(f("branches.angle_curve") * ratio * 30 * rad);
      dir.normalize();
      if (floor && y + dir.y * length < f("branches.floor_level") &&
          dir.y < -.3f)
        continue;
      primaries.push_back(child(0, 1, dir, length, t, ratio, trunk_radius(t)));
    }
    if (leader) {
      float top = trunk_radius(1);
      int leader_index = add({0,
                              0,
                              {},
                              up,
                              height * f("trunk.leader_length"),
                              top,
                              top * f("trunk.leader_taper"),
                              1,
                              1});
      if (leader_branches)
        subs(leader_index);
    }
    bool splits = split_enabled;
    for (auto b : primaries) {
      if (nodes.size() + 3 > max_nodes)
        break;
      if (splits && rng.unit() <= f("split.probability") &&
          b.base >= f("split.radius_threshold")) {
        float t = f("split.position"), len = b.length * (1 - t),
              a = f("split.angle") * .5f * rad;
        float end = b.tip * .63f;
        b.tip = mix(b.base, b.tip, t) * .7f;
        b.length *= t;
        int base_id = add(b);
        auto offset = radial(b.dir, range(0, tau));
        for (int sign : {1, -1}) {
          if (nodes.size() >= max_nodes)
            break;
          auto direction = b.dir * cosf(a) + offset * (sign * sinf(a));
          subs(add({base_id,
                    b.depth,
                    {},
                    direction,
                    len * range(.9f, 1.1f),
                    b.tip,
                    end,
                    1,
                    b.ratio}));
        }
      } else
        subs(add(b));
    }
    // Strands have their own stream so enabling them keeps the scaffold stable.
    Random strands(seed, 0x57504e47u);
    int count = nodes.size();
    for (int i = 1; i < count && nodes.size() < max_nodes; ++i) {
      auto b = nodes[i];
      if (!b.terminal)
        continue;
      for (int j = 0; j < int(f("branches.strands.density") * b.length) &&
                      nodes.size() < max_nodes;
           ++j) {
        float t = mix(f("branches.strands.start"), 1, strands.unit());
        float length =
            std::min(f("branches.strands.length") * height,
                     point(b, t).y - f("branches.strands.clearance"));
        if (length <= 0)
          continue;
        auto dir = (-up + radial(up, strands.unit() * tau) *
                              sinf(f("branches.strands.spread") * rad))
                       .normalized();
        Node strand = child(i, b.depth + 1, dir, length, t, b.ratio, b.tip);
        strand.strand = true;
        add(strand);
      }
    }
  }
  void advance(float age) {
    for (auto &n : nodes) {
      n.progress = age < 0 ? 1.f : unit((age - n.birth) / n.duration);
      float lag = std::min(std::max(maturity - n.duration - n.birth, 0.f),
                           f("growth.thickening_lag"));
      n.thickness = age < 0 ? 1.f : unit((age - n.birth) / (n.duration + lag));
      n.origin = n.start;
      if (n.parent >= 0) {
        auto &p = nodes[n.parent];
        n.origin = p.origin + (n.start - p.start) * p.progress;
      }
    }
  }
  PackedByteArray state() const {
    std::vector<Vector4> table;
    table.push_back({float(nodes.size()), 0, 0, 0});
    for (auto &n : nodes) {
      table.push_back(vec(n.origin, n.progress));
      table.push_back({n.thickness, n.thickness, n.progress, -1});
      table.insert(table.end(), 2, Vector4());
      table.push_back({0, 0, 0, n.progress > 0 ? 1.f : 0.f});
    }
    table.resize((table.size() + 255) / 256 * 256);
    return pack<PackedByteArray>(table);
  }
  void wood(Surface &surface, int index, int level, bool gpu) {
    auto &b = nodes[index];
    int sides =
        std::clamp(int(!index ? f("trunk.radial_segments")
                              : f("mesh.min_radial_segments") +
                                    b.base * f("mesh.resolution_scale")),
                   3, 32);
    sides = std::max(
        3, std::min(sides, int(f("mesh.max_radial_segments", 16))) >> level);
    int rings = std::clamp(int(index ? 2 + b.length * f("branches.sinuosity")
                                     : f("trunk.height_segments")) >>
                               level,
                           1, 48);
    int first = surface.positions.size();
    for (int j = 0; j <= rings; ++j) {
      float t = float(j) / rings;
      Vector3 axis = point(b, t) - b.start;
      Vector3 tangent =
          (point(b, t + .005f) - point(b, t - .005f)).normalized();
      if (tangent.is_zero_approx())
        tangent = up;
      float radius = index ? mix(b.base, b.tip, t) : trunk_radius(t);
      float twist = f(index ? "branches.twist" : "trunk.twist") * t * rad;
      auto normal_base = side(b.dir);
      auto along =
          (normal_base - tangent * normal_base.dot(tangent)).normalized();
      for (int k = 0; k <= sides; ++k) {
        float u = float(k) / sides;
        float a = u * tau + twist;
        auto normal = along * cosf(a) + tangent.cross(along) * sinf(a);
        float flare = 1;
        if (!index && f("trunk.root_flare_count") > 0) {
          float level =
              unit(1 - t / std::max(.001f, f("trunk.root_flare_height")));
          flare +=
              level * f("trunk.root_flare_spread") *
              powf(std::max(0.f, cosf(a * f("trunk.root_flare_count"))), 3);
        }
        Vector3 off = normal * (radius * flare);
        Vertex v{b.origin + axis * b.progress + off * b.thickness,
                 normal,
                 {u, t * b.length},
                 {radius, 1}};
        v.tag = {float(index), 0, 0, 0};
        v.axis = vec(axis, t);
        v.offset = vec(off);
        int id = surface.add(v, gpu);
        if (j && k) {
          int prev = id - sides - 1;
          surface.tri(prev - 1, prev, id);
          surface.tri(prev - 1, id, id - 1);
        }
      }
    }
    if (b.terminal) {
      int end = first + rings * (sides + 1);
      for (int j = 1; j < sides - 1; ++j)
        surface.tri(end, end + j + 1, end + j);
    }
  }
  void decorate(Surface &foliage, Surface &bloom, int index, int level,
                int keep, bool gpu) {
    auto &b = nodes[index];
    if (!leaves || (!b.terminal && b.tip > f("foliage.radius_threshold")) ||
        (!index && nodes.size() > 1))
      return;
    if (foliage.positions.size() >= 300000 || f("foliage.density") <= 0)
      return;
    Random random(seed, 0x4c450000u + index);
    int clusters = std::clamp(int(b.length * f("foliage.density") *
                                  (b.strand ? f("foliage.strand_density") : 1)),
                              1, 64);
    int per = std::clamp(int(f("foliage.cluster_size")), 1, 12);
    for (int i = 0; i < clusters * per; ++i) {
      float t = mix(.2f, 1, random.unit());
      float phase = random.unit() * tau, azimuth = random.unit() * tau;
      float size =
          f("foliage.leaf_size") *
          (1 + (random.unit() * 2 - 1) * f("foliage.leaf_size_variation")) *
          (b.strand ? f("foliage.strand_size") : 1);
      float brightness =
          .25f * (1 + (random.unit() * 2 - 1) * f("foliage.color_variation"));
      if (i % keep || foliage.positions.size() >= 300000)
        continue;
      auto axis = point(b, t) - b.start;
      auto centre = b.origin + axis * b.progress;
      if (!level)
        leaf_points.push_back(centre);
      bool edible = fruit && i % 31 == 0;
      bool flower = flowers && i % 7 == 1;
      if (edible) {
        size = std::max(.035f, size * .37f);
        if (!level)
          fruits.push_back(Array::make(int64_t(std::bit_cast<uint32_t>(phase)),
                                       triple(centre), size * .5f,
                                       fmodf(phase * 7.31f + .137f, 1.f)));
      }
      auto &s = flower ? bloom : foliage;
      auto dir =
          Vector3(cosf(azimuth), .35f - f("foliage.droop"), sinf(azimuth))
              .normalized();
      auto across = side(dir);
      auto normal = dir.cross(across).normalized();
      float width =
          leaf_style == "NeedleCluster" ? f("foliage.needle_width") : .6f;
      if (edible)
        width = 1;
      float scale = size * sqrtf(float(keep));
      std::array<Vector2, 6> corners{{{0, -.4f},
                                      {-.5f, -.05f},
                                      {-.36f, .37f},
                                      {0, .6f},
                                      {.36f, .37f},
                                      {.5f, -.05f}}};
      int first = s.positions.size();
      for (auto corner : corners) {
        Vector3 off = (dir * corner.y + across * (corner.x * width)) * scale;
        auto n = (normal + up * f("foliage.normal_bend") * .5f).normalized();
        Vertex v{centre + off * b.progress,
                 n,
                 {corner.x + .5f, .6f - corner.y},
                 {1, unit(.55f + t * .45f)},
                 {brightness, brightness, brightness,
                  flower   ? 0.f
                  : edible ? .25f
                           : 1.f},
                 vec(off, phase)};
        v.tag = {float(index), 1, 0, 0};
        v.axis = vec(axis, t);
        v.offset = vec(off);
        s.add(v, gpu);
      }
      for (int j = 1; j < 5; ++j)
        s.tri(first, first + j + 1, first + j);
    }
  }
  void describe(Dictionary &r) {
    for (auto &b : nodes) {
      Vector3 a = b.origin, z = b.origin + (point(b, 1) - b.start) * b.progress;
      float r0 = b.base * b.thickness, r1 = b.tip * b.thickness;
      skeleton.insert(skeleton.end(),
                      {a.x, a.y, a.z, z.x, z.y, z.z, r0, r1, b.birth,
                       b.duration, float(b.parent), float(b.depth)});
      if (b.depth == 0 || r0 >= .06f) {
        capsules.insert(capsules.end(), {a.x, a.y, a.z, z.x, z.y, z.z, r0});
        if (b.depth == 0)
          ++trunk;
      }
      Vector3 pad(r0, r0, r0);
      low = low.min(a.min(z) - pad);
      high = high.max(a.max(z) + pad);
    }
    r["trunk"] = trunk;
    r["capsules"] = pack<PackedFloat32Array>(capsules);
    r["skeleton"] = pack<PackedFloat32Array>(skeleton);
    r["leaves"] = pack<PackedVector3Array>(leaf_points);
    r["fruit_points"] = fruits;
    r["min"] = triple(low);
    r["max"] = triple(high);
  }
};
} // namespace
void grow(Dictionary &r, const Dictionary &p, const Dictionary &q) {
  Tree t(p);
  t.sprout();
  String op = q["op"];
  bool gpu = op == "gpu";
  t.advance(q.get("age", -1.f));
  Array surfaces;
  surfaces.resize(12);
  r["surfaces"] = surfaces;
  if (gpu || op == "state") {
    r["state"] = t.state();
    if (!gpu)
      return;
    t.advance(-1.f);
  }
  for (int level = 0; level < (op == "pool" ? 3 : 1); ++level) {
    float minimum = level == 0 ? 0
                               : float(q.get(level == 1 ? "min1" : "min2",
                                             level == 1 ? .015f : .05f));
    int keep = level == 0 ? 1
                          : std::clamp(int(q.get(level == 1 ? "keep1" : "keep2",
                                                 level == 1 ? 3 : 8)),
                                       1, 1024);
    Surface wood, foliage, bloom;
    for (size_t i = 0; i < t.nodes.size(); ++i) {
      const auto &n = t.nodes[i];
      if (!i || (n.base >= minimum && n.progress > 0))
        t.wood(wood, i, level, gpu);
      if (n.progress > 0)
        t.decorate(foliage, bloom, i, level, keep, gpu);
    }
    surfaces[4 * level] = wood.build();
    surfaces[4 * level + 1] = foliage.build();
    surfaces[4 * level + 2] = bloom.build();
  }
  t.describe(r);
}
} // namespace flora
