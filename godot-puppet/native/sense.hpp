#pragma once
#include "rig.hpp"

namespace puppet {
inline Vector3 packed_vec(const float *p) {
  Vector3 v(p[0], p[1], p[2]);
  require(v.is_finite(), "Invalid physics vector");
  return v;
}
inline int read_body(Part &p, const PackedFloat32Array &data, int offset) {
  require(offset >= 0 && offset <= data.size() - 23, "Missing body state");
  auto f = data.ptr() + offset;
  p.pos = packed_vec(f);
  Quaternion q(f[3], f[4], f[5], f[6]);
  require(q.is_finite() && q.length_squared() > 1e-9f, "Invalid body rotation");
  p.rot = q.normalized();
  p.velocity = packed_vec(f + 7);
  p.spin = packed_vec(f + 10);
  for (int j = 0; j < 3; j++) {
    p.inertia.set_column(j, packed_vec(f + 13 + 3 * j));
  }
  require(f[22] >= 0 && f[22] <= 12 && std::floor(f[22]) == f[22], "Invalid contact count");
  p.contacts = int(f[22]);
  offset += 23;
  f += 23;
  require(offset <= data.size() - 8 * p.contacts, "Missing contacts");
  p.load = p.speed = 0;
  p.normal = p.point = Vector3();
  float peak = -1;
  for (int j = 0; j < p.contacts; j++, f += 8) {
    require(std::isfinite(f[6]) && std::isfinite(f[7]), "Invalid contact");
    Vector3 point = packed_vec(f), normal = packed_vec(f + 3);
    if (f[6] > peak) {
      p.point = point;
      p.normal = normal;
      peak = f[6];
    }
    p.load += std::max(f[6], 0.f);
    p.speed = std::max(p.speed, f[7]);
  }
  return offset + 8 * p.contacts;
}

// The support hull is projected onto the plane perpendicular to local gravity.
inline std::vector<Vector2> convex_hull(std::vector<Vector2> points) {
  if (points.size() < 3) {
    return points;
  }
  std::sort(points.begin(), points.end());
  std::vector<Vector2> result;
  for (int pass = 0; pass < 2; pass++) {
    size_t base = result.size();
    for (auto p : points) {
      while (result.size() >= base + 2) {
        auto a = result[result.size() - 2], b = result.back();
        if ((b - a).cross(p - a) > 0) {
          break;
        }
        result.pop_back();
      }
      result.push_back(p);
    }
    result.pop_back();
    std::reverse(points.begin(), points.end());
  }
  return result;
}
inline float signed_distance(const std::vector<Vector2> &hull, Vector2 p) {
  float dist = INFINITY;
  bool inside = hull.size() >= 3;
  for (size_t i = 0; i < hull.size(); i++) {
    Vector2 a = hull[i], d = hull[(i + 1) % hull.size()] - a;
    if (d.cross(p - a) < 0) {
      inside = false;
    }
    Vector2 nearest = a + d * unit((p - a).dot(d) / std::max(1e-10f, d.length_squared()));
    dist = std::min(dist, p.distance_to(nearest));
  }
  return inside ? -dist : dist;
}
inline Vector3 capture_offset(Vector3 velocity, float height, float gravity) {
  float g = std::max(gravity, .001f);
  return velocity * std::sqrt(std::max(height, .05f) / g + velocity.length_squared() / (4 * g * g));
}
inline Vector3 limit_tilt(Vector3 normal, Vector3 up, float angle) {
  Vector3 direction = normalize(normal, up), axis = up.cross(direction);
  if (direction.angle_to(up) <= angle) {
    return direction;
  }
  return axis.is_zero_approx() ? up : Quaternion(axis.normalized(), angle).xform(up);
}
struct Sense : Rig {
  float dt = 0, time = 0, ground = 0, tilt = 0, freeFall = 0, margin = 0, radius = 0,
        pelvisHeight = 0, clearance = 0;
  int ticks = 0, feet = 0;
  bool faceUp = false;
  float load[2] = {};
  float impactCooldown[16] = {};
  Vector3 gravity, up, normal, heading, right, com, velocity, accel, headAccel, headVel, momentum,
      cop, capture, centre;
  std::vector<Vector2> support;
  Array events;
  Vector2 flat(Vector3 v) const { return {v.dot(right), -v.dot(heading)}; }
  Vector3 lift(Vector2 v) const { return right * v.x - heading * v.y + up * (ground + .01f); }
  Vector3 plane(Vector3 v) const { return lift(flat(v)); }
  void sample(const Dictionary &req, Vector3 gravityDefault, const PackedFloat32Array &data) {
    events = Array();
    time += dt;
    gravity = req.has("gravity") ? vec(req["gravity"]) : gravityDefault;
    up = normalize(-gravity);
    Vector3 before = velocity;
    velocity = com = momentum = Vector3();
    int offset = req.get("body_offset", -1);
    require(ticks == 0 || offset >= 0, "Missing native physics sample");
    bool any = false;
    for (int i = 0; i < 16; i++) {
      auto &p = body[i];
      if (offset >= 0) {
        offset = read_body(p, data, offset);
      } else {
        // Mount from the previous animation sample. Reject teleport velocities.
        Vector3 v = (p.goal() - p.com()) / dt;
        if (v.length() < 12) {
          p.velocity = v;
        }
        p.spin = (rotation_error(p.orientation(), p.rot) / dt).limit_length(20);
        p.pos = p.target.origin;
        p.rot = p.orientation();
      }
      com += p.com() * p.mass;
      velocity += p.velocity * p.mass;
      any |= p.contacts > 0;
      impactCooldown[i] -= dt;
      if (p.contacts && p.load > param("impact_event_threshold", 10) && impactCooldown[i] <= 0) {
        events.append(Array::make("body_impact", i, arr(p.point), arr(p.normal), p.load, p.speed));
        impactCooldown[i] = .12f;
      }
    }
    velocity /= mass;
    com /= mass;
    if (ticks) {
      accel = (velocity - before) / dt;
      headAccel = (body[Head].velocity - headVel) / dt;
    }
    headVel = body[Head].velocity;
    for (auto &p : body) {
      momentum += p.inertia.xform(p.spin) + (p.com() - com).cross(p.velocity * p.mass);
    }
    normal = up;
    ground = root.origin.dot(up);
    if (req.get("ground", Variant()).get_type() == Variant::ARRAY) {
      Array probe = req["ground"];
      require(probe.size() == 3, "Invalid ground probe");
      ground = vec(probe[0]).dot(up);
      normal = limit_tilt(vec(probe[1]), up, .65f);
    }
    Vector3 torso = normalize(body[Chest].pos - body[Pelvis].pos, up);
    tilt = torso.angle_to(up);
    faceUp = (body[Chest].rot * body[Chest].child).xform(-Z).dot(up) > 0;
    heading = normalize((body[Pelvis].rot * body[LowerSpine].base).xform(-Z).slide(up),
                        up.get_any_perpendicular());
    right = heading.cross(up);
    pelvisHeight = body[Pelvis].pos.dot(up) - ground;
    clearance = INFINITY;
    feet = 0;
    std::vector<Vector2> corners;
    cop = Vector3();
    float total = 0;
    for (int i : {12, 15}) {
      auto &p = body[i];
      Vector3 localUp = (p.rot * p.shape).inverse().xform(up);
      clearance = std::min(
          clearance, std::max(0.f, p.com().dot(up) - .5f * localUp.abs().dot(p.size) - ground));
      if (!p.contacts) {
        continue;
      }
      ++feet;
      total += p.load;
      cop += p.point * p.load;
      for (float x : {-.5f, .5f}) {
        for (float z : {-.5f, .5f}) {
          corners.push_back(flat(p.com() + (p.rot * p.shape).xform(Vector3(x, -.5, z) * p.size)));
        }
      }
    }
    if (feet == 2) {
      float prev = load[0] + load[1] > 0 ? load[0] : .5f;
      load[0] = total > 1e-4f ? std::lerp(prev, body[FootL].load / total, 1 - std::exp(-dt / .065f))
                              : prev;
      load[1] = 1 - load[0];
    } else {
      load[0] = body[FootL].contacts ? 1 : 0;
      load[1] = body[FootR].contacts ? 1 : 0;
    }
    freeFall = any ? 0 : freeFall + dt;
    support = convex_hull(std::move(corners));
    centre = Vector3();
    for (auto point : support) {
      centre += lift(point);
    }
    centre = support.empty() ? plane((body[FootL].pos + body[FootR].pos) * .5f)
                             : centre / float(support.size());
    cop = total > 0 ? plane(cop / total) : centre;
    float h = std::max(com.dot(up) - ground, .05f), g = std::max(gravity.length(), .001f);
    Vector3 v = velocity.slide(up);
    capture = plane(com + capture_offset(v, h, g));
    margin = signed_distance(support, flat(capture));
    radius = std::min(.25f * height * (1 - std::exp(-std::sqrt(g / h) * .22f)), .09f * height);
    ++ticks;
  }
  Array observe() const {
    // Policy input: 16 * 15 body channels, 16 contacts, 7 balance features,
    // plus the first two columns of each of 15 local target rotations.
    Array values;
    auto add = [&](Vector3 v) {
      values.append(v.x);
      values.append(v.y);
      values.append(v.z);
    };
    Basis yaw;
    yaw.set_column(0, right);
    yaw.set_column(1, up);
    yaw.set_column(2, -heading);
    auto rot = [&](Basis b) {
      add(b.get_column(0));
      add(b.get_column(1));
    };
    for (auto &p : body) {
      add(yaw.xform_inv(p.pos - com));
      rot(yaw.transposed() * Basis(p.rot));
      add(yaw.xform_inv(p.velocity));
      add(yaw.xform_inv(p.spin));
    }
    for (auto &p : body) {
      values.append(p.contacts ? 1.f : 0.f);
    }
    values.append(com.dot(up) - ground);
    add(yaw.xform_inv(velocity));
    auto delta = flat(capture - centre);
    values.append(delta.x);
    values.append(delta.y);
    values.append(std::min(1.f, margin));
    for (int i = 1; i < 16; i++) {
      rot(Basis(body[parent[i]].orientation().inverse() * body[i].orientation()));
    }
    return values;
  }
  Dictionary detail(const Dictionary &req, const Array &forces, const Array &pins,
                    const Array &activation) const {
    Array hull, parts;
    for (auto v : support) {
      hull.append(arr(lift(v)));
    }
    for (auto &p : body) {
      parts.append(dict({{"origin", arr(p.pos)},
                         {"end", arr(p.pos + p.rot.xform(p.end))},
                         {"radius", p.radius},
                         {"rotation", arr(p.rot)},
                         {"velocity", arr(p.velocity)},
                         {"spin", arr(p.spin)},
                         {"mass", p.mass},
                         {"contact", p.contacts > 0},
                         {"point", arr(p.point)},
                         {"normal", arr(p.normal)},
                         {"impulse", p.load},
                         {"speed", p.speed}}));
    }
    return dict({{"pins", pins},
                 {"activation", activation},
                 {"normal", arr(normal)},
                 {"up", arr(up)},
                 {"support", hull},
                 {"cop", arr(cop)},
                 {"capture", arr(capture)},
                 {"radius", radius},
                 {"momentum", arr(momentum)},
                 {"wall", req.get("wall", Variant())},
                 {"ahead", req.get("ahead", Variant())},
                 {"landing", req.get("landing", Variant())},
                 {"foot_load", Array::make(load[0], load[1])},
                 {"clearance", clearance},
                 {"heading", arr(heading)},
                 {"acceleration", arr(accel)},
                 {"head_acceleration", arr(headAccel)},
                 {"trunk_tilt", tilt},
                 {"free_fall", freeFall},
                 {"impact_time", req.get("impact_time", 0.f)},
                 {"forces", forces},
                 {"parts", parts}});
  }
};
} // namespace puppet
