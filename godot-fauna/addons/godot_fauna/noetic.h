#pragma once
#include <stdint.h>

// Shared deterministic primitives for Noetic hosts. No Godot or OS dependencies.
namespace fauna {
struct Rng {
  uint64_t state = 0, inc = 0;
  static uint32_t rotate(uint32_t v, unsigned n) {
    return (v >> n) | (v << ((32u - n) & 31u));
  }
  uint32_t next() {
    uint64_t prev = state;
    state = prev * 6364136223846793005ULL + inc;
    return rotate(uint32_t(((prev >> 18) ^ prev) >> 27), int(prev >> 59));
  }
  void seed(uint64_t n) {
    state = n;
    inc = 11634580027462260723ULL;
    auto word = [&]() {
      next();
      return rotate(uint32_t(((state >> 18) ^ state) >> 27),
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

enum class Factor : uint8_t {
  Safety, Fight, Fatigue, Fear, Calm, Curiosity, Boredom, Accelerating, FastStart, Step,
  Company, Hunger, Energy, Social, Appetite, Thirst, Mark, Linear, Other
};
template <class Name> inline Factor factor(const Name &name) {
  if (name == "Safety") return Factor::Safety;
  if (name == "Fight") return Factor::Fight;
  if (name == "Fatigue") return Factor::Fatigue;
  if (name == "Fear") return Factor::Fear;
  if (name == "Calm") return Factor::Calm;
  if (name == "Curiosity") return Factor::Curiosity;
  if (name == "Boredom") return Factor::Boredom;
  if (name == "Accelerating") return Factor::Accelerating;
  if (name == "FastStart") return Factor::FastStart;
  if (name == "Step") return Factor::Step;
  if (name == "Company") return Factor::Company;
  if (name == "Hunger") return Factor::Hunger;
  if (name == "Energy") return Factor::Energy;
  if (name == "Social") return Factor::Social;
  if (name == "Appetite") return Factor::Appetite;
  if (name == "Thirst") return Factor::Thirst;
  if (name == "Mark") return Factor::Mark;
  if (name == "Linear") return Factor::Linear;
  return Factor::Other;
}

// Personality, circadian cycle, need and response curve. The host applies
// learning, quirks and the random sample after eligibility has been checked.
template <class Trait, class Root>
inline float utility(Factor need, Factor curve, float x, float fear, bool awake,
                     bool limping, float weight, Trait trait, Root root) {
  if (need == Factor::Safety)
    x = 100 - x;
  if (need == Factor::Fight && x < 70)
    x = 0;
  if (need == Factor::Fatigue)
    x += (awake ? 0 : 55) + (limping ? 35 : 0);
  if (need == Factor::Fear)
    x = 25 + .8f * fear;
  if (need == Factor::Calm)
    x = .55f * (100 - fear);
  if (need == Factor::Curiosity)
    x = 20 + trait(Factor::Curiosity) * .6f;
  if (need == Factor::Boredom)
    x = 30 + trait(Factor::Energy) * .2f;
  x /= 100;
  if (curve == Factor::Accelerating)
    x *= x;
  else if (curve == Factor::FastStart)
    x = root(x);
  else if (curve == Factor::Step)
    x = x < .6f ? 0 : 1;
  x *= weight * (awake ? 1.f : need == Factor::Fatigue ? 1.6f : .35f);
  if (need == Factor::Fatigue || need == Factor::Company || need == Factor::Hunger) {
    auto key = need == Factor::Fatigue ? Factor::Energy
               : need == Factor::Company ? Factor::Social : Factor::Appetite;
    x *= 1 + (need == Factor::Fatigue ? -.3f : .3f) * (trait(key) - 50) / 50;
  }
  return x;
}

inline float fear_step(float value, float trait, float best, float dt,
                       bool scared, bool safe) {
  float fear = trait / 100;
  float v = value + best * (.4f + fear * 1.2f) * 60 * dt * (scared ? 1.2f : 1.f)
                  - 8 * (.5f + (1 - fear)) * (safe ? 1.5f : 1.f) * dt;
  return v < 0 ? 0 : v > 100 ? 100 : v;
}
} // namespace fauna
