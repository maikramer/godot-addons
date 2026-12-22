#include "layout.hpp"
namespace fence {
void Layout::gate(const Post &a, const Post &b, V d, V z, bool collide) {
  V start = a.p + d * (a.section.width / 2 + .02f);
  V end = b.p - d * (b.section.width / 2 + .02f);
  float length = (end - start).dot(d), stile = s.board.width * 1.25f;
  if (length <= 2 * stile + .08f)
    throw std::invalid_argument("Gate too narrow for its stiles");
  pivot = row(start);
  start.y = end.y = std::max(a.p.y, b.p.y);
  if (collide)
    box((start + end) * .5f + up * s.height * .5f, d,
        {length, s.height - .20f, .2f});
  auto at = [&](float x, float y) { return start + d * x + up * y; };
  float lo = .12f, hi = s.height - .12f;
  for (float x : {stile / 2, length - stile / 2})
    part(0, start.y, true).beam(at(x, lo), at(x, hi), d, {stile, .11});
  float inner = length - 2 * stile - .04f;
  int count =
      s.boards ? s.boards : std::max(1, int(inner / (s.board.width + s.gap)));
  float pitch = inner / count;
  for (int i = 0; i < count; i++) {
    float x = stile + .02f + pitch * (i + .5f);
    Shape plank = s.board;
    plank.width = std::min(plank.width, std::max(.02f, pitch - s.gap));
    part(0, start.y, true).beam(at(x, lo), at(x, hi + jitter(.015)), d, plank);
  }
  V front = z * (s.board.depth + s.rail.depth) * .5f;
  for (float y : {lo + .08f, hi - .08f}) {
    part(0, start.y, true)
        .beam(at(stile, y) + front, at(length - stile, y) + front, up, s.rail);
    auto &metal = part(2, start.y, true);
    metal.beam(at(-.04, y) + z * .123f, at(length * .24f, y) + z * .123f, up,
               {.065, .018});
    metal.beam(at(0, y - .085f) + z * .12f, at(0, y + .085f) + z * .12f, d,
               {.065, .065, 8});
    part(2, start.y)
        .beam(at(-.105, y) + z * .118f, at(0, y) + z * .118f, up, {.07, .028});
    for (float x : {.05f, .14f, length * .21f})
      metal.beam(at(x, y) + z * .13f, at(x, y) + z * .145f, d, {.025, .025, 6});
  }
  part(0, start.y, true)
      .beam(at(stile, lo + .14f) + front, at(length - stile, hi - .14f) + front,
            up, s.rail);
  part(2, start.y, true)
      .beam(at(length - .24, s.height * .55f) + z * .08,
            at(length + .07, s.height * .55f) + z * .08, up, {.05, .04});
}
void Layout::weave(V a, V b, V d, V z, float width) {
  int columns = std::max(1, int(ceilf(width / .48f)));
  for (int i = 1; i < columns; ++i) {
    V p = a.lerp(b, float(i) / columns);
    part(0, p.y).beam(p - up * .16, p + up * s.height, d, {.062, .062, 7});
  }
  for (int j = 0; j < 18; ++j) {
    auto point = [&](float t) {
      return a.lerp(b, t) + up * (s.height * (j + 1) / 19) +
             z * (.049f * cosf(pi * (columns * t + j)));
    };
    auto &rod = part(1, a.y);
    for (int i = 0; i < columns * 4; ++i)
      rod.beam(point(float(i) / (columns * 4)),
               point(float(i + 1) / (columns * 4)), up, {.034, .034, 5});
  }
}
void Layout::lattice(V a, V b, V d, V z, float width) {
  float low = s.height * s.levels.front(),
        height = s.height * s.levels.back() - low;
  for (int sign : {-1, 1}) {
    for (float i = -height + .22f; i < width; i += .22f) {
      auto point = [&](float x) {
        float y = x - i;
        return a.lerp(b, x / width) + up * (low + (sign > 0 ? y : height - y)) +
               z * (.013f * sign);
      };
      float x = std::max(0.f, i), y = std::min(width, i + height);
      if (y - x > .025f)
        part(0, a.y).beam(point(x), point(y), up, {.055, .024, 0, .14});
    }
  }
}
void Layout::span(const Post &a, const Post &b, bool collide) {
  V delta = flat(b.p - a.p), d = delta.normalized(), z = d.cross(up);
  if (s.kind == "gate")
    return gate(a, b, d, z, collide);
  float h = (a.h + b.h) * .5f;
  if (collide)
    box((a.p + b.p) * .5f + up * h * .5f, d,
        {delta.length(), std::max(a.h, b.h) + fabsf(a.p.y - b.p.y) + .02f,
         std::max({.2f, a.section.depth, b.section.depth})});
  V start = a.p + d * a.section.width * .5f,
    end = b.p - d * b.section.width * .5f;
  float width = (end - start).dot(d);
  if (width <= .01f)
    return;
  if (s.kind == "wattle")
    return weave(start, end, d, z, width);
  bool stakes = s.kind == "palisade";
  for (int i = 0; i < s.rails; ++i) {
    float level = s.fraction(i);
    V from = a.p.lerp(a.tip, level), to = b.p.lerp(b.tip, level);
    if (s.kind == "rope") {
      from += d * a.section.width * .36f;
      to -= d * b.section.width * .36f;
      float sag = .11f * start.distance_to(end);
      int index = ropes.size();
      ropes.append(Array::make(row(from), row(to), sag));
      auto p = [&](float u) {
        return from.lerp(to, u) - up * sag * sinf(pi * u);
      };
      auto &rope = part(1, a.p.y);
      for (int j = 0; j < 24; ++j) {
        float u = j / 24.f, v = (j + 1) / 24.f;
        rope.beam(p(u), p(v), z, {.038, .038, 6}, 1, 1, index, u, v);
      }
      for (V anchor : {from, to})
        rope.beam(anchor - up * .04f, anchor + up * .04f, d, {.095, .095, 8});
    } else {
      V offset = stakes ? -z * (s.rail.depth + s.board.depth) * .5f : V();
      part(0, a.p.y).beam(from + offset, to + offset, up, s.rail);
    }
  }
  if (s.kind == "lattice")
    return lattice(start, end, d, z, width);
  if (s.kind == "crossbuck") {
    for (int i : {-1, 1}) {
      V off = z * (i * s.rail.depth * .55f);
      part(0, a.p.y).beam(start + off + up * s.height * (i > 0 ? .2f : .88f),
                          end + off + up * s.height * (i < 0 ? .2f : .88f), up,
                          s.rail);
    }
  }
  if (!(stakes || s.kind == "plank" || s.kind == "picket") ||
      width < s.board.width)
    return;
  int count = (!stakes && s.boards)
                  ? s.boards
                  : std::max(1, int(width / (s.board.width + s.gap)));
  for (int i = 0; i < count; ++i) {
    Shape board = s.board;
    board.width = std::clamp(board.width * (1 + jitter(.08)), .02f,
                             std::max(.02f, width / count - s.gap));
    V p = start.lerp(end, (i + .5f) / count);
    if (!stakes)
      p += z * (s.rail.depth + board.depth) * .5f;
    auto &m = part(0, p.y);
    V tip = p + up * std::lerp(s.low, s.high, .5f + jitter(.5f)) +
            d * jitter(.012f);
    bool point = stakes || s.kind == "picket";
    V shoulder = tip - up * std::min((tip.y - p.y) * .4f,
                                     board.width * (point ? .94f : .18f));
    m.beam(p + up * (stakes ? -.35f : .03f), shoulder, d, board);
    m.beam(shoulder, tip, d, board, point ? .025f : .74f);
    if (!stakes)
      for (int rail = 0; rail < s.rails; ++rail) {
        V nail = p + up * h * s.fraction(rail) + z * board.depth * .49f;
        if (nail.y < shoulder.y)
          part(2, p.y).beam(nail, nail + z * .008f, d, {.016, .016, 6});
      }
  }
  if (s.kind == "plank")
    part(0, a.p.y).beam(start + up * 1.24f, end + up * 1.24f, up, {.055, .16});
}
} // namespace fence
