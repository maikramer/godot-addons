#include "fluid.hpp"
#include "transvoxel.inl"
#include <cstring>
#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
namespace fluid {
namespace {
template <class P, class T> P pack(const std::vector<T> &data) {
  P result;
  result.resize(data.size());
  memcpy(result.ptrw(), data.data(), data.size() * sizeof(T));
  return result;
}
struct Surface {
  std::vector<V> points, normals;
  std::vector<Color> attributes;
  std::vector<int> indices;
  Array arrays() const {
    Array arr;
    if (indices.empty())
      return arr;
    arr.resize(Mesh::ARRAY_MAX);
    arr[Mesh::ARRAY_VERTEX] = pack<PackedVector3Array>(points);
    arr[Mesh::ARRAY_NORMAL] = pack<PackedVector3Array>(normals);
    arr[Mesh::ARRAY_COLOR] = pack<PackedColorArray>(attributes);
    arr[Mesh::ARRAY_INDEX] = pack<PackedInt32Array>(indices);
    return arr;
  }
};
} // namespace
Array FluidGrid3D::surface() const {
  if (particles.empty())
    return {};
  // Compact density kernel. The outer ghost layer keeps gradients defined.
  struct Node {
    float rho = 0, speed = 0;
    int edges[3] = {-1, -1, -1};
  };
  std::vector<Node> grid(cells.size());
  for (auto &p : particles) {
    V q = p.p / dx;
    float speed = p.v.length();
    for (int z = std::max(0, int(q.z) - 1); z <= std::min(n, int(q.z) + 2); z++)
      for (int y = std::max(0, int(q.y) - 1); y <= std::min(n, int(q.y) + 2);
           y++)
        for (int x = std::max(0, int(q.x) - 1); x <= std::min(n, int(q.x) + 2);
             x++) {
          float w = 1 - (V(x, y, z) - q).length_squared() / 2.25f;
          if (w <= 0)
            continue;
          auto &v = grid[index(x + 1, y + 1, z + 1)];
          v.rho += w * w * w;
          v.speed += w * w * w * speed;
        }
  }
  Surface mesh;
  const int s = stride, ss = s * s;
  auto normal = [&](int i) {
    return V(grid[i - 1].rho - grid[i + 1].rho,
             grid[i - s].rho - grid[i + s].rho,
             grid[i - ss].rho - grid[i + ss].rho);
  };
  const int offset[] = {0, 1, s, s + 1, ss, ss + 1, ss + s, ss + s + 1};
  constexpr float iso = 2.2f;
  for (int z = 0; z < n; z++)
    for (int y = 0; y < n; y++)
      for (int x = 0; x < n; x++) {
        int base = index(x + 1, y + 1, z + 1);
        int bits = 0;
        for (int k = 0; k < 8; k++)
          bits |= (grid[base + offset[k]].rho > iso) << k;
        if (!bits || bits == 255)
          continue;
        auto &cell = regularCellData[regularCellClass[bits]];
        int ids[12];
        for (int i = 0; i < cell.GetVertexCount(); i++) {
          int edge = regularVertexData[bits][i], a = (edge >> 4) & 15,
              b = edge & 15;
          if (a > b)
            std::swap(a, b);
          int axis = (b - a) == 1 ? 0 : (b - a) == 2 ? 1 : 2;
          int ia = base + offset[a], ib = base + offset[b];
          auto &u = grid[ia], &v = grid[ib];
          int &id = u.edges[axis];
          if (id < 0) {
            id = mesh.points.size();
            float t = (iso - u.rho) / (v.rho - u.rho);
            V q(x + (a & 1), y + ((a >> 1) & 1), z + ((a >> 2) & 1));
            q[axis] += t;
            V g = normal(ia).lerp(normal(ib), t);
            mesh.points.push_back(q * dx);
            mesh.normals.push_back(g.length_squared() > 1e-8f ? g.normalized()
                                                              : V(0, 1, 0));
            mesh.attributes.emplace_back(
                std::clamp(std::lerp(u.speed, v.speed, t) / (iso * 11), 0.f,
                           1.f),
                0, 0, 1);
          }
          ids[i] = id;
        }
        for (int k = 0; k < cell.GetTriangleCount() * 3; k += 3) {
          int a = ids[cell.vertexIndex[k]], b = ids[cell.vertexIndex[k + 1]],
              c = ids[cell.vertexIndex[k + 2]];
          if ((mesh.points[b] - mesh.points[a])
                  .cross(mesh.points[c] - mesh.points[a])
                  .dot(mesh.normals[a]) > 0)
            std::swap(b, c);
          mesh.indices.insert(mesh.indices.end(), {a, b, c});
        }
      }
  return mesh.arrays();
}
Array ShallowGrid::surface() const {
  Surface mesh;
  std::vector<Vector2> flow, depth;
  auto h = [&](int x, int z) {
    int i = std::clamp(x, 0, n - 1) + n * std::clamp(z, 0, n - 1);
    return bed[i] + state[i].x;
  };
  for (int z = 0; z < n; z++)
    for (int x = 0; x < n; x++) {
      int i = z * n + x;
      mesh.points.emplace_back((x + .5f) * dx, h(x, z), (z + .5f) * dx);
      mesh.normals.push_back(
          V(h(x - 1, z) - h(x + 1, z), 2 * dx, h(x, z - 1) - h(x, z + 1))
              .normalized());
      float speed = Vector2(state[i].y, state[i].z).length() /
                    std::max(state[i].x, 1e-4f);
      V q = sample(x, z);
      flow.emplace_back(q.y, q.z);
      depth.emplace_back(q.x, speed / std::sqrt(9.81f * std::max(.025f, q.x)));
      mesh.attributes.emplace_back(std::min(1.f, speed / 6), 0, 0,
                                   std::min(1.f, state[i].x * 40));
      if (x && z &&
          std::max({state[i].x, state[i - 1].x, state[i - n].x,
                    state[i - n - 1].x}) > .001f)
        mesh.indices.insert(mesh.indices.end(),
                            {i - n - 1, i - n, i, i - n - 1, i, i - 1});
    }
  Array arr = mesh.arrays();
  if (!arr.is_empty()) {
    arr[Mesh::ARRAY_TEX_UV] = pack<PackedVector2Array>(flow);
    arr[Mesh::ARRAY_TEX_UV2] = pack<PackedVector2Array>(depth);
  }
  return arr;
}
} // namespace fluid
