#include "body.hpp"
#include <algorithm>
#include <cmath>
#include <godot_cpp/classes/engine.hpp>

namespace fauna {
static double blend(double rate, double delta) {
  return 1.0 - std::exp(-rate * delta);
}

void FaunaMotion::_bind_methods() {
#define FAUNA_BIND(name, value, hint)                                          \
  ClassDB::bind_method(D_METHOD("set_" #name, "value"),                        \
                       &FaunaMotion::set_##name);                              \
  ClassDB::bind_method(D_METHOD("get_" #name), &FaunaMotion::get_##name);      \
  ADD_PROPERTY(                                                                \
      PropertyInfo(Variant::FLOAT, #name, PROPERTY_HINT_RANGE, hint),          \
      "set_" #name, "get_" #name);
  FAUNA_MOTION(FAUNA_BIND)
#undef FAUNA_BIND
}

// Crowd

void FaunaCrowd::_bind_methods() {
  ClassDB::bind_method(D_METHOD("near", "at", "radius"), &FaunaCrowd::near);
  ClassDB::bind_method(D_METHOD("size"), &FaunaCrowd::size);
  ClassDB::bind_method(D_METHOD("set_focus", "node"), &FaunaCrowd::set_focus);
  ClassDB::bind_method(D_METHOD("get_focus"), &FaunaCrowd::get_focus);
  ClassDB::bind_method(D_METHOD("set_terrain", "field"),
                       &FaunaCrowd::set_terrain);
  ClassDB::bind_method(D_METHOD("get_terrain"), &FaunaCrowd::get_terrain);
  ClassDB::bind_method(D_METHOD("set_sheltered", "on"),
                       &FaunaCrowd::set_sheltered);
  ClassDB::bind_method(D_METHOD("is_sheltered"), &FaunaCrowd::is_sheltered);
  ClassDB::bind_method(D_METHOD("set_refresh", "call"),
                       &FaunaCrowd::set_refresh);
  ClassDB::bind_method(D_METHOD("get_refresh"), &FaunaCrowd::get_refresh);
  ADD_PROPERTY(PropertyInfo(Variant::OBJECT, "focus", PROPERTY_HINT_NODE_TYPE,
                            "Node3D", PROPERTY_USAGE_NONE, "Node3D"),
               "set_focus", "get_focus");
  ADD_PROPERTY(PropertyInfo(Variant::NIL, "terrain", PROPERTY_HINT_NONE, "",
                            PROPERTY_USAGE_NIL_IS_VARIANT),
               "set_terrain", "get_terrain");
  ADD_PROPERTY(PropertyInfo(Variant::BOOL, "sheltered"), "set_sheltered",
               "is_sheltered");
  ADD_PROPERTY(PropertyInfo(Variant::CALLABLE, "refresh"), "set_refresh",
               "get_refresh");
}

void FaunaCrowd::join(FaunaBody *body) {
  if (std::find(bodies.begin(), bodies.end(), body) == bodies.end())
    bodies.push_back(body);
}

void FaunaCrowd::part(FaunaBody *body) { std::erase(bodies, body); }

void FaunaCrowd::set_focus(Node3D *node) {
  focus = node ? node->get_instance_id() : 0;
}

Node3D *FaunaCrowd::get_focus() const {
  return focus ? Object::cast_to<Node3D>(ObjectDB::get_instance(focus))
               : nullptr;
}

// Runs once per physics tick, before the first body moves.
void FaunaCrowd::update() {
  uint64_t now = Engine::get_singleton()->get_physics_frames();
  if (now == frame)
    return;
  frame = now;
  if (refresh.is_valid())
    refresh.call();
  spots.clear();
  for (const FaunaBody *body : bodies)
    if (body->active)
      spots.push_back({body->get_global_position(), body});
}

Vector3 FaunaCrowd::separation(const FaunaBody *body, Vector3 at,
                               const FaunaMotion &how) const {
  Vector3 out;
  double reach = how.separation_radius * how.separation_radius;
  for (auto &spot : spots) {
    Vector3 away = at - spot.at;
    if (spot.body != body && away.length_squared() < reach)
      out += away.normalized() * how.separation_strength;
  }
  out.y = 0;
  return out.limit_length(how.separation_limit);
}

TypedArray<Node3D> FaunaCrowd::near(Vector3 at, double radius) const {
  TypedArray<Node3D> found;
  for (FaunaBody *body : bodies)
    if (body->active &&
        body->get_global_position().distance_squared_to(at) < radius * radius)
      found.push_back(body);
  return found;
}

// Body

void FaunaBody::_bind_methods() {
  ClassDB::bind_method(D_METHOD("advance", "delta"), &FaunaBody::advance);
  ClassDB::bind_method(D_METHOD("wake"), &FaunaBody::wake);
#define FAUNA_PROPERTY(type, name, hint, hinted, usage)                        \
  ClassDB::bind_method(D_METHOD("set_" #name, "value"),                        \
                       &FaunaBody::set_##name);                                \
  ClassDB::bind_method(D_METHOD("get_" #name), &FaunaBody::get_##name);        \
  ADD_PROPERTY(PropertyInfo(type, #name, hint, hinted, usage, hinted),         \
               "set_" #name, "get_" #name);
  FAUNA_PROPERTY(Variant::OBJECT, motion, PROPERTY_HINT_RESOURCE_TYPE,
                 "FaunaMotion", PROPERTY_USAGE_DEFAULT)
  FAUNA_PROPERTY(Variant::OBJECT, crowd, PROPERTY_HINT_RESOURCE_TYPE,
                 "FaunaCrowd", PROPERTY_USAGE_NONE)
  FAUNA_PROPERTY(Variant::OBJECT, model, PROPERTY_HINT_NODE_TYPE, "Node3D",
                 PROPERTY_USAGE_NONE)
  FAUNA_PROPERTY(Variant::OBJECT, animator, PROPERTY_HINT_NODE_TYPE,
                 "AnimationPlayer", PROPERTY_USAGE_NONE)
#define FAUNA_STATE(type, name)                                                \
  FAUNA_PROPERTY(type, name, PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE)
  FAUNA_STATE(Variant::BOOL, active)
  FAUNA_STATE(Variant::BOOL, relaxed)
  FAUNA_STATE(Variant::BOOL, held)
  FAUNA_STATE(Variant::BOOL, outdoor)
  FAUNA_STATE(Variant::BOOL, tireless)
  FAUNA_STATE(Variant::VECTOR3, steer)
  FAUNA_STATE(Variant::VECTOR3, look)
  FAUNA_STATE(Variant::VECTOR3, push)
  FAUNA_STATE(Variant::VECTOR3, home)
  FAUNA_STATE(Variant::VECTOR3, to_focus)
  FAUNA_STATE(Variant::FLOAT, pace)
  FAUNA_STATE(Variant::FLOAT, gap)
  FAUNA_STATE(Variant::FLOAT, impact_pause)
  FAUNA_STATE(Variant::FLOAT, think_rate)
#undef FAUNA_STATE
#undef FAUNA_PROPERTY
  GDVIRTUAL_BIND(_think, "delta");
  GDVIRTUAL_BIND(_animate, "speed");
  GDVIRTUAL_BIND(_moved, "delta");
  GDVIRTUAL_BIND(_sleep);
}

void FaunaBody::_notification(int what) {
  if (crowd.is_null())
    return;
  if (what == NOTIFICATION_ENTER_TREE)
    crowd->join(this);
  else if (what == NOTIFICATION_EXIT_TREE || what == NOTIFICATION_PREDELETE)
    crowd->part(this);
}

void FaunaBody::set_crowd(const Ref<FaunaCrowd> &to) {
  if (crowd.is_valid())
    crowd->part(this);
  crowd = to;
  if (crowd.is_valid() && is_inside_tree())
    crowd->join(this);
}

void FaunaBody::set_active(bool on) {
  active = on;
  if (!on)
    set_manual(false);
}

Node3D *FaunaBody::get_model() const {
  return model ? Object::cast_to<Node3D>(ObjectDB::get_instance(model))
               : nullptr;
}
void FaunaBody::set_model(Node3D *node) {
  model = node ? node->get_instance_id() : 0;
}
AnimationPlayer *FaunaBody::get_animator() const {
  return animator
             ? Object::cast_to<AnimationPlayer>(ObjectDB::get_instance(animator))
             : nullptr;
}
void FaunaBody::set_animator(AnimationPlayer *player) {
  set_manual(false);
  animator = player ? player->get_instance_id() : 0;
}

void FaunaBody::set_manual(bool on) {
  if (manual == on)
    return;
  manual = on;
  drawn = 0;
  if (auto *player = get_animator())
    player->set_callback_mode_process(
        on ? AnimationMixer::ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
           : AnimationMixer::ANIMATION_CALLBACK_MODE_PROCESS_IDLE);
}

// Distant clips play at the right speed, in fewer and larger steps.
void FaunaBody::animate_far(double delta) {
  set_manual(animator && gap > motion->animation_distance);
  if (!manual)
    return;
  drawn += delta;
  double hz = gap > motion->sleep_distance ? motion->sleep_animation_hz
                                           : motion->far_animation_hz;
  if (drawn * hz < 1.0)
    return;
  auto *player = get_animator();
  if (player && player->can_process())
    player->advance(drawn);
  drawn = 0;
}

void FaunaBody::advance(double delta) {
  if (crowd.is_null() || motion.is_null() || !is_inside_tree())
    return;
  if (impact_pause > 0) {
    impact_pause -= delta;
    return;
  }
  if (!active)
    return;
  crowd->update();
  Node3D *focus = crowd->get_focus();
  if (!focus || (outdoor && crowd->is_sheltered()))
    return;
  to_focus = focus->get_global_position() - get_global_position();
  gap = Vector2(to_focus.x, to_focus.z).length();
  animate_far(delta);
  if (gap > motion->sleep_distance && !tireless) {
    if (!relaxed)
      GDVIRTUAL_CALL(_sleep);
    return;
  }
  bool far = gap > motion->glide_distance;
  thought += delta;
  // A body in action thinks on every tick, a relaxed one keeps its last wish.
  double hz = think_rate > 0 ? think_rate
              : !relaxed     ? 0.0
              : far          ? motion->far_think_hz
                             : motion->think_hz;
  // Half a tick of slack keeps 30 Hz at every other tick despite rounding.
  bool thinks = hurried || held || hz <= 0 || (thought + delta * 0.5) * hz >= 1.0;
  if (thinks) {
    double owed = thought;
    thought = 0;
    hurried = false;
    held = false;
    steer = look = Vector3();
    pace = 0;
    GDVIRTUAL_CALL(_think, owed);
    if (!active || !is_inside_tree())
      return;
  }
  if (held) {
    set_velocity(Vector3());
    push = Vector3();
    return;
  }
  steer.y = 0;
  turn(look.is_zero_approx() ? steer : look, delta);
  Vector3 at = get_global_position();
  Vector3 flat = steer.normalized() * pace + push +
                 crowd->separation(this, at, **motion);
  push = push.lerp(Vector3(), blend(motion->push_decay, delta));
  Vector3 speed = get_velocity();
  double ease = blend(motion->acceleration, delta);
  speed.x = Math::lerp(double(speed.x), double(flat.x), ease);
  speed.z = Math::lerp(double(speed.z), double(flat.z), ease);
  speed.y = is_on_floor() ? -1.0
                          : std::max(-motion->fall_limit,
                                     speed.y - motion->gravity * delta);
  set_velocity(speed);
  Object *field = crowd->get_terrain();
  bool open = field && !crowd->is_sheltered();
  if (far && relaxed && open &&
      std::abs(at.y - double(field->call("height", at.x, at.z))) < 2.0) {
    glide(delta);
  } else {
    move_and_slide();
    if (open)
      keep_on_ground();
  }
  if (!relaxed)
    GDVIRTUAL_CALL(_moved, delta);
  if (thinks) {
    speed = get_velocity();
    GDVIRTUAL_CALL(_animate, Vector2(speed.x, speed.z).length());
  }
}

void FaunaBody::turn(Vector3 way, double delta) {
  Node3D *shown = get_model();
  if (!shown || way.length() <= 0.05)
    return;
  Vector3 angles = shown->get_rotation();
  angles.y = Math::lerp_angle(double(angles.y), double(std::atan2(way.x, way.z)),
                              blend(motion->turn_speed, delta));
  shown->set_rotation(angles);
}

// Far from the hero the height field replaces the collision shapes.
void FaunaBody::glide(double delta) {
  Vector3 speed = get_velocity();
  speed.y = 0;
  set_velocity(speed);
  if (speed.length() < 0.05)
    return;
  Object *field = crowd->get_terrain();
  Vector3 at = get_global_position(), to = at + speed * delta;
  double ground = field->call("height", to.x, to.z);
  // A wall of rock or deep water stops it, as a collider would.
  if (!std::isfinite(ground) || std::abs(ground - at.y) > motion->glide_climb ||
      double(field->call("depth", to.x, to.z)) > motion->glide_depth) {
    set_velocity(Vector3());
    return;
  }
  to.y = ground + 0.02;
  set_global_position(to);
}

// Terrain collision only exists close to the camera.
void FaunaBody::keep_on_ground() {
  Object *field = crowd->get_terrain();
  Vector3 at = get_global_position();
  double ground = field->call("height", at.x, at.z);
  if (at.y >= ground - 1.5 || home.y <= ground - 3.0)
    return;
  at.y = ground + 0.05;
  set_global_position(at);
  Vector3 speed = get_velocity();
  speed.y = 0;
  set_velocity(speed);
}

void register_bodies() {
  GDREGISTER_CLASS(FaunaMotion);
  GDREGISTER_CLASS(FaunaCrowd);
  GDREGISTER_CLASS(FaunaBody);
}
} // namespace fauna
