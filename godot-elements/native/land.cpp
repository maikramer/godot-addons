#include "environment.hpp"
#include "scatter.hpp"
#include <cstring>
#include <godot_cpp/variant/utility_functions.hpp>
namespace elements {
namespace {
#include "stones.dat.inc"
V hash33(V cell) {
  auto init = [](int v) { return uint32_t(v & 4095) * 1664525u + 1013904223u; };
  uint32_t x = init(cell.x), y = init(cell.y), z = init(cell.z);
  auto scramble = [&]() {
    x += y * z;
    y += z * x;
    z += x * y;
  };
  scramble();
  x ^= x >> 16;
  y ^= y >> 16;
  z ^= z >> 16;
  scramble();
  return V(x >> 8, y >> 8, z >> 8) / 16777216.f;
}
// Match the four staggered rain layers used for the surface normal.
P ripples(P p, float time, float rain) {
  P offset;
  constexpr float phase[] = {1, 1.1f, 1.3f, 1.4f};
  for (int i = 0; i < 4; i++) {
    float weight = unit(4 * rain - i);
    if (weight <= 0)
      break;
    P uv = p / .4f + P(.37f, .23f) * i, cell = uv.floor();
    V h = hash33(V(cell.x, cell.y, i));
    P centre = cell + P(.5, .5) + (P(h.x, h.y) - P(.5, .5)) * .25f;
    P d = (uv - centre) * .4f;
    float dist = d.length(), x = 1 - dist / .2f;
    if (x <= 0)
      continue;
    float drop = std::fmod(time * phase[i] + h.z, 1.f);
    float ring = unit(.2f + weight * .8f - drop) * x *
                 std::sin(std::clamp((drop - 1 + x) * 9, 0.f, 3.f) * float(pi));
    offset += d / std::max(dist, 1.e-5f) * (ring * .35f);
  }
  return offset;
}
float perlin(V p) {
  V base = p.floor(), f = p - base;
  float sum = 0;
  auto fade = [](float u) { return u * u * u * (u * (6 * u - 15) + 10); };
  V t{fade(f.x), fade(f.y), fade(f.z)};
  for (int i = 0; i < 8; i++) {
    V offset{float(i & 1), float(i >> 1 & 1), float(i >> 2)};
    V g = (hash33(base + offset) * 2 - V(1, 1, 1) + V(1e-6, 1e-6, 1e-6))
              .normalized();
    sum += g.dot(f - offset) * ((i & 1) ? t.x : 1 - t.x) *
           ((i & 2) ? t.y : 1 - t.y) * ((i & 4) ? t.z : 1 - t.z);
  }
  return sum * 1.1547f;
}
float generate(P p, float cell, float feature, int seed, float ridge) {
  p /= feature;
  float gain = 1, weight = 1, sum = 0, norm = 0, r = 0;
  for (int i = 0; i < 8 && (i == 0 || (2 << i) * cell <= feature); i++) {
    P q = p.rotated(2.39996f * i) * float(1 << i);
    float v = (seed * 2654435761u + i * 1031) & 4095;
    float n = perlin({q.x + v, q.y + v, .5f + i}),
          k = std::max(0.f, 1 - std::abs(n));
    k *= weight * k;
    r += gain * k;
    sum += gain * n;
    norm += gain;
    weight = std::min(1.f, 2 * k);
    gain *= .5;
  }
  return std::lerp(unit(.5 + sum / norm / .66), unit((r / norm - .21) / .71),
                   ridge);
}
// Fit the dispersion symbol on the 27 independent offsets of the symmetric
// 13x13 stencil.
void wave_fit(double dx, A &weights) {
  double matrix[27][28]{}, x[28]{}, mult[27]{};
  for (int r = 1; r <= 160; ++r) {
    double k = sqrt(2.) * pi * r / (160 * dx),
           omega = 9.81 * k + 7.28e-5 * k * k * k;
    double w =
        (k * dx >= 2 * pi / 16 && k * dx <= 2 * pi / 2.5 ? 1. : .05) / omega;
    for (int a = 0; a <= 12; ++a) {
      double kx = k * dx * cos(pi * a / 48), kz = k * dx * sin(pi * a / 48);
      if (kx > pi || kz > pi)
        continue;
      double row[27];
      int i = 0;
      for (int m = 1; m <= 6; ++m)
        for (int n = 0; n <= m; ++n) {
          mult[i] = (n == 0 || n == m) ? 4 : 8;
          row[i] =
              mult[i] *
              ((cos(kx * m) * cos(kz * n) + cos(kx * n) * cos(kz * m)) * .5 -
               1) *
              w;
          ++i;
        }
      for (i = 0; i < 27; ++i) {
        for (int j = 0; j < 27; ++j)
          matrix[i][j] += row[i] * row[j];
        matrix[i][27] += row[i] * omega * w;
      }
    }
  }
  double trace = 0;
  for (int i = 0; i < 27; ++i)
    trace += matrix[i][i];
  for (int i = 0; i < 27; ++i) {
    matrix[i][i] += 1e-9 * trace / 27;
    for (int j = i + 1; j < 27; ++j) {
      double factor = matrix[j][i] / matrix[i][i];
      for (int k = i; k <= 27; ++k)
        matrix[j][k] -= matrix[i][k] * factor;
    }
  }
  for (int i = 26; i >= 0; --i) {
    double v = matrix[i][27];
    for (int j = i + 1; j < 27; ++j)
      v -= x[j + 1] * matrix[i][j];
    x[i + 1] = v / matrix[i][i];
    x[0] -= x[i + 1] * mult[i];
  }
  for (int i = 0; i < 28; i += 4)
    weights.append(A::make(x[i], x[i + 1], x[i + 2], x[i + 3]));
}
const char *types[] = {"Earth", "Gravel", "Stone", "Snow"};
struct Hit {
  const Land::Segment *s = nullptr;
  float distance = 1e5, lateral = 0;
  P point;
  Hit(const std::vector<Land::Segment> &list, P p) {
    for (auto &v : list) {
      P d = v.b - v.a;
      if (d.is_zero_approx())
        continue;
      P center = v.a + d * unit((p - v.a).dot(d) / d.length_squared());
      float edge = p.distance_to(center) - v.width;
      if (edge < distance) {
        s = &v;
        point = center;
        distance = edge;
        lateral = d.normalized().cross(p - center) / v.width;
      }
    }
  }
  Variant info() const {
    if (!s)
      return {};
    D h, surf;
    surf["kind"] = types[s->type];
    surf["coverage"] = smooth(.2, -.2, distance);
    surf["half_width_m"] = s->width;
    surf["rut_depth_m"] = s->rut;
    surf["rut"] = exp(-.5 * pow((fabs(lateral) - .6) / .10, 2));
    h["surface"] = surf;
    h["distance_m"] = distance;
    h["point"] = arr(point);
    return h;
  }
};
} // namespace
bool Land::grid(int n, float cell, P start, const PackedFloat32Array &h,
                const PackedFloat32Array &c) {
  if (n < 2 || n > 2048 || !(cell > 0) || h.size() != 2 * n * n ||
      c.size() != 4 * n * n)
    return false;
  size = n;
  step = cell;
  origin = start;
  heights = h;
  cover = c;
  return true;
}
float Land::sample(P p, int lane) const {
  P q = (p - origin) / step - P(.5, .5);
  q = q.clamp(P(), P(size - 1, size - 1));
  int x = std::min(int(q.x), size - 2), z = std::min(int(q.y), size - 2);
  auto value = [&](int i) {
    return lane == 2 ? cover[4 * i] : heights[2 * i + lane];
  };
  auto row = [&](int j) {
    int i = j * size + x;
    return std::lerp(value(i), value(i + 1), q.x - x);
  };
  return std::lerp(row(z), row(z + 1), q.y - z);
}
PackedByteArray Land::mask(int n, float cell, P start) const {
  PackedFloat32Array out;
  if (n < 2 || n > 2048 || !(cell > 0))
    return {};
  out.resize(n * n * 4);
  float *dest = out.ptrw();
  for (int y = 0; y < n; y++)
    for (int x = 0; x < n; x++) {
      Hit hit(segments, start + P(x + .5, y + .5) * cell);
      *dest++ = hit.distance;
      *dest++ = hit.s ? hit.s->type + hit.s->rut * 2 : 0;
      *dest++ = hit.lateral;
      *dest++ = hit.s ? .5f : 0;
    }
  return out.to_byte_array();
}
D Land::run(const D &q) {
  D result;
  String op = q.get("op", "");
  auto f = [&](const char *k) { return float(val(q, k)); };
  P p(f("x"), f("z"));
  float cell = std::clamp(f("cell"), .001f, 1e4f);
  if (op == "generator")
    result["height"] =
        f("base") + f("relief") * generate(p, cell,
                                           std::max(f("feature"), cell),
                                           f("seed"), f("ridge"));
  else if (op == "paths") {
    std::vector<Segment> next;
    for (Variant raw : A(q.get("routes", A()))) {
      D path = raw;
      A points = path.get("points", A());
      if (points.size() < 2)
        throw std::invalid_argument("Path without segment");
      auto at = [&](int i) {
        auto v = vec(points[i]);
        return P(v.x, v.z);
      };
      int id = A::make("Earth", "Gravel", "Stone", "Snow")
                   .find(path.get("kind", "Earth"));
      if (id < 0)
        throw std::invalid_argument("Invalid surface");
      for (int i = 1; i < points.size(); i++)
        next.push_back({at(i - 1), at(i),
                        float(std::max(.01, val(path, "half_width_m", 1))),
                        float(std::clamp(val(path, "rut_depth_m"), 0., .49)),
                        id, i});
    }
    segments.swap(next);
    result["ok"] = true;
  } else if (op == "nearest")
    result["hit"] = Hit(segments, p).info();
  else if (op == "waves") {
    A weights, band;
    for (int i = 0; i < 3; i++, cell *= 4) {
      wave_fit(cell, weights);
      band.append(pi / (4 * cell));
    }
    result["weights"] = weights;
    result["band"] = band;
  } else if (op == "stamp") {
    P half = pair(q["half"]), start = pair(q["from"]);
    float a = half.x, b = half.y, m = std::min(a, b);
    if (m <= 0 || f("load") <= 0)
      throw std::invalid_argument("Invalid footprint");
    float radius = std::max(2 * cell, .3f * m),
          reach = std::max(a, b) + std::max(radius, .3f) + 2 * cell;
    P lo = ((start.min(p) - P(reach, reach)) / cell).floor(),
      hi = ((start.max(p) + P(reach, reach)) / cell).ceil(), sz = hi - lo;
    float edge = std::max(sz.x, sz.y);
    if (edge > 128)
      throw std::invalid_argument("Long sweep");
    double h = pow((a - b) / (a + b), 2), e = std::min(2.5 * cell / m, .5);
    double carve = a * b / ((a + b) * (1 + 3 * h / (10 + sqrt(4 - 3 * h)))) *
                   (1 - e + .3 * e * e);
    result["rows"] = A::make(
        A::make(start.x, start.y, p.x, p.y),
        A::make(a, b, cos(f("yaw")), sin(f("yaw"))),
        A::make(f("sole"), f("load") / (pi * a * b * 1000), 2 * m, carve),
        A::make(radius, lo.x, lo.y, edge));
  } else if (op == "contact") {
    V c = vec(q["center"]), half = vec(q["half"]);
    A rot = q["rotation"];
    if (rot.size() != 4 || half[half.min_axis_index()] <= 0)
      throw std::invalid_argument("Invalid ellipsoid");
    Basis b(Quaternion(rot[0], rot[1], rot[2], rot[3]));
    Basis m = b;
    for (int i = 0; i < 3; ++i)
      m.set_column(i, m.get_column(i) / (half[i] * half[i]));
    m = m * b.transposed();
    float h = (half * b[1]).length(), prev = f("previous"), dt = f("dt"),
          level = f("level");
    double energy =
        dt > 0 && prev > c.y && c.y - h <= level && level <= prev + h
            ? std::min(2., pow((prev - c.y) / dt, 2) / 19.62)
            : 0;
    result["rows"] =
        A::make(A::make(c.x, c.y, c.z, half[half.max_axis_index()]),
                A::make(m[0][0], m[0][1], m[0][2], m[1][1]),
                A::make(m[1][2], m[2][2], energy, 0.));
  } else if (op == "rock") {
    if (stones.is_empty()) {
      PackedByteArray bytes;
      bytes.resize(sizeof(stones_dat));
      memcpy(bytes.ptrw(), stones_dat, sizeof(stones_dat));
      stones = UtilityFunctions::bytes_to_var(bytes);
    }
    int shape = int(std::fmod(std::max(f("shape"), 0.f), 12.f));
    return D(stones[shape + (bool(q.get("near", false)) ? 12 : 0)])
        .duplicate(true);
  } else if (op == "material") {
    V n = vec(q["normal"]), color = vec(q["color"]);
    double rough = f("roughness"), metal = f("metallic"),
           pool = unit(f("pool")), wet = std::max(double(f("wet")), pool),
           soaked = unit(wet), drenched = unit((wet - 1) / .4),
           phi = unit((rough - .5) / .4) * (1 - metal);
    double snow = unit(f("snow")), threshold = .85 - .6 * snow;
    snow *= smooth(threshold, threshold + .2, n.y);
    V filmed = color * (.9341 * .528) / (V(1, 1, 1) - color * .472);
    color = color.lerp(filmed, soaked * phi).lerp(color * .3, drenched * phi);
    rough *= 1 - .4 * soaked * phi;
    rough = std::lerp(rough, std::min(.1, rough),
                      (1 - phi) * soaked + phi * drenched);
    result["color"] = arr(color.lerp(V(.80, .83, .88), snow));
    result["roughness"] = std::lerp(std::lerp(rough, .02, pool), .9, snow);
    result["metallic"] = metal * (1 - snow);
    constexpr float water = .35355339f;
    result["reflectance"] =
        arr(V(.5, .5, .5).lerp(V(water, water, water), pool));
    if (pool > 0) {
      auto offset = ripples(p, f("time"), f("rain"));
      n = n.lerp(V(offset.x, 1, offset.y), pool).normalized();
    }
    result["normal"] = arr(n);
  } else {
    if (!size)
      throw std::invalid_argument("No height field");
    auto inside = [&](P a) {
      P x = (a - origin) / step;
      return x.x >= 0 && x.y >= 0 && x.x < size && x.y < size;
    };
    auto normal = [&](P a) {
      P x(step, 0), y(0, step);
      return V(sample(a - x) - sample(a + x), 2 * step,
               sample(a - y) - sample(a + y))
          .normalized();
    };
    if (op == "scatter") {
      result["rocks"] = rocks::scatter(*this, q, p, inside, normal, [&](P a) {
        return Hit(segments, a).distance;
      });
    } else if (op == "ray") {
      V a = vec(q["origin"]), d = vec(q["dir"]);
      result["hit"] = Variant();
      float end = std::abs(d.y) > 1e-6 ? fabsf((f("high") - f("low")) / d.y)
                                       : size * step * 2;
      auto gap = [&](float t) {
        V b = a + d * t;
        return b.y - sample({b.x, b.z});
      };
      float dt = step * .45f;
      for (float t = 0; t <= std::min(end, dt * 65536); t += dt) {
        V b = a + d * t;
        if (!inside({b.x, b.z}) || gap(t) > 0)
          continue;
        float lo = std::max(0.f, t - dt), hi = t;
        for (int i = 0; i < 16; i++) {
          float mid = (lo + hi) / 2;
          if (gap(mid) > 0)
            lo = mid;
          else
            hi = mid;
        }
        result["hit"] = arr(a + d * hi);
        break;
      }
    } else if (op == "voxel") {
      P g = (p - origin) / step - P(.5, .5), b = g.floor(), w = g - b;
      auto index = [&](int dx, int dz) {
        return std::clamp(int(b.y) + dz, 0, size - 1) * size +
               std::clamp(int(b.x) + dx, 0, size - 1);
      };
      auto tap = [&](int x, int z) { return heights[2 * index(x, z)]; };
      auto depth = [&](int x, int z) { return cover[4 * index(x, z)]; };
      auto slope = [&](auto at) {
        return P(std::lerp(at(1, 0) - at(0, 0), at(1, 1) - at(0, 1), w.y),
                 std::lerp(at(0, 1) - at(0, 0), at(1, 1) - at(1, 0), w.x)) /
               step;
      };
      auto [lo, hi] = std::minmax({tap(0, 0), tap(0, 1), tap(1, 0), tap(1, 1)});
      bool cliff = hi - lo > step;
      float top = cliff ? tap(w.x >= .5, w.y >= .5) : sample(p);
      float snow = cliff ? depth(w.x >= .5, w.y >= .5) : sample(p, 2);
      float above = f("y") - top - snow, below = top - step - f("y"),
            sdf = std::max(above, below);
      P gradient = above >= below ? -(slope(tap) + slope(depth)) : slope(tap);
      result["sdf"] = std::min(sdf, f("base"));
      result["gradient"] =
          sdf < f("base")
              ? arr(V(gradient.x, above >= below ? 1 : -1, gradient.y))
              : A(q["gradient"]);
    } else if (op == "ground") {
      if (!inside(p))
        return result;
      P half = pair(q["half"]);
      double b = std::max(.002, 2. * std::min(half.x, half.y)),
             load = std::max(0.f, f("load")) /
                    std::max(.001, pi * half.x * half.y * 1000);
      V n = normal(p);
      double slope = acos(unit(n.y)) / rad, sediment = sample(p, 1);
      auto sink = [&](double c, double phi, double exp) {
        return std::clamp(pow(load / (c / b + phi), 1 / exp), 1e-6, .3);
      };
      double soil = exp(std::lerp(log(sink(5.27, 1515.04, .7)),
                                  log(sink(.77, 51.91, .5)), unit(f("wet"))));
      double rock = smooth(35, 45, slope), sand = smooth(.3, .7, sediment) *
                                                  (1 - smooth(26, 30, slope)) *
                                                  (1 - rock);
      double depth =
          std::lerp(soil, sink(.99, 1528.43, 1.1), sand) * (1 - rock);
      if (f("snow") > .01)
        depth = std::min(sink(4.37, 196.72, 1.6),
                         f("snow") * unit(1 - f("density") / 500));
      result["height"] = sample(p);
      P grid = (p - origin) / step - P(.5, .5), cell = grid.floor(),
        w = grid - cell;
      auto at = [&](int x, int z) {
        return heights[2 * (std::clamp(int(cell.y) + z, 0, size - 1) * size +
                            std::clamp(int(cell.x) + x, 0, size - 1))];
      };
      result["drawn"] = w.x + w.y <= 1
                            ? at(0, 0) + w.x * (at(1, 0) - at(0, 0)) +
                                  w.y * (at(0, 1) - at(0, 0))
                            : at(1, 1) + (1 - w.x) * (at(0, 1) - at(1, 1)) +
                                  (1 - w.y) * (at(1, 0) - at(1, 1));
      result["normal"] = arr(n);
      result["slope"] = slope;
      result["sediment"] = sediment;
      result["sinkage"] = depth;
      result["path"] = Hit(segments, p).info();
    } else
      throw std::invalid_argument("Unknown terrain operation");
  }
  return result;
}
} // namespace elements
