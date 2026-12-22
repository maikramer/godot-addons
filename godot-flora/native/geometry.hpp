#pragma once
#include "generator.hpp"
#include <cstring>
#include <vector>
namespace flora {
using namespace godot;
struct Vertex {
  Vector3 p, n;
  Vector2 uv, uv2;
  Color color{1, 1, 1, 1};
  Vector4 custom{}, tag{}, axis{}, offset{};
  Vertex mix(const Vertex &b, float t) const {
    return {p.lerp(b.p, t),         n.lerp(b.n, t).normalized(),
            uv.lerp(b.uv, t),       uv2.lerp(b.uv2, t),
            color.lerp(b.color, t), custom.lerp(b.custom, t)};
  }
};
template <class Packed, class T> Packed pack(const std::vector<T> &v) {
  Packed a;
  if (!v.empty()) {
    a.resize(v.size() * sizeof(T) / sizeof(*a.ptr()));
    std::memcpy(a.ptrw(), v.data(), v.size() * sizeof(T));
  }
  return a;
}
struct Surface {
  std::vector<Vector3> positions, normals;
  std::vector<Vector2> uv, uv2;
  std::vector<Color> colors;
  std::vector<Vector4> custom, tags, axes, offsets;
  std::vector<int32_t> indices;
  int add(const Vertex &v, bool gpu = false) {
    int id = positions.size();
    positions.push_back(v.p);
    normals.push_back(v.n);
    uv.push_back(v.uv);
    uv2.push_back(v.uv2);
    colors.push_back(v.color);
    custom.push_back(v.custom);
    if (gpu) {
      tags.push_back(v.tag);
      axes.push_back(v.axis);
      offsets.push_back(v.offset);
    }
    return id;
  }
  void tri(int a, int b, int c) { indices.insert(indices.end(), {a, b, c}); }
  Variant build() const {
    if (indices.empty())
      return {};
    Array a;
    a.resize(Mesh::ARRAY_MAX);
    a[Mesh::ARRAY_VERTEX] = pack<PackedVector3Array>(positions);
    a[Mesh::ARRAY_NORMAL] = pack<PackedVector3Array>(normals);
    a[Mesh::ARRAY_TEX_UV] = pack<PackedVector2Array>(uv);
    a[Mesh::ARRAY_TEX_UV2] = pack<PackedVector2Array>(uv2);
    a[Mesh::ARRAY_COLOR] = pack<PackedColorArray>(colors);
    a[Mesh::ARRAY_CUSTOM0] = pack<PackedFloat32Array>(custom);
    if (!tags.empty()) {
      a[Mesh::ARRAY_CUSTOM1] = pack<PackedFloat32Array>(tags);
      a[Mesh::ARRAY_CUSTOM2] = pack<PackedFloat32Array>(axes);
      a[Mesh::ARRAY_CUSTOM3] = pack<PackedFloat32Array>(offsets);
    }
    a[Mesh::ARRAY_INDEX] = pack<PackedInt32Array>(indices);
    return a;
  }
};
inline Array triple(Vector3 v) { return Array::make(v.x, v.y, v.z); }
void grow(Dictionary &result, const Dictionary &params, const Dictionary &q);
} // namespace flora
