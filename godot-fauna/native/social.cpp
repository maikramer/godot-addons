#include "simulation.hpp"
#include <set>
namespace fauna {
void Agent::practise(S key) {
  D practice = sub(learning, "practice");
  practice[key] = val(practice, key) + 1;
}
void Agent::learn(S key, bool good, S category) {
  if (bool(learning.get("locked", false)))
    return;
  D spec = sub(sp, "learning"), what = dict({{category, key}});
  A shifts = list(learning, "shifts"), events = list(learning, "events");
  events.push_back(dict({{"what", what}, {"good", good}, {"age_h", age}}));
  while (events.size() > 20)
    events.remove_at(0);
  float limit =
      std::max(0.f, val(sub(spec, "bounds"), key, val(spec, "max_shift", .5f)));
  float delta = val(spec, "rate", .05f) * (good ? 1 : -1);
  for (int i = 0; i < shifts.size(); i++) {
    A item = arr(shifts[i]);
    if (item.size() == 2 && str(obj(item[0]), category) == key) {
      item[1] = std::clamp(float(item[1]) + delta, -limit, limit);
      return;
    }
  }
  shifts.push_back(A::make(what, std::clamp(delta, -limit, limit)));
}
void Agent::update_skills(float hours) {
  if (bool(learning.get("locked", false)))
    return;
  D spec = sub(sp, "learning"), abilities = sub(spec, "abilities"),
    unlocked = sub(learning, "unlocked");
  A names = abilities.keys(), stages = list(sp, "stages");
  for (int j = 0; j < names.size(); j++) {
    S key = names[j];
    D ability = sub(abilities, key), condition = sub(ability, "unlock");
    bool instinct = list(learning, "instincts").has(key);
    float ease = instinct ? .5f : 1.f;
    if (!unlocked.has(key)) {
      bool met = age >= ease * val(condition, "LivedH", INFINITY) ||
                 val(learning, "frights_survived") >=
                     ease * val(condition, "Frights", INFINITY) ||
                 val(learning, "fights_won") >=
                     ease * val(condition, "FightsWon", INFINITY);
      if (instinct && ability.get("unlock", {}) == V("Taught") &&
          val(learning, "frights_survived") >= 1)
        met = true;
      for (int i = 0; i < stages.size(); i++) {
        D entry = obj(stages[i]);
        if (str(condition, "Stage") == str(entry, "name"))
          met = true;
        if (entry["until_h"].get_type() == V::NIL ||
            age < val(entry, "until_h"))
          break;
      }
      if (met)
        unlocked[key] = "Experience";
    }
    if (unlocked.has(key) &&
        val(sub(learning, "practice"), key) >= val(ability, "train_reps", 1)) {
      A trained = list(ability, "trains_into");
      for (int i = 0; i < trained.size(); i++)
        if (!unlocked.has(trained[i]))
          unlocked[trained[i]] = "Trained";
    }
  }
  A shifts = list(learning, "shifts");
  for (int j = shifts.size() - 1; j >= 0; j--) {
    A entry = arr(shifts[j]);
    if (entry.size() != 2)
      continue;
    float value = float(entry[1]) *
                  std::max(0.f, 1 - val(spec, "forget_per_h", .01f) * hours);
    entry[1] = value;
    if (std::abs(value) < .0001f)
      shifts.remove_at(j);
  }
}
void Simulation::update_factions(float hours) {
  std::set<int> free;
  for (auto &[id, a] : agents)
    if (a.hp > 0 && a.sp.has("social"))
      free.insert(id);
  if (free.empty() && factions.empty())
    return;
  auto trust = [&](int x, int y) {
    return val(sub(get(x).known, S::num_int64(y)), "trust");
  };
  auto mutual = [&](int x, int y, float threshold) {
    return get(x).species == get(y).species && trust(x, y) >= threshold &&
           trust(y, x) >= threshold;
  };
  auto leader = [&](const Faction &f) {
    int best = 0;
    float peak = -1;
    for (int x : f.members) {
      float sum = 0;
      for (int y : f.members)
        if (y != x)
          sum += trust(y, x);
      if (sum > peak) {
        best = x;
        peak = sum;
      }
    }
    return best;
  };
  for (auto &f : factions) {
    std::erase_if(f.members, [&](int m) { return !free.contains(m); });
    int chief = leader(f);
    std::erase_if(f.members,
                  [&](int m) { return m != chief && trust(m, chief) < 15; });
    for (int m : f.members)
      free.erase(m);
  }
  for (auto i = factions.begin(); i != factions.end(); ++i) {
    for (auto j = i + 1; j != factions.end();) {
      if (!i->members.empty() && !j->members.empty() &&
          mutual(leader(*i), leader(*j), 70)) {
        i->members.insert(i->members.end(), j->members.begin(),
                          j->members.end());
        j = factions.erase(j);
      } else
        ++j;
    }
  }
  while (!free.empty()) {
    int id = *free.begin();
    free.erase(id);
    Faction *target = nullptr;
    float peak = -1;
    for (auto &f : factions) {
      float sum = 0;
      bool can_join = false;
      for (int other : f.members) {
        sum += trust(id, other);
        can_join |= mutual(id, other, 40);
      }
      if (can_join && sum > peak) {
        target = &f;
        peak = sum;
      }
    }
    if (target) {
      target->members.push_back(id);
      continue;
    }
    std::vector<int> group{id};
    for (int other : free) {
      if (std::any_of(group.begin(), group.end(),
                      [&](int member) { return mutual(member, other, 40); }))
        group.push_back(other);
    }
    if (group.size() > 1) {
      for (int member : group)
        free.erase(member);
      Faction f{};
      f.id = next_faction++;
      f.members = std::move(group);
      factions.push_back(std::move(f));
    }
  }
  std::erase_if(factions,
                [](const Faction &f) { return f.members.size() < 2; });
  for (auto &[id, a] : agents) {
    a.faction = V();
    a.way = V();
  }
  for (auto &f : factions) {
    std::sort(f.members.begin(), f.members.end());
    f.age += hours;
    D social = sub(get(f.members.front()).sp, "social");
    if (f.age >= val(social, "settle_h", 48) && f.age >= f.review) {
      float scarcity = 0, violence = 0, openness = 0;
      int count = 0;
      for (int m : f.members) {
        Agent &a = get(m);
        scarcity += (val(a.needs, "Hunger") + val(a.needs, "Resources")) * .5f;
        violence += a.kills;
        A names = a.known.keys();
        for (int j = 0; j < names.size(); j++) {
          if (std::binary_search(f.members.begin(), f.members.end(),
                                 int(S(names[j]).to_int())))
            continue;
          D r = obj(a.known[names[j]]);
          openness += val(r, "trust") - val(r, "hostility");
          count++;
        }
      }
      A ways = list(social, "ways");
      f.way = V();
      f.attacks = false;
      for (int j = 0; j < ways.size(); j++) {
        D way = obj(ways[j]), when = sub(way, "when");
        auto fits = [&](S key, float measure) {
          return val(when, S("min_") + key, -INFINITY) <= measure &&
                 measure <= val(when, S("max_") + key, INFINITY);
        };
        if (fits("scarcity", scarcity / f.members.size()) &&
            fits("violence", violence / f.members.size()) &&
            fits("openness", openness / std::max(count, 1))) {
          f.way = way["name"];
          f.attacks = str(way, "outsiders") == "Attack";
          break;
        }
      }
      f.review = f.age + 24;
    }
    for (int id : f.members) {
      get(id).faction = f.id;
      get(id).way = f.way;
    }
  }
  stances.clear();
  for (auto &x : factions)
    for (auto &y : factions)
      if (x.id < y.id) {
        float sum = 0;
        int count = 0;
        auto add = [&](int a, int b) {
          D rel = sub(get(a).known, S::num_int64(b));
          if (!rel.is_empty()) {
            sum += val(rel, "trust") - val(rel, "hostility");
            count++;
          }
        };
        for (int a : x.members)
          for (int b : y.members) {
            add(a, b);
            add(b, a);
          }
        float mean = sum / std::max(1, count);
        stances[{x.id, y.id}] = x.attacks || y.attacks || mean < -30 ? "Hostile"
                                : mean > 30 ? "Ally"
                                            : "Neutral";
      }
}
} // namespace fauna
