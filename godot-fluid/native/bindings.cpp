#include "fluid.hpp"
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
namespace fluid {
void FluidGrid3D::_bind_methods() {
  ClassDB::bind_method(D_METHOD("configure", "side", "cell_size",
                                "max_particles", "pressure_iterations",
                                "open_edges"),
                       &FluidGrid3D::configure);
  ClassDB::bind_method(D_METHOD("set_boundary", "values"),
                       &FluidGrid3D::set_boundary);
  ClassDB::bind_method(
      D_METHOD("emitter", "id", "position", "half_size", "velocity", "rate"),
      &FluidGrid3D::emitter);
  ClassDB::bind_method(D_METHOD("impulse", "point", "velocity", "radius"),
                       &FluidGrid3D::impulse);
  ClassDB::bind_method(D_METHOD("step", "seconds"), &FluidGrid3D::step);
  ClassDB::bind_method(D_METHOD("stats"), &FluidGrid3D::stats);
  ClassDB::bind_method(D_METHOD("surface"), &FluidGrid3D::surface);
  ClassDB::bind_method(D_METHOD("positions"), &FluidGrid3D::positions);
  ClassDB::bind_method(D_METHOD("sample", "point"), &FluidGrid3D::sample);
}
void ShallowGrid::_bind_methods() {
  ClassDB::bind_method(D_METHOD("set_reservoir", "values"),
                       &ShallowGrid::set_reservoir);
  ClassDB::bind_method(
      D_METHOD("configure", "side", "cell_size", "bed", "depth"),
      &ShallowGrid::configure);
  ClassDB::bind_method(D_METHOD("set_bed", "bed"), &ShallowGrid::set_bed);
  ClassDB::bind_method(
      D_METHOD("add_water", "x", "z", "cubic_metres", "velocity"),
      &ShallowGrid::add_water);
  ClassDB::bind_method(D_METHOD("volume"), &ShallowGrid::volume);
  ClassDB::bind_method(D_METHOD("step", "seconds"), &ShallowGrid::step);
  ClassDB::bind_method(D_METHOD("sample", "x", "z"), &ShallowGrid::sample);
  ClassDB::bind_method(D_METHOD("surface"), &ShallowGrid::surface);
}
} // namespace fluid
extern "C" GDExtensionBool GDE_EXPORT
fluid_init(GDExtensionInterfaceGetProcAddress proc,
           GDExtensionClassLibraryPtr lib, GDExtensionInitialization *init) {
  using namespace godot;
  GDExtensionBinding::InitObject obj(proc, lib, init);
  obj.register_initializer([](ModuleInitializationLevel level) {
    if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
      using namespace fluid;
      GDREGISTER_CLASS(FluidGrid3D);
      GDREGISTER_CLASS(ShallowGrid);
    }
  });
  obj.register_terminator([](ModuleInitializationLevel) {});
  obj.set_minimum_library_initialization_level(
      MODULE_INITIALIZATION_LEVEL_SCENE);
  return obj.init();
}
