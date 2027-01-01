#include "rocks.hpp"
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

namespace {
using namespace godot;

class RockSculpt : public RefCounted {
    GDCLASS(RockSculpt, RefCounted)

protected:
    static void _bind_methods() {
        ClassDB::bind_static_method("RockSculpt", D_METHOD("directions", "divisions"),
                                    &RockSculpt::directions);
    }

public:
    static PackedVector3Array directions(int divisions) {
        const auto &dirs = rocks::sphere(std::clamp(divisions, 2, 4)).dirs;
        PackedVector3Array result;
        result.resize(dirs.size());
        auto *dst = result.ptrw();
        for (const auto &v : dirs) *dst++ = Vector3(v.x, v.y, v.z);
        return result;
    }
};
} // namespace

extern "C" GDExtensionBool GDE_EXPORT
rocks_init(GDExtensionInterfaceGetProcAddress proc,
           GDExtensionClassLibraryPtr lib, GDExtensionInitialization *init) {
    godot::GDExtensionBinding::InitObject obj(proc, lib, init);
    obj.register_initializer([](ModuleInitializationLevel level) {
        if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
            GDREGISTER_CLASS(RockSculpt);
        }
    });
    obj.register_terminator([](ModuleInitializationLevel) {});
    obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    return obj.init();
}
