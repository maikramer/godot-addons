#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <vector>
namespace fluid {
using namespace godot;
using V = Vector3;
struct Particle {
  V p, v;
  std::array<V, 3> affine{};
};
struct Cell {
  V velocity, mass;
  float count = 0;
  bool solid = false;
};
struct Source {
  V p, half, v;
  float rate, carry = 0;
};
class FluidGrid3D : public RefCounted {
  GDCLASS(FluidGrid3D, RefCounted)
  int n = 0, stride = 0, capacity = 0, iterations = 10;
  bool open = false;
  float dx = 0, elapsed = 0;
  double escaped = 0, injected = 0;
  uint32_t seed = 42;
  std::vector<Particle> particles;
  std::vector<Source> sources;
  std::vector<Cell> cells;
  std::vector<float> solid;
  int index(int x, int y, int z) const { return (z * stride + y) * stride + x; }
  float random();
  float sdf(V p) const;
  void project(float dt);
  void advance(float dt);
  float volume() const { return dx * dx * dx / 8.f; }

protected:
  static void _bind_methods();

public:
  bool configure(int side, float cell_size, int max_particles,
                 int pressure_iterations, bool open_edges);
  bool set_boundary(const PackedFloat32Array &values);
  bool emitter(int id, V position, V half, V velocity, float rate);
  void step(float seconds);
  void impulse(V point, V velocity, float radius);
  Dictionary stats() const;
  Array surface() const;
  PackedVector3Array positions() const;
  Dictionary sample(V point) const;
};
class ShallowGrid : public RefCounted {
  GDCLASS(ShallowGrid, RefCounted)
  int n = 0;
  float dx = 1;
  std::vector<V> state, changes, exterior;
  std::vector<float> bed;
  void flux(int a, int b, int axis, float scale);

protected:
  static void _bind_methods();

public:
  bool configure(int side, float size, const PackedFloat32Array &floor,
                 const PackedFloat32Array &depth);
  bool set_reservoir(const PackedVector3Array &values);
  bool set_bed(const PackedFloat32Array &floor);
  void step(float seconds);
  void add_water(int x, int z, float cubic_metres, Vector2 velocity);
  V sample(int x, int z) const;
  double volume() const;
  Array surface() const;
};
} // namespace fluid
