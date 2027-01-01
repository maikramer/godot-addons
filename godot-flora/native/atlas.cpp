// Eight orthographic views. Keep bark behind the crown for winter, and a
// phase per texel for the same progressive leaf drop as the 3D mesh.
#include <algorithm>
#include <cmath>
#include <godot_cpp/classes/mesh.hpp>
#include <vector>
using namespace godot;
Dictionary bake_views(const Array &surfaces, int size, float degrees) {
  Dictionary out;
  if (surfaces.size() < 3 || size < 16 || size > 256 || !std::isfinite(degrees))
    return out;
  float radius = .01f, ymin = 0, ymax = 0;
  const int layers = surfaces[2].get_type() == Variant::ARRAY ? 3 : 2;
  for (int i = 0; i < layers; ++i) {
    if (surfaces[i].get_type() != Variant::ARRAY)
      continue;
    Array m = surfaces[i];
    if (m.size() != Mesh::ARRAY_MAX)
      return {};
    PackedVector3Array pos = m[Mesh::ARRAY_VERTEX];
    for (auto p : pos) {
      radius = std::max(radius, std::hypot(p.x, p.z));
      ymin = std::min(ymin, p.y);
      ymax = std::max(ymax, p.y);
    }
  }
  float mid = (ymin + ymax) / 2;
  float pitch = std::clamp(degrees, 0.f, 75.f) * .01745329252f;
  float span = 2.08f * std::max(radius, (ymax - ymin) * .5f * std::cos(pitch) +
                                            radius * std::sin(pitch));
  out["span"] = span;
  out["center"] = mid;
  const int count = size * size * 8;
  PackedByteArray pixels;
  pixels.resize(count * 4 * layers);
  out["layers"] = layers;
  pixels.fill(0);
  auto data = pixels.ptrw();
  std::vector<float> zbuf(count, -1e12f);
  std::vector<float> flower_depth;
  for (int layer = 0; layer < layers; ++layer) {
    // Both foliage and flowers can be hidden by wood. Save the wood depth
    // before drawing leaves so flowers can open on bare branches.
    if (layers == 3 && layer == 1)
      flower_depth = zbuf;
    auto &depth = layer == 2 ? flower_depth : zbuf;
    if (surfaces[layer].get_type() != Variant::ARRAY)
      continue;
    Array m = surfaces[layer];
    PackedVector3Array pos = m[Mesh::ARRAY_VERTEX],
                       norm = m[Mesh::ARRAY_NORMAL];
    PackedFloat32Array sway = m[Mesh::ARRAY_CUSTOM0];
    PackedInt32Array idx = m[Mesh::ARRAY_INDEX];
    PackedColorArray color = m[Mesh::ARRAY_COLOR];
    if (pos.size() != norm.size() || idx.size() % 3)
      return {};
    for (auto i : idx)
      if (i < 0 || i >= pos.size())
        return {};
    std::vector<Vector3> pix(pos.size());
    for (int k = 0; k < 8; k++) {
      float yaw = k * .7853981634f;
      Vector3 right(cos(yaw), 0, -sin(yaw)),
          eye(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)),
          up = eye.cross(right);
      for (int j = 0; j < pos.size(); ++j) {
        Vector3 p = pos[j] - Vector3(0, mid, 0);
        pix[j] = {size * (.5f + p.dot(right) / span),
                  size * (.5f - p.dot(up) / span), p.dot(eye)};
      }
      for (int j = 0; j < idx.size(); j += 3) {
        int ia = idx[j];
        // Fruit has its own harvest state and should not become evergreen
        // pixels (or flowers) in the far silhouette.
        if (layer == 1 && color.size() == pos.size() && color[ia].a < .5f)
          continue;
        auto a = pix[ia], b = pix[idx[j + 1]], c = pix[idx[j + 2]];
        auto u = b - a, v = c - a;
        float det = u.x * v.y - u.y * v.x;
        if (std::abs(det) < 1e-7)
          continue;
        int left = std::max(0, int(std::min({a.x, b.x, c.x}))),
            top = std::max(0, int(std::min({a.y, b.y, c.y})));
        int last = std::min(size - 1, int(std::max({a.x, b.x, c.x}))),
            bottom = std::min(size - 1, int(std::max({a.y, b.y, c.y})));
        float phase = sway.size() == pos.size() * 4 ? sway[4 * ia + 3] : 0;
        float moment = phase * 7.31f + .137f;
        moment -= floor(moment);
        float tint = layer && color.size() == pos.size() ? color[ia].g * 4 : 1;
        for (int y = top; y <= bottom; y++)
          for (int x = left; x <= last; x++) {
            float dx = x + .5f - a.x, dy = y + .5f - a.y;
            float s = (dx * v.y - dy * v.x) / det,
                  t = (dy * u.x - dx * u.y) / det;
            if (s < 0 || t < 0 || s + t > 1)
              continue;
            int id = y * size * 8 + k * size + x;
            float z = a.z + s * u.z + t * v.z;
            if (z <= depth[id])
              continue;
            depth[id] = z;
            auto dst = data + 4 * (id + layer * count);
            dst[0] = std::clamp(int(tint * 125), 1, 255);
            float ny = norm[ia].y * (1 - s - t) + norm[idx[j + 1]].y * s +
                       norm[idx[j + 2]].y * t;
            dst[1] = std::clamp(int(128 + 125 * ny), 0, 255);
            dst[2] = int(moment * 255);
            // A flower behind a leaf is visible only after that leaf falls.
            dst[3] = layer == 2 && z < zbuf[id] ? 127 : 255;
          }
      }
    }
  }
  out["pixels"] = pixels;
  return out;
}
