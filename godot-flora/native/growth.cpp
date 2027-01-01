#include "foliage.hpp"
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
  float phase = 0, flush = 1;
  bool terminal = true, strand = false;
};
struct Tree {
  int32_t seed;
  Random rng;
  std::map<std::string, float, std::less<>> values;
  String shape, leaf_style, placement, orientation, fruit_shape;
  bool collars, pointed, crown_density, scanned, maple, japanese;
  float lean, bend, wave, floor_y, clearance, leaf_threshold;
  Vector3 trunk_phase;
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
    scanned = p["scan"].get_type() == Variant::STRING;
    japanese = scanned && p["scan"] == "JapaneseMaple";
    maple = japanese || (scanned && p["scan"] == "Maple");
    placement = traits.get("foliage.placement", "");
    orientation = traits.get("foliage.orientation", "");
    fruit_shape = p["fruit"].get_type() == Variant::NIL
                      ? String()
                      : String(p["fruit_shape"]);
    crown_density = traits.get("foliage.use_crown_density", "false") == "true";
    collars = traits.get("mesh.collar_enabled", "false") == "true";
    pointed = traits.get("trunk.termination", "") == "PointedTip";
    leader = traits.get("trunk.termination", "") == "LeaderBranch";
    leader_branches =
        traits.get("trunk.leader_has_branches", "false") == "true";
    split_enabled = traits.get("split.enabled", "false") == "true";
    undergrowth = p["under"];
    leaves = traits.get("foliage.enabled", "true") == "true";
    floor = traits.get("branches.floor_avoidance", "false") == "true";
    fruit = p["fruit"].get_type() != Variant::NIL;
    flowers = p["bloom"].get_type() != Variant::NIL;

    // A 32-bit seed cast to float can swallow a whole turn of the curve.
    Random curves(seed, 0x43555256u);
    trunk_phase = Vector3(curves.unit(), curves.unit(), curves.unit()) * tau;
    lean = f("trunk.randomness") * height * .38f;
    bend = f("branches.gravity_strength") * (1 - f("branches.stiffness"));
    wave = f("branches.sinuosity") * .065f;
    floor_y = f("branches.floor_level");
    clearance = f("branches.strands.clearance");
    leaf_threshold = f("growth.leaf_threshold");
    nodes.reserve(256);
  }
  float trunk_radius(float t) const {
    return radius * mix(f("trunk.flare"), f("trunk.taper"),
                        powf(unit(t), std::max(.001f, f("trunk.taper_curve"))));
  }
  Vector3 trunk_at(float t) const {
    float s = lean * t;
    return {s * (sinf(t * pi + trunk_phase.x) +
                 .22f * sinf(t * tau + trunk_phase.z)),
            height * t, s * cosf(t * pi + trunk_phase.y)};
  }
  Vector3 point(const Node &n, float t) const {
    if (n.parent < 0)
      return trunk_at(t);
    // Weeping boughs arch first. Hanging strands already point downwards,
    // so applying the parent's gravity again would bury them in the ground.
    float sag = n.strand || n.depth == 0 ? 0 : bend * (.18f + .045f * n.depth);
    float sway = sinf(t * tau + n.phase) * sinf(t * pi) * wave;
    Vector3 position =
        n.start +
        (n.dir * t - up * (sag * t * t) + side(n.dir) * sway) * n.length;
    if (n.strand)
      position.y = std::max(clearance, position.y);
    if (floor)
      position.y = std::max(floor_y, position.y);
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
    n.phase = Random(seed, 0x424e0000u + nodes.size()).unit() * tau;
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
    // Recursion counts generations *after* the primary boughs.
    if (std::max(1, parent.depth) > std::min(8.f, f("branches.recursion")) ||
        parent.length <= .001f)
      return;
    int count = int(f("branches.sub_branch_count"));
    float turn = range(0, tau);
    for (int i = 0; i < count && nodes.size() < max_nodes; ++i) {
      if (f("branches.break_chance") > 0 &&
          rng.unit() < f("branches.break_chance"))
        continue;
      float t = .23f + .7f * (i + range(.1f, .9f)) / count;
      float bias = f("branches.sub_branch_position_bias");
      t = mix(t, bias > 0 ? .93f : .23f, .65f * fabsf(bias));
      Vector3 tangent =
          (point(parent, t + .01f) - point(parent, t - .01f)).normalized();
      float span = range(32, 64) * rad;
      float rotation =
          turn + i * f("branches.phyllotaxis_angle") * rad + range(-.3f, .3f);
      Vector3 offset = radial(tangent, rotation);
      float length = parent.length * f("branches.sub_branch_scale") *
                     (1 - f("branches.apical_dominance") * parent.ratio * .4f);
      Vector3 start = point(parent, t);
      auto direction = [&](float sign) {
        Vector3 v = tangent * cosf(span) + offset * (sign * sinf(span));
        v.y *= 1 - f("branches.flatness");
        v.y += f("branches.up_attraction") * .55f;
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
  Branching::Shape profile() const {
    if (shape == "Conical") return Branching::Conical;
    if (shape == "Spherical") return Branching::Spherical;
    if (shape == "Hemispherical") return Branching::Hemispherical;
    if (shape == "InverseConical") return Branching::InverseConical;
    if (shape == "TaperedCylindrical") return Branching::TaperedCylindrical;
    if (shape == "Spreading") return Branching::Spreading;
    if (shape == "Flame") return Branching::Flame;
    return Branching::Other;
  }
  float crown(float t) const { return Branching::crown(profile(), t, sinf); }
  void sprout() {
    Node base{-1, 0, {}, up, height, trunk_radius(0), trunk_radius(1), 0, 0};
    base.duration = std::max(.001f, f("growth.trunk_fraction") * maturity);
    add(base);
    std::vector<Node> primaries;
    Branching branches{height, f("branches.start"), f("branches.end"),
        f("branches.density"), f("branches.break_chance"), f("branches.phyllotaxis_angle"),
        f("branches.angle"), f("branches.crown_angle_variation"), f("branches.flatness"),
        f("branches.randomness"), f("branches.up_attraction"), f("branches.length"),
        f("branches.length_variation"), f("branches.crown_influence"),
        f("branches.apical_dominance"), f("branches.angle_curve")};
    branches.sprout(rng, seed, profile(), undergrowth, max_nodes, sinf, cosf,
        [](float &x, float &y, float &z) {
          Vector3 v = Vector3(x, y, z).normalized();
          x = v.x; y = v.y; z = v.z;
        },
        [&](float t, float ratio, float x, float y, float z, float length) {
          if (floor && t * height + y * length < f("branches.floor_level") && y < -.3f)
            return;
          primaries.push_back(child(0, 1, {x,y,z}, length, t, ratio, trunk_radius(t)));
        });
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
      float bud = unit((n.progress - leaf_threshold) /
                       std::max(.001f, 1 - leaf_threshold));
      n.flush = n.progress >= 1 ? 1 : bud * bud * (3 - 2 * bud);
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
      table.push_back({n.thickness, n.thickness, n.flush, -1});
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
    int roots = index ? 0 : int(f("trunk.root_flare_count"));
    float spread = f("trunk.root_flare_spread");
    float root_zone = f("trunk.root_flare_height");
    bool buttress = roots && spread > 0 && root_zone > 0 && level < 2;
    if (buttress)
      sides = std::max(sides, std::min(32, roots * (level ? 2 : 4)));
    int rings = std::clamp(int(index ? 3 + b.length * f("branches.sinuosity")
                                     : f("trunk.height_segments")) >>
                               level,
                           1, 48);
    // Allocate two early rings to the buttress and one to a branch collar.
    float neck = index && b.depth && collars && !level
                     ? std::min(.4f, b.base * f("mesh.collar_length") /
                                         std::max(.001f, b.length))
                     : 0;
    int extra = buttress ? 2 : int(neck > 0);
    float twist = f(index ? "branches.twist" : "trunk.twist") * rad;
    int first = surface.positions.size();
    Vector3 along = side(b.dir);
    for (int j = 0; j <= rings + extra; ++j) {
      float t = float(j) / (rings + extra);
      if (buttress) {
        float zone = std::min(root_zone, .45f);
        t = j < 2 ? j * .38f * zone : mix(zone, 1, float(j - 2) / rings);
      } else if (neck > 0)
        t = j == 0 ? 0 : mix(neck, 1, float(j - 1) / rings);
      Vector3 axis = point(b, t) - b.start;
      Vector3 tangent =
          (point(b, t + .005f) - point(b, t - .005f)).normalized();
      if (tangent.is_zero_approx())
        tangent = b.dir;
      float radius = index ? mix(b.base, b.tip, t) : trunk_radius(t);
      if (neck > 0 && !j)
        radius *= 1.38f;
      if (pointed && !index && j == rings + extra)
        radius *= .04f;
      // Transport the previous frame through bends without flipping the UV
      // seam.
      along = (along - tangent * along.dot(tangent)).normalized();
      if (along.is_zero_approx())
        along = side(tangent);
      Vector3 across = tangent.cross(along);
      for (int k = 0; k <= sides; ++k) {
        float u = float(k) / sides;
        float a = (k == sides ? 0 : u * tau) + twist * t;
        auto normal = along * cosf(a) + across * sinf(a);
        float flare = 1;
        if (roots && root_zone > 0) {
          float weight = unit(1 - t / root_zone);
          float ridge = std::max(0.f, cosf(roots * a));
          flare += weight * weight * spread * ridge * ridge;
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
    if (buttress) {
      // The changing root radius also changes the normal, especially between
      // ribs.
      for (int j = 0; j < 2; ++j) {
        int base = first + j * (sides + 1);
        for (int k = 0; k < sides; ++k) {
          auto &p = surface.positions;
          Vector3 ring =
              p[base + (k + 1) % sides] - p[base + (k + sides - 1) % sides];
          Vector3 rise = p[base + k + sides + 1] - p[base + k];
          Vector3 normal = ring.cross(rise).normalized();
          if (!normal.is_zero_approx())
            surface.normals[base + k] = normal;
        }
        surface.normals[base + sides] = surface.normals[base];
      }
    }
    if (b.terminal || (!index && !leader)) {
      int end = first + (rings + extra) * (sides + 1);
      for (int j = 1; j < sides - 1; ++j)
        surface.tri(end, end + j + 1, end + j);
    }
  }
  void decorate(Surface &foliage, Surface &bloom, int index, int level,
                int keep, bool gpu) {
    auto &b = nodes[index];
    if (!leaves || (!index && nodes.size() > 1) || (!gpu && b.flush <= 0) ||
        (!b.terminal && (placement == "TerminalBranches" ||
                         b.tip > f("foliage.radius_threshold"))))
      return;
    bool tips = placement == "TipClusters", palm = leaf_style == "Frond";
    bool spray = leaf_style == "FirSpray",
         needle = leaf_style == "NeedleCluster";
    bool round = leaf_style == "ClusterSphere",
         star = leaf_style == "StarBurst";
    bool follow = orientation == "FollowBranch",
         upward = orientation == "RandomUpward";
    bool flat = orientation == "HorizontalSpread";
    float density =
        f("foliage.density") * (b.strand ? f("foliage.strand_density") : 1);
    float size =
        f("foliage.leaf_size") * (b.strand ? f("foliage.strand_size") : 1);
    if (density <= 0 || size <= 0)
      return;
    if (crown_density)
      density *= .65f + .35f * crown(b.ratio);
    int clusters = std::clamp(int(b.length * density + .5f), 1, 64);
    int per = std::clamp(int(f("foliage.cluster_size")), 1, 32);
    int count = clusters * per;
    float droop = f("foliage.droop"),
          rotation = f("foliage.rotation_variation");
    float hue = f("foliage.hue_variation"),
          contrast = f("foliage.color_variation");
    float occlusion = f("foliage.occlusion"),
          falloff = f("foliage.height_falloff");
    float variation = f("foliage.leaf_size_variation"),
          normal_bend = f("foliage.normal_bend");
    float share = fruit ? f("foliage.fruit.share") : 0,
          fruit_radius = f("foliage.fruit.radius");
    float width = b.strand                                     ? .16f
                  : leaf_style == "SingleQuad" && !undergrowth ? .23f
                  : needle || spray ? f("foliage.needle_width") * .51f
                  : star            ? .24f
                  : round           ? .58f
                                    : .44f;
    float strand_angle = f("foliage.strand_angle") * rad;
    // Rotate the retained member across twigs instead of always selecting
    // blade zero. An isolated frond keeps its length even on the last LOD.
    int stride = palm ? 1 : std::min(keep, count);
    int first = index % stride;
    float compensate = std::min(2.45f, sqrtf(float(stride)));
    Random random(seed, 0x4c450000u + index);
    Random crop(seed, 0x46520000u + index);
    float turn = random.unit() * tau;
    for (int i = 0; i < count; ++i) {
      // Advance independent streams even for discarded blades. All levels
      // share the same anchors, colours and phase/harvest identifiers.
      float offset = random.unit(), phase = random.unit() * tau;
      float scatter = random.unit() * 2 - 1, tilt = random.unit() * 2 - 1;
      float stretch = random.unit() * 2 - 1, light = random.unit() * 2 - 1;
      float warmth = (random.unit() * 2 - 1) * hue;
      bool edible = crop.unit() < share && fruit_radius > 0;
      bool flower = flowers && !edible && i % 7 == 1;
      // An even stride must still sample both sides of a spray.
      int slot = stride % 2 ? first : first ^ ((i / stride) & 1);
      if (i % stride != slot)
        continue;
      if (foliage.positions.size() + bloom.positions.size() +
              Blade::max_vertices >
          300000)
        return;
      float u = (i / per + .5f + (offset - .5f) * .74f) / clusters;
      float t = tips ? .68f + .32f * u : .13f + .87f * u;
      if (!b.depth && index && (spray || needle))
        t = (i + .5f) / count;
      Vector3 at = point(b, t);
      auto axis = at - b.start;
      auto anchor = b.origin + axis * b.progress;
      float h = unit(at.y / height);
      float exposure = unit(.16f + .44f * t + .4f * h);
      float brightness = .25f * (1 + light * contrast) *
                         (1 - occlusion * (1 - exposure) * .8f);
      Color color(brightness * (1 + .36f * warmth), brightness,
                  brightness * (1 - .48f * warmth),
                  edible   ? .25f
                  : flower ? 0.f
                           : 1.f);
      Blade blade{flower ? bloom : foliage,
                  gpu,
                  index,
                  anchor,
                  axis,
                  t,
                  b.flush,
                  phase,
                  color};
      if (edible) {
        float aspect = fruit_shape == "Cone"  ? 1.85f
                       : fruit_shape == "Nut" ? 1.2f
                                              : 1;
        if (!level) {
          auto centre = anchor - up * (fruit_radius * aspect * b.flush);
          fruits.push_back(Array::make(int64_t(std::bit_cast<uint32_t>(phase)),
                                       triple(centre), fruit_radius * b.flush,
                                       fmodf(phase * 7.31f + .137f, 1.f)));
          blade.fruit(fruit_radius, aspect,
                      fruit_shape == "Cone" ? .48f : .95f);
        } else
          blade.leaf(-up * (2 * aspect * fruit_radius),
                     Vector3(fruit_radius, 0, 0), Vector3(0, 0, 1), true);
        continue;
      }
      if (!level && !flower)
        leaf_points.push_back(anchor);
      Vector3 tangent =
          (point(b, t + .005f) - point(b, t - .005f)).normalized();
      if (tangent.is_zero_approx())
        tangent = b.dir;
      float azimuth = turn + i * 2.39996323f + scatter * rotation;
      Vector3 ray(cosf(azimuth), 0, sinf(azimuth));
      Vector3 dir;
      if (!b.depth && index && (spray || needle))
        dir = ray * (1.2f - t) + up * (.35f + .65f * t);
      else if (b.strand)
        dir = ray * sinf(strand_angle + tilt * .28f) -
              up * cosf(strand_angle + tilt * .28f);
      else if (palm)
        dir = b.dir + ray * rotation + up * (tilt * .38f);
      else if (spray || needle) {
        Vector3 fan = side(tangent);
        float sign = (i % 2 ? 1.f : -1.f);
        dir = tangent * (.5f + .42f * offset) + fan * sign +
              up * ((spray ? -.28f : .12f) + tilt * .58f - droop);
      } else if (follow)
        dir =
            tangent + radial(tangent, azimuth) * (.36f + rotation) - up * droop;
      else {
        dir = ray + up * ((upward ? .87f
                           : flat ? .08f
                                  : .34f) +
                          tilt * (flat ? .24f : .86f) - droop);
        if (!flat && !upward)
          dir += tangent * (round ? .26f : .52f);
      }
      dir.normalize();
      Vector3 across = side(dir);
      if (palm) {
        blade.frond(dir, across, size * (1 + variation * stretch), droop,
                    level);
        continue;
      }
      // Roll broad leaves out of the horizontal plane. Bend shading normals
      // towards the sky and the outside of the crown for softer clumps.
      float roll = rotation * scatter * 1.5f;
      across = across * cosf(roll) + dir.cross(across) * sinf(roll);
      Vector3 normal = across.cross(dir).normalized();
      if (normal.y < 0)
        normal = -normal;
      normal = (normal + (up + ray * .42f) * normal_bend).normalized();
      float length = size * (1 + variation * stretch) *
                     (1 - falloff * (1 - h) * .6f) * compensate;
      if (spray || needle) {
        // Shorter towards branch tips. Cap the size of individual distant
        // sprays so one coarse diamond cannot dominate the treetop.
        length *= (1.57f - .33f * t) * (level == 2 ? .79f : 1.f);
      }
      if (round)
        length *= 1.28f;
      if (flower)
        length *= .62f;
      if (floor && dir.y < 0)
        length =
            std::min(length, std::max(.001f, at.y - floor_y) / (.12f - dir.y));
      if (!flower && scanned)
        blade.tile = std::min(3, int(phase * (4.f / tau)));
      if (flower && level < 2)
        blade.blossom(dir * length, across, normal);
      else if (!flower && (spray || needle))
        blade.spray(dir * length, across * (length * width), normal);
      else if (!flower && !level && maple)
        blade.maple(dir * length, across * (length * .59f), normal, japanese);
      else
        blade.leaf(dir * length, across * (length * width), normal,
                   level || b.strand || needle || leaf_style == "SingleQuad");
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
  r["needle_spray"] =
      t.leaf_style == "FirSpray" || t.leaf_style == "NeedleCluster";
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
    bool keep_boughs = level && !q.has(level == 1 ? "min1" : "min2");
    Surface wood, foliage, bloom;
    for (size_t i = 0; i < t.nodes.size(); ++i) {
      const auto &n = t.nodes[i];
      // Thin leaders and primary boughs still support whole clumps in winter.
      bool structural = keep_boughs && n.depth <= 1;
      if (!i || ((structural || n.base >= minimum) && n.progress > 0))
        t.wood(wood, i, level, gpu);
      if (n.progress > 0)
        t.decorate(foliage, bloom, i, level, keep, gpu);
    }
    // Endpoints alone miss root ridges, arching limbs and long fronds.
    for (const auto *surface : {&wood, &foliage, &bloom})
      for (auto position : surface->positions) {
        t.low = t.low.min(position);
        t.high = t.high.max(position);
      }
    surfaces[4 * level] = wood.build();
    surfaces[4 * level + 1] = foliage.build();
    surfaces[4 * level + 2] = bloom.build();
  }
  t.describe(r);
}
} // namespace flora
