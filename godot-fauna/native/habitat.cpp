#include "habitat.hpp"
#include <godot_cpp/variant/callable_method_pointer.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

namespace fauna {
static double roll(int64_t value) {
  uint32_t x = uint32_t(value);
  x = (x ^ (x >> 16)) * 0x7feb352du;
  x = (x ^ (x >> 15)) * 0x846ca68bu;
  return ((x ^ (x >> 16)) & 0xffffff) / 16777216.0;
}

void FaunaHabitat::_bind_methods() {
  ClassDB::bind_method(D_METHOD("survey", "terrain", "center"),
                       &FaunaHabitat::survey);
  ClassDB::bind_method(D_METHOD("begin", "terrain", "center"),
                       &FaunaHabitat::begin);
  ClassDB::bind_method(D_METHOD("is_pending"), &FaunaHabitat::is_pending);
  ClassDB::bind_method(D_METHOD("is_ready"), &FaunaHabitat::is_ready);
  ClassDB::bind_method(D_METHOD("take"), &FaunaHabitat::take);
#define FAUNA_BIND(type, kind, name, value, hint)                              \
  ClassDB::bind_method(D_METHOD("set_" #name, "value"),                        \
                       &FaunaHabitat::set_##name);                             \
  ClassDB::bind_method(D_METHOD("get_" #name), &FaunaHabitat::get_##name);     \
  ADD_PROPERTY(PropertyInfo(Variant::kind, #name, PROPERTY_HINT_RANGE, hint),  \
               "set_" #name, "get_" #name);
  FAUNA_HABITAT(FAUNA_BIND)
#undef FAUNA_BIND
}

Array FaunaHabitat::survey(const Ref<RefCounted> &field, Vector2 center) const {
  Array sites;
  ERR_FAIL_COND_V(field.is_null(), sites);
  const StringName query("surface");
  auto look = [&](Vector2 at) -> Dictionary {
    return field->call(query, at.x, at.y);
  };
  auto depth = [](const Dictionary &ground) {
    return double(ground.get("depth", 0.0));
  };
  auto add = [&](const char *kind, Vector2 at, double radius) {
    sites.push_back(Array::make(kind, Array::make(at.x, at.y), radius));
  };
  Vector2 base = center.snapped(Vector2(1, 1) * spacing);
  for (int x = -cells; x <= cells; x++)
    for (int z = -cells; z <= cells; z++) {
      Vector2 at = base + Vector2(x, z) * spacing;
      Dictionary ground = look(at);
      if (depth(ground) > water_depth)
        continue;
      int64_t seed = UtilityFunctions::hash(at);
      if (!ground.has("road_y") && at.length() > clearing) {
        if (roll(seed) < food_chance)
          add("Food", at, food_radius);
        if (roll(seed ^ 523) < bush_chance) {
          add("Bush", at, bush_radius);
          add("Cover", at, cover_radius);
        }
      }
      // Only a real wet edge supplies water. Close in on it by halves.
      for (Vector2 way :
           {Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1)}) {
        Vector2 wet = at + way * shore_reach, shore = at;
        if (depth(look(wet)) <= water_depth)
          continue;
        for (int i = 0; i < shore_steps; i++) {
          Vector2 mid = shore.lerp(wet, 0.5);
          (depth(look(mid)) > water_depth ? wet : shore) = mid;
        }
        add("Water", shore, water_radius);
        add("Mud", shore, mud_radius);
        break;
      }
    }
  return sites;
}

void FaunaHabitat::work() { found = survey(terrain, middle); }

void FaunaHabitat::begin(const Ref<RefCounted> &field, Vector2 center) {
  if (task >= 0)
    return;
  terrain = field;
  middle = center;
  task = WorkerThreadPool::get_singleton()->add_task(
      callable_mp(this, &FaunaHabitat::work), false, "Fauna habitat");
}

bool FaunaHabitat::is_ready() const {
  return task >= 0 &&
         WorkerThreadPool::get_singleton()->is_task_completed(task);
}

Array FaunaHabitat::take() {
  if (task >= 0)
    WorkerThreadPool::get_singleton()->wait_for_task_completion(task);
  task = -1;
  terrain.unref();
  Array out = found;
  found = Array();
  return out;
}
} // namespace fauna
