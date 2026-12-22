#pragma once
#include <godot_cpp/classes/mesh.hpp>
namespace flora {
godot::Dictionary generate(const godot::Dictionary &options,
                           godot::Dictionary &cache);
godot::Dictionary scatter(const godot::Dictionary &options);
void cut(godot::Array surfaces, const godot::Dictionary &options);
} // namespace flora
