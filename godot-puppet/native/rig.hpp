#pragma once
#include <algorithm>
#include <array>
#include <bit>
#include <cmath>
#include <godot_cpp/classes/ref_counted.hpp>
#include <map>
#include <stdexcept>
#include <vector>

namespace puppet {
using namespace godot;
const Vector3 Y(0, 1, 0), X(1, 0, 0), Z(0, 0, 1);
inline void require(bool ok, const char *message) {
  if (!ok) {
    throw std::invalid_argument(message);
  }
}
inline Dictionary dict(std::initializer_list<std::pair<const char *, Variant>> pairs) {
  Dictionary d;
  for (auto &[key, value] : pairs) {
    d[key] = value;
  }
  return d;
}
inline float unit(float t) { return std::clamp(t, 0.f, 1.f); }
inline Array arr(Vector3 v) { return Array::make(v.x, v.y, v.z); }
inline Array arr(Quaternion v) { return Array::make(v.x, v.y, v.z, v.w); }
inline Array frame(Transform3D t) {
  return Array::make(arr(t.origin), arr(t.basis.get_rotation_quaternion()),
                     arr(t.basis.get_scale()));
}
inline Vector3 vec(const Array &a) {
  require(a.size() == 3, "Expected three coordinates");
  Vector3 v(a[0], a[1], a[2]);
  require(v.is_finite(), "Non-finite coordinates");
  return v;
}
inline Vector3 normalize(Vector3 v, Vector3 fallback = Y) {
  return v.length_squared() > 1e-10f ? v.normalized() : fallback;
}
inline Quaternion axis_angle(Vector3 v) { return Quaternion(normalize(v), v.length()); }
inline Vector3 rotation_error(Quaternion target, Quaternion current) {
  auto q = (target * current.inverse()).normalized();
  if (q.w < 0) {
    q = -q;
  }
  return q.get_axis() * q.get_angle();
}
inline Transform3D transform(const Variant &value) {
  require(value.get_type() == Variant::TRANSFORM3D, "Expected Transform3D");
  Transform3D t = value;
  require(t.is_finite() && std::abs(t.basis.determinant()) > 1e-12,
          "Singular or non-finite transform");
  return t;
}
// Numeric order is also the public Puppet3D.Part order and the policy ABI.
enum PartIndex {
  Pelvis,
  LowerSpine,
  Chest,
  Head,
  UpperArmL,
  ForearmL,
  HandL,
  UpperArmR,
  ForearmR,
  HandR,
  ThighL,
  CalfL,
  FootL,
  ThighR,
  CalfR,
  FootR
};
constexpr int parent[] = {-1,       Pelvis, LowerSpine, Chest,    Chest,  UpperArmL,
                          ForearmL, Chest,  UpperArmR,  ForearmR, Pelvis, ThighL,
                          CalfL,    Pelvis, ThighR,     CalfR};
inline int limb(int i) { return i < 4 ? 0 : 1 + (i - 4) / 3; }
inline bool foot(int i) { return i == FootL || i == FootR; }
inline Array reference_skeleton() {
  Array bones;
  bones.append(Array::make("pelvis", -1, Array::make(0.0, 0.98, 0.0)));
  bones.append(Array::make("spine_01", 0, Array::make(0.0, 1.08, 0.0)));
  bones.append(Array::make("spine_02", 1, Array::make(0.0, 1.20, 0.0)));
  bones.append(Array::make("spine_03", 2, Array::make(0.0, 1.32, 0.0)));
  bones.append(Array::make("neck_01", 3, Array::make(0.0, 1.50, 0.0)));
  bones.append(Array::make("Head", 4, Array::make(0.0, 1.58, 0.0)));
  bones.append(Array::make("clavicle_l", 3, Array::make(-0.05, 1.44, 0.0)));
  bones.append(Array::make("upperarm_l", 6, Array::make(-0.19, 1.42, 0.0)));
  bones.append(Array::make("lowerarm_l", 7, Array::make(-0.27, 1.15, 0.0)));
  bones.append(Array::make("hand_l", 8, Array::make(-0.33, 0.90, 0.0)));
  bones.append(Array::make("clavicle_r", 3, Array::make(0.05, 1.44, 0.0)));
  bones.append(Array::make("upperarm_r", 10, Array::make(0.19, 1.42, 0.0)));
  bones.append(Array::make("lowerarm_r", 11, Array::make(0.27, 1.15, 0.0)));
  bones.append(Array::make("hand_r", 12, Array::make(0.33, 0.90, 0.0)));
  bones.append(Array::make("thigh_l", 0, Array::make(-0.10, 0.93, 0.0)));
  bones.append(Array::make("calf_l", 14, Array::make(-0.11, 0.51, 0.01)));
  bones.append(Array::make("foot_l", 15, Array::make(-0.12, 0.08, 0.02)));
  bones.append(Array::make("ball_l", 16, Array::make(-0.12, 0.025, -0.12)));
  bones.append(Array::make("thigh_r", 0, Array::make(0.10, 0.93, 0.0)));
  bones.append(Array::make("calf_r", 18, Array::make(0.11, 0.51, 0.01)));
  bones.append(Array::make("foot_r", 19, Array::make(0.12, 0.08, 0.02)));
  bones.append(Array::make("ball_r", 20, Array::make(0.12, 0.025, -0.12)));
  return bones;
}
constexpr const char *names[16][10] = {
    {"pelvis", "hips", "hip", "root_pelvis"},
    {"spine_01", "spine01", "spine", "spine1_lower"},
    {
        "spine_03",
        "spine03",
        "spine2",
        "chest",
        "upperchest",
        "spine_02",
        "spine1",
    },
    {"neck_01", "neck01", "neck", "head"},
    {
        "upperarm_l",
        "leftarm",
        "l_upperarm",
        "upperarm.l",
        "arm_l",
        "leftupperarm",
    },
    {
        "lowerarm_l",
        "leftforearm",
        "l_forearm",
        "forearm.l",
        "forearm_l",
        "leftlowerarm",
    },
    {"hand_l", "lefthand", "l_hand", "hand.l"},
    {
        "upperarm_r",
        "rightarm",
        "r_upperarm",
        "upperarm.r",
        "arm_r",
        "rightupperarm",
    },
    {
        "lowerarm_r",
        "rightforearm",
        "r_forearm",
        "forearm.r",
        "forearm_r",
        "rightlowerarm",
    },
    {"hand_r", "righthand", "r_hand", "hand.r"},
    {
        "thigh_l",
        "leftupleg",
        "l_thigh",
        "thigh.l",
        "upperleg_l",
        "leftupperleg",
    },
    {
        "calf_l",
        "leftleg",
        "l_calf",
        "shin.l",
        "shin_l",
        "lowerleg_l",
        "leftlowerleg",
    },
    {"foot_l", "leftfoot", "l_foot", "foot.l"},
    {
        "thigh_r",
        "rightupleg",
        "r_thigh",
        "thigh.r",
        "upperleg_r",
        "rightupperleg",
    },
    {
        "calf_r",
        "rightleg",
        "r_calf",
        "shin.r",
        "shin_r",
        "lowerleg_r",
        "rightlowerleg",
    },
    {"foot_r", "rightfoot", "r_foot", "foot.r"},
};
struct Part {
  int bone = -1;
  float mass = 0, radius = 0;
  Vector3 pos, center, end, size, anchor, velocity, spin, point, normal;
  Quaternion rot, shape, base, child;
  Vector3 lower, upper;
  Basis inertia;
  int contacts = 0;
  float load = 0, speed = 0, weight = 0, activation = 1;
  Transform3D target;
  Quaternion orientation() const { return target.basis.get_rotation_quaternion(); }
  Vector3 com() const { return pos + rot.xform(center); }
  Vector3 goal() const { return target.origin + orientation().xform(center); }
  std::vector<Vector3> vertices;

  // Keep extremal vertices along a spherical set of directions. Jolt builds
  // the actual convex shape from these support points on the Godot side.
  Variant hull() {
    if (vertices.size() < 8) {
      return {};
    }
    Array points;
    // A sparse or planar bind surface must keep the primitive collider.
    Vector3 a = vertices.front(), line, plane;
    bool solid = false;
    for (Vector3 b : vertices) {
      if (line.is_zero_approx()) {
        line = normalize(b - a, Vector3());
      } else if (plane.is_zero_approx()) {
        plane = normalize(line.cross(b - a), Vector3());
      } else if (std::abs(plane.dot(b - a)) > .0001f) {
        solid = true;
        break;
      }
    }
    if (!solid) {
      return {};
    }
    for (int i = 0; i < 64; i++) {
      float y = 1.f - 2.f * (i + .5f) / 64, r = std::sqrt(1 - y * y);
      Vector3 d(r * std::cos(2.4f * i), y, r * std::sin(2.4f * i));
      Vector3 best = *std::max_element(vertices.begin(), vertices.end(),
                                       [d](Vector3 a, Vector3 b) { return a.dot(d) < b.dot(d); });
      points.append(arr(best));
    }
    std::vector<Vector3>().swap(vertices);
    return points;
  }
  Dictionary spec(int i) {
    Dictionary p = dict({{"size", arr(size)},
                         {"center", arr(center)},
                         {"orientation", arr(shape)},
                         {"mass", mass},
                         {"pos", arr(pos)},
                         {"rot", arr(rot)},
                         {"hull", hull()},
                         {"velocity", arr(velocity)},
                         {"spin", arr(spin)},
                         {"anchor", arr(anchor)},
                         {"parent", Variant()},
                         {"joint", Variant()}});
    if (i) {
      p["parent"] = parent[i];
      p["joint"] = Array::make(arr(base), arr(child), arr(lower), arr(upper));
    }
    return p;
  }
};
struct Rig {
  std::array<Part, 16> body;
  std::vector<int> parents, indices, order;
  std::vector<Transform3D> local, global;
  Transform3D root;
  float height = 0, mass = 0;
  Dictionary cfg;
  float param(const char *key, float fallback) const { return cfg.get(key, fallback); }
  bool flag(const char *key, bool fallback = true) const { return cfg.get(key, fallback); }
  void animate(const Array &transforms, int offset) {
    require(offset >= 0 && offset + int(parents.size()) < transforms.size(),
            "Missing bone transforms");
    root = transform(transforms[offset]);
    for (int i : order) {
      local[i] = transform(transforms[offset + 1 + i]);
      global[i] = (parents[i] < 0 ? root : global[parents[i]]) * local[i];
      if (indices[i] >= 0) {
        body[indices[i]].target = global[i];
      }
    }
  }
  Dictionary mount(const Dictionary &r, const Array &poses) {
    cfg = Dictionary(r["config"]).duplicate();
    Array keys = cfg.keys();
    for (int i = 0; i < keys.size(); i++) {
      float x = cfg[keys[i]];
      require(std::isfinite(x) && (x >= 0 || String(keys[i]) == "getup_delay"),
              "Invalid profile property");
    }
    mass = param("total_mass", 70);
    require(mass >= .1f && param("getup_duration", 1.2f) >= .01f, "Invalid mass or getup_duration");
    Array labels = r["names"], ps = r["parents"], bones;
    int n = labels.size();
    require(n >= 16 && ps.size() == n && poses.size() == n + 1, "Incomplete humanoid skeleton");
    indices.assign(n, -1);
    parents.resize(n);
    global.resize(n);
    local.resize(n);
    std::vector<String> canonical;
    for (int i = 0; i < n; i++) {
      parents[i] = ps[i];
      require(parents[i] >= -1 && parents[i] < n, "Invalid bone parent");
      String s = String(labels[i]).strip_edges().to_lower();
      s = s.substr(s.rfind(":") + 1);
      for (auto prefix : {"armature|", "armature/", "mixamorig_", "mixamorig", "def-"}) {
        s = s.trim_prefix(prefix);
      }
      canonical.push_back(s);
    }
    // Bone indices need not be in hierarchy order.
    std::vector<int> depth(n);
    for (int i = 0; i < n; i++) {
      for (int j = parents[i]; j >= 0; j = parents[j]) {
        require(++depth[i] < n, "Cyclic skeleton");
      }
      order.push_back(i);
    }
    std::stable_sort(order.begin(), order.end(), [&](int a, int b) { return depth[a] < depth[b]; });
    for (int i = 0; i < 16; i++) {
      int b = -1;
      for (auto name : names[i]) {
        if (!name) {
          break;
        }
        auto it = std::find(canonical.begin(), canonical.end(), name);
        if (it != canonical.end()) {
          b = it - canonical.begin();
          break;
        }
      }
      require(b >= 0 && indices[b] < 0, "Missing humanoid bone (check bone_map)");
      int p = parents[b];
      while (p >= 0 && indices[p] < 0) {
        p = parents[p];
      }
      require((p < 0 ? -1 : indices[p]) == parent[i],
              "Incorrectly parented humanoid bones (check bone_map)");
      indices[b] = i;
      body[i].bone = b;
      bones.append(b);
    }
    animate(poses, 0);
    for (auto &p : body) {
      p.pos = p.target.origin;
      p.rot = p.orientation();
    }
    build_shapes();
    return dict({{"mounted", true}, {"bones", bones}});
  }
  void build_shapes() {
    static constexpr float fractions[] = {.1117, .1633, .1596, .0694, .0271, .0162, .0061, .0271,
                                          .0162, .0061, .1416, .0433, .0137, .1416, .0433, .0137};
    static constexpr float radii[] = {.055, .060, .058, .055, .028, .024, .022, .028,
                                      .024, .022, .04,  .03,  .025, .04,  .03,  .025};
    Vector3 up = normalize(body[Head].pos - body[Pelvis].pos);
    Vector3 right = normalize((body[UpperArmR].pos - body[UpperArmL].pos).slide(up),
                              up.get_any_perpendicular());
    Vector3 back = right.cross(up);
    Basis anatomical;
    anatomical.set_column(0, right);
    anatomical.set_column(1, up);
    anatomical.set_column(2, back);
    Quaternion axes = anatomical.get_rotation_quaternion();
    height = (body[Head].pos - (body[FootL].pos + body[FootR].pos) * .5f).length() / .785f;
    require(height > .01f, "Degenerate skeleton");
    float footScale = std::clamp(param("foot_mass_scale", 4), .1f, 10.f);
    for (int i = 0; i < 16; i++) {
      Part &p = body[i];
      Quaternion inv = p.rot.inverse();
      float fraction = fractions[i];
      if (foot(i)) {
        fraction *= footScale;
      }
      if (i == ThighL || i == ThighR) {
        fraction -= (footScale - 1) * fractions[12];
      }
      p.mass = fraction * mass;
      p.radius = radii[i] * height;
      Vector3 segment;
      if (i == 0) {
        segment = (body[ThighL].pos + body[ThighR].pos) * .5f - p.pos;
      } else if (i == 3) {
        segment = up * height * .174f;
      } else if (i == HandL || i == HandR) {
        segment = normalize(p.pos - body[i - 1].pos) * height * .08f;
      } else if (foot(i)) {
        segment = -back * height * .12f - up * height * .045f;
      } else {
        segment = body[i + 1].pos - p.pos;
      }
      p.end = inv.xform(segment);
      p.center = p.end * .5f;
      Vector3 axis = p.end;
      if (i == 0 || i == 2) {
        axis = inv.xform(right) * height * (i == 0 ? .116f : .158f);
      }
      p.shape = Quaternion(Y, normalize(axis));
      p.size = Vector3(p.radius, std::max(2.01f * p.radius, axis.length()), 0);
      if (foot(i)) {
        p.shape = inv * axes;
        p.size = Vector3(.055, .05, .158) * height;
        p.center = inv.xform(-up * .025f - back * .034f) * height;
      }
      if (i == 0) {
        continue;
      }
      Part &a = body[parent[i]];
      p.anchor = a.rot.inverse().xform(p.pos - a.pos);
      p.base = a.rot.inverse() * axes;
      p.child = inv * axes;
      Vector3 maxAngle(.55, .6, .45);
      if (i == 3) {
        maxAngle = Vector3(.65, 1.05, .55);
      }
      if (i == UpperArmL || i == UpperArmR) {
        maxAngle = Vector3(1.8, 1.3, 1.7);
      }
      if (i == ThighL || i == ThighR) {
        maxAngle = Vector3(1.7, .7, .9);
      }
      if (i == HandL || i == HandR) {
        maxAngle = Vector3(.85, 1, .65);
      }
      p.lower = -maxAngle;
      p.upper = maxAngle;
      if (i == CalfL || i == CalfR) {
        p.lower = Vector3(-2.5, 0, 0);
        p.upper = Vector3(.05, 0, 0);
      }
      if (i == ForearmL || i == ForearmR) {
        p.lower = Vector3(-.05, 0, 0);
        p.upper = Vector3(2.45, 0, 0);
      }
    }
  }
  Dictionary skin(const Dictionary &r, const Array &binds, const PackedFloat32Array &data) {
    int64_t n = r["vertices"], width = r["weights"];
    Array joints = r["joints"];
    require(n > 0 && n <= data.size() / 3 && (width == 4 || width == 8) &&
                binds.size() == joints.size() && data.size() == n * (3 + 2 * width),
            "Invalid skin buffers");
    std::vector<std::pair<int, Transform3D>> palette;
    for (int j = 0; j < joints.size(); j++) {
      int k = joints[j];
      require(k >= -1 && k < int(indices.size()), "Invalid skin joint");
      int b = k;
      while (b >= 0 && indices[b] < 0) {
        b = parents[b];
      }
      if (b < 0) {
        palette.emplace_back(-1, Transform3D());
        continue;
      }
      int i = indices[b];
      Part &p = body[i];
      palette.emplace_back(i, Transform3D(Basis(p.rot), p.pos).inverse() * global[k] *
                                  transform(binds[j]));
    }
    const float *raw = data.ptr(), *ids = raw + 3 * n, *weights = ids + n * width;
    for (int64_t j = 0; j < n; j++) {
      auto w = weights + j * width;
      auto index = j * width + std::distance(w, std::max_element(w, w + width));
      int id = std::bit_cast<int>(ids[index]);
      require(id >= 0 && id < joints.size(), "Invalid skin index");
      const auto &[i, t] = palette[id];
      if (i < 0 || weights[index] < .25f) {
        continue;
      }
      Vector3 v = t.xform(Vector3(raw[j * 3], raw[j * 3 + 1], raw[j * 3 + 2]));
      if (v.is_finite() && v.length() < .45f * height) {
        body[i].vertices.push_back(v);
      }
    }
    return dict({{"vertices", n}});
  }
  Dictionary specification() {
    Array parts;
    for (int i = 0; i < 16; i++) {
      parts.append(body[i].spec(i));
    }
    return dict({{"parts", parts},
                 {"mask", cfg.get("collision_filters", UINT32_MAX)},
                 {"layer", int64_t(cfg.get("collision_memberships", 0)) | (1 << 30)},
                 {"self_collision", flag("self_collision", false)},
                 {"friction", param("friction", .9)}});
  }
};
} // namespace puppet
