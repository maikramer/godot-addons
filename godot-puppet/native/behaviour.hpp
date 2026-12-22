#pragma once
#include "sense.hpp"
namespace puppet {
struct MotorPool {
  float active = 0, fatigued = 0, demand = 0;
  float scale() const { return 1 - .18f * unit((fatigued - .36f) / .64f); }
  void step(float dt) {
    float rest = 1 - unit(demand / .2f);
    fatigued *= std::exp(-dt * (.12f + 1.08f * rest));
    float goal = std::min(demand, 1 - fatigued);
    active += (goal - active) * (1 - std::exp(-dt / (goal > active ? .03f : .09f)));
    float spent = active * (1 - std::exp(-dt * .55f));
    active -= spent;
    fatigued += spent;
    demand = 0;
  }
};
struct Target {
  Vector3 position, impulse, angular;
  Quaternion rotation;
  float weight = 0, stiffness = 1;
  int priority = 0;
  void aim(Quaternion q, int rank, float amount = 1) {
    if (rank >= priority) {
      rotation = q.normalized();
      priority = rank;
      weight = std::max(weight, amount);
    }
  }
};
inline Vector3 two_bone(Vector3 root, Vector3 target, float a, float b, Vector3 pole) {
  Vector3 dir = normalize(target - root, -Y);
  float d = std::max(std::abs(a - b) + .0001f, std::min(root.distance_to(target), a + b - .0001f));
  float x = std::clamp((a * a + d * d - b * b) / (2 * d), -a, a);
  return root + dir * x +
         normalize(pole.slide(dir), dir.get_any_perpendicular()) *
             std::sqrt(std::max(0.f, a * a - x * x));
}
// Match the bend plane as well as the primary axis, avoiding a spurious
// twist on the elbow or knee when the target crosses the torso.
inline Quaternion align_hinge(Quaternion reference, Vector3 localAxis, Vector3 localHinge,
                              Vector3 direction, Vector3 worldHinge) {
  Vector3 from = normalize(reference.xform(localAxis));
  Vector3 to = normalize(direction, from);
  Quaternion swing = Quaternion(from, to) * reference;
  Vector3 axis = swing.xform(localHinge).slide(to);
  Vector3 hinge = worldHinge.slide(to);
  if (axis.is_zero_approx() || hinge.is_zero_approx()) {
    return swing;
  }
  return (Quaternion(to, axis.signed_angle_to(hinge, to)) * swing).normalized();
}
struct Controller : Sense {
  std::array<Target, 16> goals;
  std::array<MotorPool, 5> pools;
  std::array<float, 5> guarding = {};
  std::map<String, float> actions;
  String mode = "Animated";
  float elapsed = 0, still = 0, trauma = 0, fatigue = 0, hitTime = -10, gazeEnd = 0,
        stepStart = -10, collapse = 0, riseDuration = 1;
  int combo = 0, wound = -1, hitPart = 0, kind = 0, swing = FootL, steps = 0;
  float severity = 0, woundSeverity = 0, hitStart = 0;
  Vector3 woundPoint, gaze, stepOffset, hitDirection, bracePoint, braceNormal;
  float relaxStart = 0;
  Dictionary policy;
  bool fallen() const { return mode == "Falling" || mode == "Dead" || mode == "Down"; }
  bool has(const char *name) const { return actions.contains(name); }
  void start(const String &name, float duration = INFINITY) { actions[name] = time + duration; }
  void enter(const String &next) {
    if (mode == next) {
      return;
    }
    events.append(Array::make("mode_changed", mode, next));
    mode = next;
    elapsed = still = 0;
    if (next == "Active") {
      steps = 0;
      if (flag("auto_balance")) {
        start("body_balance");
      }
    } else if (next == "Falling") {
      actions.clear();
      start("catch_fall");
      stepStart = -10;
    } else if (next == "Down") {
      actions.clear();
      if (flag("writhe_when_down", false)) {
        start("body_writhe");
      }
    } else if (next == "Dead") {
      actions.clear();
      collapse = param("dying_collapse_time", .30);
      relaxStart = time;
      start("relax");
      stepStart = -10;
    } else if (next == "Animated") {
      for (auto name :
           {"body_balance", "stagger_fall", "physical_getup", "arms_windmill", "wall_brace"}) {
        actions.erase(name);
      }
    }
  }
  void align_root() {
    Vector3 shift = body[Pelvis].pos - body[Pelvis].target.origin;
    shift = shift.slide(up) + up * (ground - root.origin.dot(up));
    root.origin += shift;
    for (auto &p : body) {
      p.target.origin += shift;
    }
    events.append(Array::make("root_moved"));
  }
  void rise(float duration) {
    actions.clear();
    enter("GettingUp");
    riseDuration = std::max(duration, .05f);
    if (flag("move_root_on_getup")) {
      align_root();
    }
    if (flag("physical_getup")) {
      start("physical_getup", riseDuration);
    }
    events.append(Array::make("getting_up", faceUp));
  }
  void place_step(Vector3 offset) {
    if (steps >= param("max_steps", 4)) {
      return;
    }
    swing = offset.dot(right) > 0 ? FootR : FootL;
    if (steps % 2) {
      swing = FootL + FootR - swing;
    }
    stepOffset = offset.slide(up).limit_length(.24f * height);
    stepStart = time;
    steps++;
    events.append(Array::make("step_taken", swing == FootR ? 1 : 0,
                              arr(plane(body[swing].pos + stepOffset))));
  }
  void stagger(Vector3 impulse) {
    if (fallen()) {
      return;
    }
    enter("Active");
    start("stagger_fall", .65f);
    Vector3 v = impulse.slide(up) / mass;
    float g = std::max(.1f, gravity.length());
    Vector3 reach = capture_offset(v, com.dot(up) - ground, g);
    if (reach.length() > height * .09f) {
      start("arms_windmill", .72f);
      if (reach.length() > height * .34f || steps >= param("max_steps", 4)) {
        enter("Falling");
        return;
      }
      place_step(reach);
    }
  }
  void strike(int part, Vector3 impulse, Vector3 point) {
    auto &p = body[part];
    Vector3 capped = impulse.limit_length(std::max(.25f, p.mass) * 18);
    // Small extremities transfer excess momentum into the torso.
    if (part != Chest && part != Pelvis) {
      auto remainder = (impulse - capped).limit_length((body[Chest].mass + body[Pelvis].mass) * 14);
      goals[Chest].impulse += remainder * .5f;
      goals[Pelvis].impulse += remainder * .5f;
    }
    goals[part].impulse += capped;
    goals[part].angular += (point - p.com()).cross(capped).limit_length(p.mass * height * .12f);
  }
  int nearest(Vector3 world, int hint) const {
    int best = hint;
    float score = INFINITY;
    for (int i = 0; i < 16; i++) {
      auto &p = body[i];
      Vector3 v = p.rot.inverse().xform(world - p.pos);
      float t = unit(v.dot(p.end) / std::max(p.end.length_squared(), 1e-9f));
      float distance = (v - p.end * t).length() - p.radius;
      // Prefer the bone origin for shared endpoints such as wrist and elbow.
      distance += .10f * v.length() - (i == hint ? .01f : 0.f);
      if (distance < score) {
        best = i;
        score = distance;
      }
    }
    return best;
  }
  void record_hit(int i, Vector3 point) {
    combo = time - hitTime <= 1.6f ? combo + 1 : 1;
    hitTime = time;
    trauma = unit(trauma + severity * .48f * (1 + .18f * std::min(combo - 1, 4)));
    fatigue = unit(fatigue + .18f * severity);
    if (severity < .18f) {
      return;
    }
    wound = i;
    woundSeverity = severity;
    woundPoint = body[i].rot.inverse().xform(point - body[i].pos);
    if (i != 0 && i != 3) {
      guarding[limb(i)] += (1 - guarding[limb(i)]) * severity;
    }
  }
  void command(const Dictionary &c) {
    String op = c["op"];
    int i = c.get("part", 2), side = c.get("side", 0), k = c.get("kind", 0);
    require(i >= 0 && i < 16 && side >= 0 && side < 2 && k >= 0 && k < 4,
            "Invalid part, side or hit kind");
    Vector3 v = c.has("impulse") ? vec(c["impulse"]) : Vector3();
    bool hasPoint = c.get("point", Variant()).get_type() != Variant::NIL;
    Vector3 point = hasPoint ? vec(c["point"]) : body[i].com();
    float duration = c.get("duration", 1.f);
    if (op == "look" && !std::isfinite(duration)) {
      return;
    }
    require(std::isfinite(duration), "Invalid duration");
    if (op == "activate") {
      if (mode == "Animated") {
        enter("Active");
      }
    } else if (op == "kill") {
      enter("Dead");
    } else if (op == "revive" || op == "get_up") {
      if (op == "revive") {
        trauma = fatigue = 0;
        wound = -1;
        combo = 0;
        guarding.fill(0);
      }
      if (mode == "Dead" || mode == "Down") {
        rise(param("getup_duration", 1.2f));
      }
    } else if (op == "fall") {
      if (!fallen()) {
        enter("Falling");
        goals[Chest].impulse += heading * mass * .11f;
      }
    } else if (op == "push") {
      v = v.limit_length(mass * 14);
      for (int j : {Pelvis, LowerSpine, Chest}) {
        strike(j, v / 3, body[j].com());
      }
      if (mode != "GettingUp" ||
          (!flag("partial_only", false) && v.length() >= param("partial_hit_impulse", 25))) {
        stagger(v);
      }
    } else if (op == "trip") {
      int calf = side ? CalfR : CalfL;
      Vector3 direction = normalize(v.slide(up), heading);
      float magnitude = std::clamp(v.length(), 24.f, std::max(24.f, mass * 14));
      strike(calf, -direction * (.40f * magnitude), body[calf].com());
      strike(Chest, direction * (.85f * magnitude), body[Chest].com());
      if (!fallen()) {
        enter("Active");
        hitStart = time;
        hitPart = calf;
        kind = 0;
        hitDirection = direction;
        severity = std::clamp(magnitude / (mass * 1.1f), .45f, 1.f);
        start("hit_reaction", .65f);
        start("arms_windmill", .72f);
        events.append(Array::make("tripped", side));
      }
    } else if (op == "look") {
      if (duration > 0) {
        gaze = point;
        gazeEnd = time + duration;
      }
    } else if (op == "guard" || op == "bump" || op == "hit" || op == "contact" || op == "impulse") {
      if (op == "contact") {
        i = nearest(point, i);
      }
      if (op == "guard") {
        i = side ? 8 : 5;
      }
      bool bump = op == "bump", guard = op == "guard";
      strike(i, v, (guard || bump) ? body[i].com() : point);
      hitStart = time;
      hitPart = i;
      kind = k;
      hitDirection = normalize(v, heading);
      severity = unit(v.length() / (mass * .9f));
      if (guard) {
        start("guard_recoil", .39f);
        return;
      }
      if (bump && hasPoint && gazeEnd <= time) {
        gaze = point;
        gazeEnd = time + .55f;
      }
      if (!bump) {
        record_hit(i, point);
      }
      if (!flag("react_to_hits") || fallen()) {
        return;
      }
      start(bump ? "bump_reaction" : "hit_reaction", .45f + severity * .55f);
      bool escalate = !flag("partial_only", false) &&
                      (op != "contact" || bool(c.get("can_stagger", false))) &&
                      (v.length() >= param("partial_hit_impulse", 25) || trauma >= .65f ||
                       (i >= 10 && severity >= .32f));
      if (escalate) {
        stagger(v);
      }
      if (!bump && flag("reach_for_wound") && severity >= .24f && i > 0 && i < 10 &&
          (op != "contact" || escalate)) {
        start("reach_for_wound", 1.1f);
      }
    } else if (op == "action") {
      Array residual = c["residual"], stiffness = c["stiffness"];
      require(residual.size() == 16 && stiffness.size() == 5, "Invalid policy dimensions");
      for (int j = 0; j < 16; j++) {
        (void)vec(residual[j]);
      }
      for (int j = 0; j < 5; j++) {
        require(std::isfinite(float(stiffness[j])), "Invalid policy stiffness");
      }
      policy = c.duplicate(true);
      start("policy");
    } else if (op == "start" || op == "stop") {
      String name = c["name"];
      bool valid = false;
      for (auto s : {"body_balance", "stagger_fall", "hit_reaction", "bump_reaction", "wall_brace",
                     "reach_for_wound", "arms_windmill", "catch_fall", "physical_getup",
                     "body_writhe", "relax", "policy", "guard_recoil"}) {
        valid |= name == s;
      }
      require(valid, "Unknown behaviour");
      if (op == "stop") {
        actions.erase(name);
        return;
      }
      require(name != "policy" && name != "guard_recoil", "Use action or guard");
      if (name == "physical_getup") {
        faceUp = c.get("face_up", false);
        rise(duration);
      } else if (name == "stagger_fall") {
        stagger(v);
      } else if (name == "relax") {
        start("relax");
        relaxStart = time;
        collapse = duration;
      } else {
        if (name == "reach_for_wound") {
          wound = i;
          woundPoint = point;
          woundSeverity = unit(float(c["severity"]));
          hitTime = time;
        }
        if (name == "hit_reaction" || name == "bump_reaction") {
          hitPart = i;
          hitStart = time;
          kind = k;
          hitDirection = normalize(v, heading);
          severity = unit(float(c["severity"]));
          if (name == "bump_reaction" && hasPoint) {
            gaze = point;
            gazeEnd = time + duration;
          }
        }
        start(name, name == "body_balance" ? INFINITY : duration);
      }
    } else {
      throw std::invalid_argument("Unknown puppet command");
    }
  }
  void advance(const Dictionary &req) {
    goals.fill({});
    elapsed += dt;
    bool calm = mode == "Animated";
    trauma *= std::exp(-dt / (calm ? 1.4f : 2.6f));
    fatigue *= std::exp(-dt / (calm ? 2.2f : 6.f));
    for (float &value : guarding) {
      value *= std::exp(-dt / (calm ? .9f : 3.f));
    }
    if (trauma < .001f) {
      trauma = 0;
      if (time - hitTime > 1.6f) {
        combo = 0;
      }
    }
    if (time - hitTime > 6) {
      wound = -1;
    }
    std::erase_if(actions, [this](auto &pair) { return pair.second <= time; });
    Array commands = req["commands"];
    for (int j = 0; j < commands.size(); j++) {
      command(commands[j]);
    }
    bool grounded = body[Pelvis].contacts || body[LowerSpine].contacts || body[Chest].contacts;
    still = (grounded || feet) && velocity.length() < .35f ? still + dt : 0;
    if (((flag("wall_brace") && (mode == "Active" || mode == "Falling")) || has("wall_brace")) &&
        req.has("wall")) {
      Array wall = req["wall"];
      require(wall.size() == 3, "Invalid wall probe");
      bracePoint = vec(wall[0]);
      braceNormal = vec(wall[1]);
      if (!has("wall_brace")) {
        events.append(Array::make("wall_braced", 6, arr(bracePoint), arr(braceNormal)));
      }
      start("wall_brace", .4f);
    }
    if (mode == "Active") {
      if (tilt > 1.15f || pelvisHeight < .23f * height || freeFall > .34f ||
          (ticks > 1 && !feet && clearance > .85f * height)) {
        enter("Falling");
      } else if (elapsed > .6f && still > .16f && feet == 2 && tilt < .35f &&
                 time - stepStart > .65f) {
        if ((body[Pelvis].pos - body[Pelvis].target.origin).slide(up).length() > .04f * height) {
          align_root();
        }
        enter("Animated");
      } else if (time - stepStart > .55f && feet && margin > radius && velocity.length() > .48f &&
                 elapsed > .15f) {
        if (steps >= param("max_steps", 4)) {
          enter("Falling");
        } else {
          place_step(capture - centre);
        }
      }
    } else if (mode == "Falling") {
      if (elapsed > .36f && (grounded || (feet && pelvisHeight < .25f * height)) &&
          (still > .16f || (elapsed > .86f && velocity.length() < .7f))) {
        enter("Down");
      }
    } else if (mode == "Down") {
      float delay = param("getup_delay", 1.5f);
      if (freeFall > .3f) {
        enter("Falling");
      } else if (delay >= 0 && elapsed >= delay && still > .3f) {
        rise(param("getup_duration", 1.2f));
      }
    } else if (mode == "GettingUp" && elapsed >= riseDuration) {
      enter("Animated");
    }
  }
};
} // namespace puppet
