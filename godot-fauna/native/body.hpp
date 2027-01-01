#pragma once
#include <godot_cpp/classes/animation_player.hpp>
#include <godot_cpp/classes/character_body3d.hpp>
#include <godot_cpp/classes/resource.hpp>
#include <godot_cpp/core/gdvirtual.gen.inc>
#include <vector>

namespace fauna {
using namespace godot;

// Every tuning value, with its default, the editor range and its group.
#define FAUNA_MOTION(X)                                                        \
  X(turn_speed, 9.0, "0,40,0.1,or_greater")                                    \
  X(acceleration, 10.0, "0,60,0.1,or_greater")                                 \
  X(push_decay, 6.0, "0,40,0.1,or_greater")                                    \
  X(gravity, 22.0, "0,60,0.1,or_greater,suffix:m/s²")                          \
  X(fall_limit, 40.0, "0,120,0.5,or_greater,suffix:m/s")                       \
  X(separation_radius, 1.3, "0,10,0.05,or_greater,suffix:m")                   \
  X(separation_strength, 1.2, "0,10,0.05,or_greater,suffix:m/s")               \
  X(separation_limit, 1.5, "0,10,0.05,or_greater,suffix:m/s")                  \
  X(glide_distance, 40.0, "0,500,1,or_greater,suffix:m")                       \
  X(glide_climb, 1.2, "0,10,0.05,or_greater,suffix:m")                         \
  X(glide_depth, 1.0, "0,10,0.05,or_greater,suffix:m")                         \
  X(sleep_distance, 90.0, "0,1000,1,or_greater,suffix:m")                      \
  X(think_hz, 15.0, "1,60,1,suffix:Hz")                                        \
  X(far_think_hz, 8.0, "1,60,1,suffix:Hz")                                     \
  X(animation_distance, 45.0, "0,500,1,or_greater,suffix:m")                   \
  X(far_animation_hz, 20.0, "1,60,1,suffix:Hz")                                \
  X(sleep_animation_hz, 10.0, "1,60,1,suffix:Hz")

// Shared tuning, saved as a .tres. Bodies may share one or own a copy.
class FaunaMotion : public Resource {
  GDCLASS(FaunaMotion, Resource);

protected:
  static void _bind_methods();

public:
#define FAUNA_FIELD(name, value, hint)                                         \
  double name = value;                                                         \
  void set_##name(double v) {                                                  \
    name = v;                                                                  \
    emit_changed();                                                            \
  }                                                                            \
  double get_##name() const { return name; }
  FAUNA_MOTION(FAUNA_FIELD)
#undef FAUNA_FIELD
};

class FaunaBody;

// What a group of bodies shares: whom they watch, the ground and each other.
class FaunaCrowd : public RefCounted {
  GDCLASS(FaunaCrowd, RefCounted);
  struct Spot {
    Vector3 at;
    const FaunaBody *body;
  };
  std::vector<FaunaBody *> bodies;
  std::vector<Spot> spots;
  uint64_t frame = UINT64_MAX;
  uint64_t focus = 0;
  Variant terrain;
  bool sheltered = false;
  Callable refresh;

protected:
  static void _bind_methods();

public:
  void join(FaunaBody *body);
  void part(FaunaBody *body);
  void update();
  Vector3 separation(const FaunaBody *body, Vector3 at,
                     const FaunaMotion &how) const;
  TypedArray<Node3D> near(Vector3 at, double radius) const;
  int size() const { return int(bodies.size()); }
  void set_focus(Node3D *node);
  Node3D *get_focus() const;
  void set_terrain(const Variant &field) { terrain = field; }
  Variant get_terrain() const { return terrain; }
  void set_sheltered(bool on) { sheltered = on; }
  bool is_sheltered() const { return sheltered; }
  void set_refresh(const Callable &call) { refresh = call; }
  Callable get_refresh() const { return refresh; }
};

// Moves a creature. Scripts decide in _think() by setting steer, pace and look.
class FaunaBody : public CharacterBody3D {
  GDCLASS(FaunaBody, CharacterBody3D);
  Ref<FaunaMotion> motion;
  Ref<FaunaCrowd> crowd;
  uint64_t model = 0, animator = 0;
  double thought = 0, drawn = 0;
  bool hurried = true, manual = false;

  void turn(Vector3 way, double delta);
  void glide(double delta);
  void keep_on_ground();
  void animate_far(double delta);
  void set_manual(bool on);

protected:
  static void _bind_methods();
  void _notification(int what);

public:
  Vector3 steer, look, push, home, to_focus;
  double pace = 0, gap = 0, impact_pause = 0;
  double think_rate = 0; // In Hz. Zero leaves it to the motion resource.
  bool active = true, relaxed = false, held = false, outdoor = false,
       tireless = false;

  void _physics_process(double delta) override { advance(delta); }
  void advance(double delta);
  void wake() { hurried = true; }
  Node3D *get_model() const;
  void set_model(Node3D *node);
  AnimationPlayer *get_animator() const;
  void set_animator(AnimationPlayer *player);
  Ref<FaunaMotion> get_motion() const { return motion; }
  void set_motion(const Ref<FaunaMotion> &to) { motion = to; }
  Ref<FaunaCrowd> get_crowd() const { return crowd; }
  void set_crowd(const Ref<FaunaCrowd> &to);
  void set_active(bool on);
#define FAUNA_ACCESS(type, name)                                               \
  void set_##name(type v) { name = v; }                                        \
  type get_##name() const { return name; }
  FAUNA_ACCESS(Vector3, steer)
  FAUNA_ACCESS(Vector3, look)
  FAUNA_ACCESS(Vector3, push)
  FAUNA_ACCESS(Vector3, home)
  FAUNA_ACCESS(Vector3, to_focus)
  FAUNA_ACCESS(double, pace)
  FAUNA_ACCESS(double, gap)
  FAUNA_ACCESS(double, impact_pause)
  FAUNA_ACCESS(double, think_rate)
  FAUNA_ACCESS(bool, relaxed)
  FAUNA_ACCESS(bool, held)
  FAUNA_ACCESS(bool, outdoor)
  FAUNA_ACCESS(bool, tireless)
#undef FAUNA_ACCESS
  bool get_active() const { return active; }

  GDVIRTUAL1(_think, double)
  GDVIRTUAL1(_animate, double)
  GDVIRTUAL1(_moved, double)
  GDVIRTUAL0(_sleep)
};
void register_bodies();
} // namespace fauna
