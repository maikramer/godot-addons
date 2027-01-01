#pragma once
#include "geometry.hpp"
#include <cmath>

namespace flora {
// All points on a blade share a petiole, including the custom GPU growth
// attributes. Offsets are in the mature branch's frame, in metres.
struct Blade {
  static constexpr int frond_segments = 16;
  static constexpr int max_vertices = 2 + 8 * frond_segments;
  Surface &mesh;
  bool gpu;
  int node;
  Vector3 anchor, axis;
  float t, scale, phase;
  Color tint;
  // Scanned leaves occupy a 2x2 sheet. Keep all corners, including the
  // midrib, in a single quadrant with a small inset for bilinear sampling.
  int tile = -1;
  int add(Vector3 off, Vector3 normal, Vector2 uv, float exposure = 1) {
    if (tile >= 0)
      uv = Vector2((tile & 1) * .5f + .012f, (tile >> 1) * .5f + .012f) +
           uv * .476f;
    Vertex v{anchor + off * scale,
             normal,
             uv,
             {1, exposure},
             tint,
             {off.x * scale, off.y * scale, off.z * scale, phase}};
    v.tag = {float(node), 1, 0, 0};
    v.axis = {axis.x, axis.y, axis.z, t};
    v.offset = {off.x, off.y, off.z, 0};
    return mesh.add(v, gpu);
  }
  // Cup five petals around one shared centre. All share the same flush
  // and fall phase so the bloom opens and disappears as a unit.
  void blossom(Vector3 length, Vector3 side, Vector3 normal) {
    float radius = length.length() * .51f;
    auto centre = length * .5f;
    auto axis = length.normalized();
    int base = add(centre, normal, {.5f, .5f});
    for (int i = 0; i < 5; ++i) {
      float angle = i * 1.25663706f;
      auto radial = axis * cosf(angle) + side * sinf(angle);
      auto across = side * cosf(angle) - axis * sinf(angle);
      auto n = (normal - radial * .33f).normalized();
      int a =
          add(centre + (radial * .61f - across * .4f + normal * .16f) * radius,
              n, {0, .5f});
      add(centre + (radial + normal * .35f) * radius, n, {.5f, 0});
      add(centre + (radial * .61f + across * .4f + normal * .16f) * radius, n,
          {1, .5f});
      mesh.tri(base, a, a + 1);
      mesh.tri(base, a + 1, a + 2);
    }
  }

  // Five lobes around a low vein junction. The fan is star-shaped, so
  // triangles never bridge a notch. The Japanese variety has deeper cuts.
  void maple(Vector3 length, Vector3 width, Vector3 normal, bool narrow) {
    float cut = narrow ? .21f : .34f;
    Vector2 outline[] = {{0, 0},       {-.89f, .23f}, {-.57f, .33f}, {-1, .69f},
                         {-cut, .51f}, {0, 1},        {cut, .51f},   {1, .69f},
                         {.57f, .33f}, {.89f, .23f}};
    auto ridge = normal * (.16f * width.length());
    int a = add(length * .29f + ridge, normal, {.5f, .71f}, .75f);
    auto roll = width.normalized() * .48f;
    for (auto q : outline) {
      auto point = length * q.y + width * q.x - ridge * (q.x * q.x + q.y * q.y);
      add(point, (normal + roll * q.x).normalized(), {.5f + .5f * q.x, 1 - q.y},
          .6f + .4f * q.y);
    }
    for (int i = 0; i < 10; ++i)
      mesh.tri(a, a + 1 + i, a + 1 + (i + 1) % 10);
  }

  // A single folded spray, drawn as two triangles. UV.x measures distance
  // from the stem and UV.y runs from the shoot tip back to the branch.
  void spray(Vector3 length, Vector3 width, Vector3 normal) {
    auto lift = normal * (.15f * width.length());
    auto roll = width.normalized() * .38f;
    int a = add({}, normal, {.5f, 1}, .5f);
    add(length * .38f - width - lift, (normal - roll).normalized(), {0, .62f},
        .78f);
    add(length - lift, normal, {.5f, 0});
    add(length * .38f + width - lift, (normal + roll).normalized(), {1, .62f},
        .78f);
    mesh.tri(a, a + 1, a + 2);
    mesh.tri(a, a + 2, a + 3);
  }

  // A raised midrib, two pairs of shoulders and a dipping tip. At a
  // distance the same attachment and silhouette use only two triangles.
  void leaf(Vector3 length, Vector3 width, Vector3 normal, bool simple) {
    auto tip = length - normal * (length.length() * .11f);
    int a = add({}, normal, {.5f, 1}, .56f);
    if (simple) {
      add(length * .44f - width, normal, {0, .56f});
      add(tip, normal, {.5f, 0});
      add(length * .44f + width, normal, {1, .56f});
      mesh.tri(a, a + 1, a + 2);
      mesh.tri(a, a + 2, a + 3);
      return;
    }
    auto roll = width.normalized() * .32f;
    auto ridge = normal * (width.length() * .28f);
    add(length * .4f - width, (normal - roll).normalized(), {0, .6f}, .8f);
    add(length * .72f - width * .78f, (normal - roll).normalized(),
        {.11f, .28f});
    add(tip, normal, {.5f, 0});
    add(length * .72f + width * .78f, (normal + roll).normalized(),
        {.89f, .28f});
    add(length * .4f + width, (normal + roll).normalized(), {1, .6f}, .8f);
    add(length * .46f + ridge, normal, {.5f, .54f}, .94f);
    for (int k = 0; k < 6; ++k)
      mesh.tri(a + 6, a + k, a + (k + 1) % 6);
  }

  // Rib and paired pinnae follow a parabola. Each leaflet is attached
  // to the previous rib segment so the entire frond moves as one.
  void frond(Vector3 dir, Vector3 side, float length, float droop, int lod) {
    int segments = frond_segments >> lod;
    Vector3 up(0, 1, 0), last;
    int prev = 0;
    for (int i = 0; i <= segments; ++i) {
      float u = float(i) / segments;
      Vector3 p = (dir * u + up * (.28f * u - (.4f + droop) * u * u)) * length;
      auto rib = side * (.009f * length * (1 - .85f * u));
      int a = add(p - rib, up, {.47f, 1 - u});
      add(p + rib, up, {.53f, 1 - u});
      if (i) {
        mesh.tri(prev, prev + 1, a);
        mesh.tri(a, prev + 1, a + 1);
        float spread =
            length * (.046f + .15f * sinf(3.141593f * (u - .5f / segments)));
        for (int sign : {-1, 1}) {
          auto normal = (up + side * (sign * .54f)).normalized();
          auto edge = side * (sign * spread) + dir * (.5f * spread) -
                      up * (.63f * spread);
          int j = add(last, normal, {.5f, 1 - u}, .72f);
          add(p, normal, {.5f, 1 - u});
          add(p + edge, normal, {.5f + sign * .5f, 1 - u});
          mesh.tri(j, j + 1, j + 2);
        }
      }
      last = p;
      prev = a;
    }
  }

  // Two latitudes and pointed poles keep collectible fruit readable in
  // silhouette. The picking key is the same phase on every triangle.
  void fruit(float radius, float aspect, float taper) {
    Vector3 up(0, 1, 0);
    int a = add({}, up, {.5f, 0});
    for (int j = 0; j < 2; ++j) {
      for (int i = 0; i < 5; ++i) {
        float angle = 6.2831853f * i / 5;
        Vector3 radial(cosf(angle), 0, sinf(angle));
        auto n = (radial + up * (j ? -.45f : .45f)).normalized();
        add((radial * (j ? .85f : taper) - up * ((j ? 1.45f : .55f) * aspect)) *
                radius,
            n, {i * .2f, j ? .75f : .25f});
      }
    }
    int pole = add(-up * (2 * radius * aspect), -up, {.5f, 1});
    for (int i = 0; i < 5; ++i) {
      int v = a + 1 + i, w = a + 1 + (i + 1) % 5;
      mesh.tri(a, v, w);
      mesh.tri(v, v + 5, w);
      mesh.tri(w, v + 5, w + 5);
      mesh.tri(pole, w + 5, v + 5);
    }
  }
};
} // namespace flora
