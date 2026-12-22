#pragma once
#include <algorithm>
#include <bit>
#include <cmath>
#include <godot_cpp/classes/json.hpp>
#include <map>
#include <optional>
#include <stdexcept>
#include <vector>

namespace fauna {
using D = godot::Dictionary;
using A = godot::Array;
using S = godot::String;
using V = godot::Variant;
using P = godot::Vector2;
using Point = std::optional<P>;
inline D dict(std::initializer_list<std::pair<S, V>> pairs) {
  D d;
  for (auto &[k, v] : pairs)
    d[k] = v;
  return d;
}
inline D obj(V v) { return v.get_type() == V::DICTIONARY ? D(v) : D(); }
inline A arr(V v) { return v.get_type() == V::ARRAY ? A(v) : A(); }
inline D sub(const D &d, S key) { return obj(d.get(key, {})); }
inline A list(const D &d, S key) { return arr(d.get(key, {})); }
inline float val(const D &d, S k, float fallback = 0) {
  return d.get(k, fallback);
}
inline S str(const D &d, S k, S fallback = "") { return d.get(k, fallback); }
inline V nilid(int id) { return id ? V(id) : V(); }
inline float bound(float n) { return std::clamp(n, 0.f, 100.f); }
inline void check(bool ok, const char *msg) {
  if (!ok)
    throw std::runtime_error(msg);
}
inline P point(V v) {
  A a = arr(v);
  check(a.size() == 2, "expected a point");
  return P(float(a[0]), float(a[1]));
}
inline V pair(Point p) { return p ? V(A::make(p->x, p->y)) : V(); }
struct Rng {
  uint64_t state = 0, inc = 0;
  uint32_t next() {
    uint64_t prev = state;
    state = prev * 6364136223846793005ULL + inc;
    return std::rotr(uint32_t(((prev >> 18) ^ prev) >> 27), int(prev >> 59));
  }
  void seed(uint64_t n) {
    state = n;
    inc = 11634580027462260723ULL;
    auto word = [&]() {
      next();
      return std::rotr(uint32_t(((state >> 18) ^ state) >> 27),
                       int(state >> 59));
    };
    auto wide = [&]() {
      uint64_t low = word();
      return low | (uint64_t(word()) << 32);
    };
    auto start = wide();
    inc = wide() | 1;
    state = start + inc;
    next();
  }
  float unit() { return float(next() >> 8) * 0x1p-24f; }
  uint32_t below(uint32_t n) { return (uint64_t(next()) * n) >> 32; }
  float range(float lo, float hi) {
    return hi <= lo ? lo : lo + float(next() >> 9) * 0x1p-23f * (hi - lo);
  }
};
struct Agent {
  int id = 0, mother = 0, alpha = 0, prey = 0, seat = 0, index = 0;
  int64_t group = 0;
  bool scheduled = false, failed = false, engaged = false, limping = false;
  float age = 0, radius = 0, hp = 0, fear = 0, time = 0, avoid = 0, breath = 0,
        bite = 0, habit = 0, speed = 0, measured = 0, panic = 0;
  int scares = 0;
  bool running = false;
  std::map<int, float> watching;
  std::vector<std::pair<P, float>> spots;
  P pos, home, heading = P(1, 0);
  Point threat, goal, target, gaze, blocked;
  Rng rng;
  S species, role = "Member", act, node, anim = "idle", gait = "Still";
  D sp, diet, traits, needs, known,
      player = dict({{"trust", 0.}, {"hostility", 0.}}), learning;
  A quirks;
  V name, faction, way;
  D stage() const;
  V doing() const;
  D row() const;
  D report() const;
  void hurt(float amount, Point from);
  void learn(S activity, bool good = true, S category = "Activity");
  void practise(S key);
  void update_skills(float hours);
  std::vector<S> fright;
  float started_health = 0, danger = 0;
  int kills = 0;
  void relation(int other, S event);
  void clear() {
    act = node = "";
    index = 0;
    time = 0;
    goal.reset();
    prey = 0;
  }
  void change(S k, float delta) { needs[k] = bound(val(needs, k) + delta); }
  S activity() const {
    return hp <= 0            ? "dead"
           : !node.is_empty() ? "react"
           : act.is_empty()   ? "choose"
                              : act;
  }
};
struct Site {
  S kind;
  P p;
  float radius;
};
struct Simulation {
  std::map<int, Agent> agents;
  std::map<S, D> species;
  std::map<std::pair<int, int>, S> stances, forced;
  struct Faction {
    int id;
    std::vector<int> members;
    float age = 0, review = 0;
    V way;
    bool attacks = false;
  };
  std::vector<Faction> factions;
  int next_faction = 0;
  void update_factions(float hours);
  std::vector<Site> sites;
  struct Mark {
    P p;
    float time;
    S species, meaning;
  };
  std::vector<Mark> marks;
  unsigned tick = 0;
  int next = 1;
  float hour = 8, period = 50, elapsed = 0;
  D frame;
  A events;
  D dispatch(const D &request);
  D load(const D &request);
  D spawn(const D &request);
  D step(D input);
  D sandbox(D scenario) const;
  D scores(Agent &a);
  void think(Agent &a, float dt);
  void move(Agent &a, float dt);
  void react(Agent &a, A choices);
  Point nearest(const Agent &a, S kind) const;
  int victim(const Agent &a) const;
  Agent &get(int id) {
    check(agents.contains(id), "unknown agent");
    return agents.at(id);
  }
};
} // namespace fauna
