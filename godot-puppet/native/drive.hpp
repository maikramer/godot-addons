#pragma once
#include "behaviour.hpp"

namespace puppet {
// Implicit PD, evaluated once per physics tick. The inertia tensor maps
// angular acceleration to a world-space torque about the body's mass centre.
inline Vector3 servo(float speed, float damping, Vector3 error, Vector3 relativeVelocity,
                     float dt) {
  float k = speed * speed, d = 2 * speed * damping;
  return (error * k - relativeVelocity * (d + dt * k)) / (1 + dt * (d + dt * k));
}
inline float hill(float velocity) {
  return velocity >= 0 ? std::max(.3f, 1 / (1 + std::max(velocity - 9.8f, 0.f) / 28.f))
                       : 1 + .30f * (-velocity) / (9.8f - velocity);
}
// The rig and sensors persist per actor. Goals and impulses are cleared on
// every step. A large priority wins when two behaviours address one joint.
struct Actor : Controller {
  std::array<Vector3, 16> previous;
  void reach(int first, Vector3 endpoint, Vector3 pole, int rank, float amount) {
    auto &a = goals[first];
    auto &b = goals[first + 1];
    auto &c = goals[first + 2];
    Vector3 upper = body[first].end, lower = body[first + 1].end;
    endpoint = c.position.lerp(endpoint, amount);
    Vector3 middle = two_bone(a.position, endpoint, upper.length(), lower.length(), pole);
    Vector3 d1 = middle - a.position, d2 = endpoint - middle;
    Vector3 hinge = d1.cross(d2);
    if (first >= 10) {
      hinge = -hinge;
    }
    a.aim(align_hinge(a.rotation, upper, body[first + 1].base.xform(X), d1, hinge), rank, amount);
    b.aim(align_hinge(b.rotation, lower, body[first + 1].child.xform(X), d2, hinge), rank, amount);
    b.position = middle;
    c.position = middle + normalize(endpoint - middle) * lower.length();
    c.weight = std::max(c.weight, amount);
  }
  void resolve(const Dictionary &req) {
    bool active = mode == "Active", animated = mode == "Animated";
    float rising = unit(elapsed / riseDuration);
    for (int i = 0; i < 16; i++) {
      Target &t = goals[i];
      Part &p = body[i];
      t.rotation = p.orientation();
      t.position = p.target.origin;
      t.weight = animated ? 0 : 1;
      if (has("relax")) {
        // Lose leg support first. Torso and upper limbs retain tone briefly.
        float window = collapse * (i >= ThighL ? .28f : i <= Chest ? .65f : 1.f);
        float phase = unit((time - relaxStart) / std::max(.001f, window));
        t.stiffness = (1 - phase * phase * (3 - 2 * phase)) * (i >= ThighL ? .18f : .35f);
        t.weight = 1;
        if (i == CalfL || i == CalfR) {
          t.rotation = Quaternion(right, -phase * .7f) * t.rotation;
        }
      } else if (fallen()) {
        t.stiffness = 0;
      } else if (mode == "GettingUp") {
        t.stiffness = unit(rising * 2);
        t.weight = unit((1 - rising) * 3);
      } else if (active) {
        t.stiffness = has("body_balance") || has("stagger_fall") ? .85f : .05f;
      }
    }
    if (has("body_balance") || has("stagger_fall")) {
      Vector3 correction = (capture - centre).limit_length(height * .1f);
      goals[Pelvis].position += correction * .18f;
      goals[Chest].aim(
          Quaternion(up, normalize(up - correction * .55f, up)) * goals[Chest].rotation, 10);
      float phase = unit((time - stepStart) / .54f);
      if (phase < 1) {
        float lift = std::sin(phase * 3.14159265f);
        Vector3 delta = stepOffset * lift + up * (height * .085f * lift);
        reach(swing - 2, goals[swing].position + delta, heading, 18, 1);
        for (int i = 0; i < 4; i++) {
          goals[i].position += stepOffset * (lift * .28f);
        }
      }
    }
    if (has("arms_windmill")) {
      for (int i : {4, 7}) {
        float side = i == 4 ? -1 : 1;
        Vector3 target =
            goals[i].position +
            height * (right * side * .19f +
                      (up * std::cos(9 * time) + heading * (.7f + std::sin(9 * time))) * .16f);
        reach(i, target, -heading + right * side, 12, .75f);
      }
    }
    if (has("physical_getup")) {
      // Crouch first, then extend the legs as the torso is brought upright.
      float squat = unit((.88f - rising) * 1.9f);
      for (int i = 0; i < 10; i++) {
        goals[i].position -= up * .23f * height * squat;
      }
      for (int i : {10, 13}) {
        goals[i].position -= up * .23f * height * squat;
        reach(i, goals[i + 2].position, heading, 30, 1);
      }
      goals[Chest].aim(Quaternion(right, (faceUp ? -.55f : .55f) * squat) * goals[Chest].rotation,
                       30);
    }
    if (has("body_writhe")) {
      for (int i : {1, 2, 4, 7, 10, 13}) {
        goals[i].aim(Quaternion(up, .42f * std::sin(5 * time + i)) * body[i].rot, 15);
        goals[i].stiffness = .012f;
      }
    }
    if (has("catch_fall") && req.get("landing", Variant()).get_type() == Variant::ARRAY) {
      Array probe = req["landing"];
      require(probe.size() == 3, "Invalid landing probe");
      for (int i : {4, 7}) {
        Vector3 target = vec(probe[0]) + right * (i == 4 ? -.16f : .16f) * height;
        goals[i].position = body[i].pos;
        reach(i, target, -heading, 40, 1);
        goals[i].stiffness = goals[i + 1].stiffness = .13f;
      }
    }
    if (has("wall_brace") && !braceNormal.is_zero_approx()) {
      for (int i : {4, 7}) {
        Vector3 target =
            bracePoint + right * (i == 4 ? -.12f : .12f) * height + braceNormal * .045f;
        reach(i, target, -heading + right * (i == 4 ? -1 : 1), 40, 1);
      }
    }
    if (has("guard_recoil") || has("hit_reaction") || has("bump_reaction")) {
      float age = time - hitStart;
      float f = unit((age - param("reaction_delay", .065f)) / .07f) * std::exp(-age * 4);
      Vector3 axis = normalize(up.cross(hitDirection), right);
      if (kind == 1) {
        axis = normalize(axis + up * .85f);
      }
      float amplitude = (.45f + severity) * (kind == 2 ? .55f : kind == 3 ? 1.35f : 1.f);
      for (int i = 0; i < 16; i++) {
        if (i != hitPart && (limb(i) != limb(hitPart) || limb(i) == 0)) {
          continue;
        }
        float strength = i == hitPart ? 1 : .65f;
        goals[i].aim(Quaternion(axis, amplitude * f * strength) * goals[i].rotation, 25, strength);
        goals[i].stiffness *= .4f;
      }
      if (has("guard_recoil")) {
        reach(hitPart < 7 ? 4 : 7, body[Head].pos + heading * .21f, -up, 28, .7f);
      }
    }
    if (has("reach_for_wound") && wound >= 0) {
      int arm = limb(wound) == 1 ? 7 : 4;
      reach(arm, body[wound].pos + body[wound].rot.xform(woundPoint), -up, 27, .85f);
    }
    if (gazeEnd > time && !fallen()) {
      Vector3 facing = (goals[Head].rotation * body[Head].child).xform(-Z);
      Vector3 look = normalize(gaze - body[Head].pos, facing);
      Quaternion q(facing, look);
      goals[Head].aim(Quaternion().slerp(q, std::min(1.f, 1.1f / std::max(.1f, q.get_angle()))) *
                          goals[Head].rotation,
                      16, .8f);
    }
    if (has("policy")) {
      Array residual = policy["residual"], stiffness = policy["stiffness"];
      int rank = policy["priority"];
      for (int i = 1; i < 16; i++) {
        Target &t = goals[i];
        if (rank < t.priority) {
          continue;
        }
        Quaternion local = body[parent[i]].orientation().inverse() * body[i].orientation();
        t.aim(goals[parent[i]].rotation * axis_angle(vec(residual[i])) * local, rank);
        t.stiffness = std::clamp(float(stiffness[limb(i)]), 0.f, 10.f);
      }
    }
  }
  float inertia_at(int i) const {
    // The planted side moves the rest of the body. Otherwise the load is
    // the hanging subtree. Use the parallel-axis theorem about the joint.
    bool planted = i >= 10 && body[i < ThighR ? FootL : FootR].contacts &&
                   !(limb(swing) == limb(i) && time - stepStart < .54f);
    float load = 0;
    for (int j = 0; j < 16; j++) {
      int k = j;
      while (k >= 0 && k != i) {
        k = parent[k];
      }
      if ((k == i) == planted) {
        continue;
      }
      const auto &p = body[j];
      load += (p.inertia[0][0] + p.inertia[1][1] + p.inertia[2][2] +
               2 * p.mass * p.com().distance_squared_to(body[i].pos)) /
              3;
    }
    return std::max(.00001f, load);
  }
  Array motor(int i, Quaternion local, float stiffness, float ratio) {
    constexpr float spring[] = {0,    1.2f,  1.2f, .12f, .1f,  .06f, .015f, .1f,
                                .06f, .015f, 1.4f, 1.4f, 1.1f, 1.4f, 1.4f,  1.1f};
    constexpr float limit[] = {0,   .5,  .5,  .06, .12, .08, .02, .12,
                               .08, .02, .55, .55, .35, .55, .55, .35};
    constexpr float twist[] = {1, .72, .72, .75, .68, 1, .65, .68, 1, .65, 1, 1, 1, 1, 1, 1};
    auto &p = body[i];
    auto &a = body[parent[i]];
    auto &pool = pools[limb(i)];
    Vector3 error = rotation_error(a.rot * local, p.rot);
    Vector3 spin = p.spin - a.spin;
    float scale = mass * height * std::max(1.f, gravity.length());
    float k = spring[i] * scale * stiffness;
    float damping = 2 * ratio * std::sqrt(k * inertia_at(i));
    float passive = param("passive_joint_damping", .22f) * (.15f + .85f * (1 - unit(stiffness)));
    float capacity = limit[i] * scale * param("strength", 1);
    float ceiling = capacity * pool.scale() * hill(spin.dot(error.normalized())) *
                    std::clamp(stiffness, .2f, 1.f);
    if (body[i].weight > 0 && !fallen() && capacity > 1e-5f) {
      pool.demand =
          std::max(pool.demand, unit((error * k - spin * damping).length() * 6 / capacity));
    }
    return Array::make(arr(local), k, damping + passive, ceiling, twist[i], passive);
  }
  Dictionary step(const Dictionary &req, Vector3 gravityDefault, const PackedFloat32Array &data) {
    sample(req, gravityDefault, data);
    advance(req);
    bool detailWanted = req.get("detail", false), observeWanted = req.get("observe", false);
    Dictionary out;
    if (ticks == 1) {
      out["rig"] = specification();
    }
    if (observeWanted) {
      out["obs"] = observe();
    }
    resolve(req);
    Array weights, actuation, plants, drive, pins, activation, forces, motors, guards;
    float ratio = param("damping_ratio", 1), frequency = param("pin_frequency", 6) * 6.2831853f;
    float strengthScale = param("strength", 1), assist = param("balance_assist", 0);
    float blend = dt / std::max(.001f, param("blend_time", .25f));
    bool animated = mode == "Animated", active = mode == "Active", rising = mode == "GettingUp";
    float alpha = 1 - std::exp(-dt / std::max(.0001f, param("muscle_activation_time", .045f)));
    float breath = 0;
    bool idle = animated && actions.empty() && gazeEnd <= time;
    Vector3 force[16], torque[16], sumForce;
    for (int i = 0; i < 16; i++) {
      Part &p = body[i];
      Target &t = goals[i];
      int l = limb(i);
      p.weight += std::clamp(t.weight - p.weight, -blend, blend);
      idle &= p.weight <= 0;
      weights.append(p.weight);
      float strength =
          strengthScale * t.stiffness * (1 - .35f * guarding[l]) * (1 - .15f * fatigue);
      p.activation += (strength - p.activation) * (fallen() || ticks == 1 ? 1 : alpha);
      float pin = animated && !has("relax") ? 1.f - .84f * p.weight : 0.f;
      if (active) {
        pin = unit(assist);
      }
      if (rising) {
        pin = std::max(.03f, unit(elapsed / riseDuration * 1.45f));
      }
      Vector3 target = t.position + t.rotation.xform(p.center);
      Vector3 vel = ticks == 1 ? Vector3() : ((p.goal() - previous[i]) / dt).limit_length(8.f);
      previous[i] = p.goal();
      if (pin > 0) {
        float omega = frequency * std::sqrt(pin);
        Vector3 acc = servo(omega, 1, target - p.com(), p.velocity - vel, dt) - gravity * pin;
        force[i] += acc.limit_length(90) * p.mass;
        torque[i] += p.inertia.xform(servo(omega, 1, rotation_error(t.rotation, p.rot), p.spin, dt))
                         .limit_length(p.mass * 15);
      }
      if (active && (has("body_balance") || has("stagger_fall"))) {
        // Apply an internal restoring force through the stance contacts below.
        bool lifting = i == swing && time - stepStart < .54f;
        Vector3 acc = servo(lifting ? 32.f : 14.f, .9f, target - p.com(), p.velocity, dt);
        force[i] += acc.limit_length(lifting ? 90.f : 32.f) * p.mass;
        if (i < 3) {
          torque[i] += servo(6, 1, rotation_error(t.rotation, p.rot), p.spin, dt) *
                       param("upright_assist", .15f) * p.mass;
        }
      }
      if (fallen() &&
          (body[Pelvis].contacts || body[LowerSpine].contacts || body[Chest].contacts)) {
        force[i] -= (p.velocity.slide(normal) * 12)
                        .limit_length(param("friction", .9f) * gravity.length()) *
                    p.mass;
        torque[i] -= p.inertia.xform(p.spin) * 8;
      }
      sumForce += force[i];
      Quaternion local =
          i ? (goals[parent[i]].rotation.inverse() * t.rotation).normalized() : t.rotation;
      if (observeWanted) {
        drive.append(Array::make(local.x, local.y, local.z, local.w, t.stiffness));
      }
      if (detailWanted) {
        pins.append(pin);
        activation.append(p.activation);
      }
      if (foot(i)) {
        float plant = fallen() ? 0 : p.activation;
        plants.append(Array::make(arr(t.rotation), 350 * plant, 28 * plant, 95 * plant, 1.f, 0.f));
      }
    }
    if (active) {
      float correction = 1 - unit(assist);
      for (int i = 0; i < 16; i++) {
        float w = feet ? (i == 12 ? load[0] : i == 15 ? load[1] : 0) : body[i].mass / mass;
        if (feet == 2 && time - stepStart < .45f) {
          w = i == FootL + FootR - swing ? 1 : 0;
        }
        force[i] -= sumForce * (w * correction);
      }
    }
    if (rising && has("physical_getup") && freeFall > 0) {
      for (int i = 0; i < 16; i++) {
        force[i] -= up * (std::max(sumForce.dot(up), 0.f) * body[i].mass / mass);
      }
    }
    for (int i = 0; i < 16; i++) {
      auto &t = goals[i];
      auto &p = body[i];
      Variant driveMotor;
      if (i) {
        driveMotor = motor(i, (goals[parent[i]].rotation.inverse() * t.rotation).normalized(),
                           p.activation, ratio);
      }
      actuation.append(
          Array::make(arr(force[i]), arr(torque[i]), arr(t.impulse), arr(t.angular), driveMotor));
      if (detailWanted && force[i].length_squared() > .01f) {
        forces.append(Array::make(arr(p.com()), arr(force[i])));
      }
    }
    for (auto &pool : pools) {
      pool.step(dt);
      breath += pool.fatigued * .2f;
      motors.append(Array::make(pool.active, pool.fatigued, pool.scale()));
    }
    for (float x : guarding) {
      guards.append(x);
    }
    Array behaviours;
    for (auto &[name, end] : actions) {
      behaviours.append(name);
    }
    out.merge(
        dict({{"mode", mode},
              {"time", time},
              {"ticks", ticks},
              {"time_in_mode", elapsed},
              {"face_up", faceUp},
              {"behaviours", behaviours},
              {"idle", idle},
              {"height", height},
              {"mass", mass},
              {"com", arr(com)},
              {"velocity", arr(velocity)},
              {"pelvis_height", pelvisHeight},
              {"feet_down", feet},
              {"ground", ground},
              {"stance", feet == 2     ? "Double"
                         : feet == 0   ? "Flight"
                         : load[0] > 0 ? "Left"
                                       : "Right"},
              {"capture_margin", std::isfinite(margin) ? Variant(margin) : Variant()},
              {"trauma", trauma},
              {"fatigue", fatigue},
              {"breathing_effort", fatigue + (1 - fatigue) * breath},
              {"combo", combo},
              {"guarding", guards},
              {"motor", motors},
              {"gaze", gazeEnd > time ? Variant(arr(gaze)) : Variant()},
              {"wound", wound >= 0 ? Variant(Array::make(wound, arr(woundPoint), woundSeverity))
                                   : Variant()},
              {"root", frame(root)},
              {"events", events},
              {"weights", weights},
              {"pose", pose()},
              {"fallen", fallen()},
              {"actuation", actuation},
              {"plants", plants}}));
    if (detailWanted) {
      out["detail"] = detail(req, forces, pins, activation);
    }
    if (observeWanted) {
      out["drive"] = drive;
    }
    return out;
  }
  Array pose() {
    // Rebuild parent space as we go, including unmodified helper bones.
    Array result;
    result.resize(16);
    for (int b : order) {
      Transform3D base = parents[b] < 0 ? root : global[parents[b]];
      Transform3D t = local[b];
      int i = indices[b];
      if (i >= 0) {
        Part &p = body[i];
        if (p.weight > 0) {
          Vector3 scale = t.basis.get_scale();
          Quaternion q = (base.basis.get_rotation_quaternion().inverse() * p.rot).normalized();
          t.basis = Basis(t.basis.get_rotation_quaternion().slerp(q, p.weight)).scaled_local(scale);
          t.origin = t.origin.lerp(base.affine_inverse().xform(p.pos), p.weight);
        }
        result[i] = Array::make(b, frame(t));
      }
      global[b] = base * t;
    }
    return result;
  }
};
} // namespace puppet
