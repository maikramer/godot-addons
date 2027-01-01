#pragma once
#include <godot_cpp/classes/resource.hpp>
#include <godot_cpp/classes/worker_thread_pool.hpp>

namespace fauna {
using namespace godot;

#define FAUNA_HABITAT(X)                                                       \
  X(double, FLOAT, spacing, 16.0, "2,64,0.5,suffix:m")                         \
  X(int, INT, cells, 10, "1,32,1")                                             \
  X(double, FLOAT, water_depth, 0.15, "0.01,2,0.01,suffix:m")                  \
  X(double, FLOAT, shore_reach, 8.0, "1,32,0.5,suffix:m")                      \
  X(int, INT, shore_steps, 4, "0,8,1")                                         \
  X(double, FLOAT, clearing, 35.0, "0,500,1,suffix:m")                         \
  X(double, FLOAT, food_chance, 0.46, "0,1,0.01")                              \
  X(double, FLOAT, bush_chance, 0.19, "0,1,0.01")                              \
  X(double, FLOAT, food_radius, 1.5, "0.1,10,0.1,suffix:m")                    \
  X(double, FLOAT, bush_radius, 1.0, "0.1,10,0.1,suffix:m")                    \
  X(double, FLOAT, cover_radius, 1.5, "0.1,10,0.1,suffix:m")                   \
  X(double, FLOAT, water_radius, 1.0, "0.1,10,0.1,suffix:m")                   \
  X(double, FLOAT, mud_radius, 1.8, "0.1,10,0.1,suffix:m")

// Reads the ground around a point for grazing, cover and water edges.
class FaunaHabitat : public Resource {
  GDCLASS(FaunaHabitat, Resource);
  Ref<RefCounted> terrain;
  Vector2 middle;
  Array found;
  int64_t task = -1;
  void work();

protected:
  static void _bind_methods();

public:
  ~FaunaHabitat() { take(); }
  // The terrain needs surface(x, z), safe to call from any thread.
  Array survey(const Ref<RefCounted> &field, Vector2 center) const;
  void begin(const Ref<RefCounted> &field, Vector2 center);
  bool is_pending() const { return task >= 0; }
  bool is_ready() const;
  Array take();
#define FAUNA_FIELD(type, kind, name, value, hint)                             \
  type name = value;                                                           \
  void set_##name(type v) { name = v; }                                        \
  type get_##name() const { return name; }
  FAUNA_HABITAT(FAUNA_FIELD)
#undef FAUNA_FIELD
};
} // namespace fauna
