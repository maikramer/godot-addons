#include "simulation.hpp"
namespace fauna {
D Agent::stage() const {
  auto stages = list(sp, "stages");
  for (int i = 0; i < stages.size(); i++) {
    D entry = obj(stages[i]);
    if (entry["until_h"].get_type() == V::NIL || age < val(entry, "until_h"))
      return entry;
  }
  return {};
}
V Agent::doing() const {
  if (hp <= 0)
    return "Dead";
  if (!node.is_empty())
    return dict({{"Reacting", dict({{"node", node}})}});
  if (!act.is_empty())
    return dict({{"Activity", dict({{"name", act}, {"step", index}})}});
  return "Choosing";
}
D Agent::row() const {
  return dict({{"id", id},
               {"group", group},
               {"alpha", nilid(alpha)},
               {"role", role},
               {"prey", nilid(prey)},
               {"threat", pair(threat)},
               {"goal", pair(goal)},
               {"breath", 1 - std::max(0.f, breath - 5) / 16},
               {"stalking", prey && gait == "Walk"},
               {"avoid_left", avoid},
               {"thirst", needs["Thirst"]},
               {"fatigue", needs["Fatigue"]},
               {"target", pair(target)},
               {"gaze", pair(gaze)},
               {"gait", gait},
               {"speed", speed},
               {"activity", activity()},
               {"anim", hp <= 0           ? S("death")
                        : node.is_empty() ? anim
                                          : node},
               {"health", hp},
               {"fear", fear},
               {"hunger", needs["Hunger"]},
               {"stage", stage().get("name", {})}});
}
D Agent::report() const {
  D detail = dict({{"group", group},
                   {"role", role},
                   {"alpha", nilid(alpha)},
                   {"mother", nilid(mother)},
                   {"stage", stage().get("name", {})},
                   {"age_h", age},
                   {"faction", faction},
                   {"way", way},
                   {"player", player},
                   {"known", known},
                   {"limping", limping},
                   {"quirks", quirks},
                   {"learning", learning},
                   {"prey", nilid(prey)},
                   {"traits", traits}});
  return dict({{"id", id},
               {"health", hp},
               {"fear", fear},
               {"needs", needs},
               {"doing", doing()},
               {"habituation", habit},
               {"scare_spots", scares},
               {"detail", detail}})
      .duplicate(true);
}
void Agent::hurt(float amount, Point from) {
  if (hp <= 0 || amount <= 0)
    return;
  if (from)
    threat = from;
  hp = std::max(0.f, hp - amount);
  D health = sub(sp, "health");
  limping = hp < val(health, "max") * val(health, "limp_below");
  fear = bound(fear + 2 * amount * (1 - val(health, "pain_resist")));
  if (hp == 0) {
    clear();
    target.reset();
    gait = "Still";
    speed = 0;
  }
}
void Agent::relation(int other, S event) {
  float trust = 0, hostility = 0;
  if (event == "Fed") {
    trust = 10;
    hostility = -5;
  } else if (event == "Talked") {
    trust = 4;
    hostility = -2;
  } else if (event == "Traded") {
    trust = 8;
    hostility = -4;
  } else if (event == "Taught") {
    trust = 3;
  } else if (event == "Attacked") {
    trust = -20;
    hostility = 30;
  } else if (event == "Helped") {
    trust = 15;
    hostility = -10;
  } else if (event == "Hurt") {
    trust = -30;
    hostility = 40;
  } else
    throw std::runtime_error("invalid relationship event");
  S k = S::num_int64(other);
  D r = other ? sub(known, k) : player;
  bool betrayed = event == "Attacked" && val(r, "trust") >= 50;
  r["trust"] = bound(val(r, "trust") + trust);
  r["hostility"] = bound(val(r, "hostility") + hostility);
  if (betrayed) {
    r["trust"] = 0.;
    r["hostility"] = bound(2 * val(r, "hostility"));
  }
  if (other) {
    if (!known.has(k) && known.size() >= 50)
      known.erase(known.keys()[0]);
    known[k] = r;
  }
}
D Simulation::spawn(const D &q) {
  Agent a;
  a.species = str(q, "species");
  check(species.contains(a.species), "unknown species");
  a.sp = species.at(a.species);
  a.diet = sub(a.sp, "diet");
  a.id = next;
  D o = sub(q, "options");
  a.pos = point(q.get("pos", {}));
  a.home = point(o.get("home", q["pos"]));
  a.radius = val(o, "radius");
  a.scheduled = o.get("scheduled", false);
  a.group = o.get("group", 0);
  a.name = o.get("name", {});
  for (auto &[id, b] : agents)
    if (b.group == a.group)
      a.seat++;
  a.seat = o.get("seat", a.seat);
  a.hp = val(sub(a.sp, "health"), "max");
  uint64_t seed = o.has("seed") ? uint64_t(int64_t(o["seed"]))
                                : a.id * 0x9e3779b97f4a7c15ULL;
  a.rng.seed(seed);
  D pers = sub(a.sp, "personality");
  auto draw = [&](S trait) {
    float x =
        val(sub(pers, "base"), trait.to_lower(), 50) +
        val(sub(pers, "variation"), trait.to_lower()) * (2 * a.rng.unit() - 1);
    a.traits[trait] = bound(std::round(x));
  };
  for (S key : {"Fear", "Curiosity", "Social", "Appetite", "Energy", "Stubborn",
                "Aggro"})
    draw(key);
  A pool = list(a.sp, "quirks").duplicate();
  if (!pool.is_empty()) {
    int count = 1 + a.rng.below(2);
    while (count-- && !pool.is_empty()) {
      int index = a.rng.below(pool.size());
      a.quirks.push_back(pool[index]);
      pool.remove_at(index);
    }
  }
  draw("Resolve");
  uint64_t hash = 0xcbf29ce484222325ULL;
  auto utf = a.species.utf8();
  for (int i = 0; i < utf.length(); i++)
    hash = (hash ^ uint8_t(utf[i])) * 0x100000001b3ULL;
  a.rng.seed(seed ^ hash);
  for (S k : {"Hunger", "Thirst", "Fatigue", "Fear", "Boredom", "Calm",
              "Company", "Curiosity", "Distress", "Fight", "Heat", "Mark",
              "Resources", "Safety", "Sing"})
    a.needs[k] = 0.;
  a.needs["Hunger"] = a.rng.range(30, 80);
  a.needs["Thirst"] = a.rng.range(30, 85);
  a.needs["Fatigue"] = a.rng.range(10, 40);
  a.needs["Safety"] = 60.;
  D needs = sub(o, "needs");
  A keys = needs.keys();
  for (int i = 0; i < keys.size(); i++) {
    check(a.needs.has(keys[i]), "unknown need");
    a.needs[keys[i]] = bound(needs[keys[i]]);
  }
  A stages = list(a.sp, "stages"), parents = list(o, "parents");
  if (stages.size() > 1 && !o.has("parents"))
    a.age = val(obj(stages[0]), "until_h");
  if (!parents.is_empty())
    a.mother = parents[0];
  a.age = std::max(0.f, val(o, "age_h", a.age));
  a.learning = dict({{"events", A()},
                     {"fights_lost", 0},
                     {"fights_won", 0},
                     {"frights_survived", 0},
                     {"instincts", A()},
                     {"locked", false},
                     {"practice", D()},
                     {"shifts", A()},
                     {"taught", D()},
                     {"unlocked", D()}});
  A instincts = list(a.learning, "instincts");
  for (int i = 0; i < parents.size(); i++)
    if (agents.contains(int(parents[i]))) {
      A abilities = sub(get(parents[i]).learning, "unlocked").keys();
      for (int j = 0; j < abilities.size(); j++)
        if (!instincts.has(abilities[j]))
          instincts.push_back(abilities[j]);
    }
  if (o.get("saved", {}).get_type() == V::STRING) {
    D saved = obj(godot::JSON::parse_string(str(o, "saved")));
    check(str(saved, "species") == a.species && saved.has("age_h") &&
              saved.has("learning"),
          "saved species mismatch or invalid save");
    a.age = std::max(0.f, val(saved, "age_h"));
    a.learning.merge(sub(saved, "learning"), true);
  }
  agents.emplace(next, std::move(a));
  return dict({{"id", next++}});
}
D Simulation::dispatch(const D &q) {
  S op = str(q, "op");
  if (op == "load")
    return load(q);
  if (op == "spawn")
    return spawn(q);
  if (op == "reset") {
    *this = Simulation();
    return {};
  }
  if (op == "extensions")
    return dict(
        {{"actions", A()},
         {"conditions",
          A::make("carcass_near", "injured", "pack_hunting", "pasture_near",
                  "prey_near", "sentinel_duty", "shelter_near", "water_near")},
         {"curves", A()},
         {"sensors", A::make("predator")}});
  if (op == "step")
    return step(sub(q, "frame"));
  if (op == "sandbox")
    return sandbox(sub(q, "scenario"));
  if (op == "agents") {
    A rows;
    for (auto &[id, a] : agents)
      rows.push_back(dict({{"id", id},
                           {"species", a.species},
                           {"position", pair(a.pos)},
                           {"name", a.name},
                           {"doing", a.doing()}}));
    return dict({{"agents", rows}});
  }
  if (op == "features") {
    A input = list(q, "sites");
    std::vector<Site> updated;
    for (int i = 0; i < input.size(); i++) {
      A row = arr(input[i]);
      check(row.size() == 3, "invalid site");
      updated.push_back({row[0], point(row[1]), std::max(0.f, float(row[2]))});
    }
    sites = std::move(updated);
    return {};
  }
  if (op == "stance") {
    int a = q.get("a", 0), b = q.get("b", 0);
    if (a > b)
      std::swap(a, b);
    if (q.get("stance", {}).get_type() == V::NIL)
      forced.erase({a, b});
    else
      forced[{a, b}] = str(q, "stance");
    return {};
  }
  if (op == "factions") {
    A rows;
    for (auto &[ab, s] : stances)
      rows.push_back(A::make(A::make(ab.first, ab.second), s));
    A groups;
    for (auto &f : factions) {
      A members;
      for (int member : f.members)
        members.push_back(member);
      groups.push_back(dict({{"id", f.id},
                             {"name", S("Faction ") + S::num_int64(f.id + 1)},
                             {"members", members},
                             {"age_h", f.age},
                             {"review_h", f.review},
                             {"way", f.way}}));
    }
    return dict({{"list", groups}, {"stances", rows}});
  }
  if (op == "leader") {
    A input = list(q, "members");
    std::map<int, float> members;
    for (int i = 0; i < input.size(); i++) {
      A m = arr(input[i]);
      check(m.size() == 2, "invalid member");
      members[get(m[0]).id] = m[1];
    }
    float best = -INFINITY;
    int leader = 0;
    for (auto &[id, bonus] : members) {
      float total = 0;
      for (auto &[other, v] : members)
        if (id != other)
          total +=
              val(sub(get(other).known, S::num_int64(id)), "trust") + bonus;
      if (total > best) {
        best = total;
        leader = id;
      }
    }
    return dict({{"id", nilid(leader)}});
  }
  int id = q.get("id", 0);
  Agent &a = get(id);
  if (op == "export_agent") {
    // Exact unsigned words survive JSON export to a target without float64.
    auto words = [](uint64_t n) { return A::make(uint32_t(n), uint32_t(n >> 32)); };
    return dict({{"definition", a.sp.duplicate(true)}, {"agent", a.report()},
                 {"state", words(a.rng.state)}, {"stream", words(a.rng.inc)}});
  }
  if (op == "agent_state")
    return a.report();
  if (op == "remove") {
    agents.erase(id);
    return {};
  }
  if (op == "save")
    return dict(
        {{"saved", godot::JSON::stringify(dict({{"age_h", a.age},
                                                {"learning", a.learning},
                                                {"species", a.species}}),
                                          "", false, true)}});
  if (op == "damage") {
    Point p;
    if (q.get("from", {}).get_type() == V::ARRAY)
      p = point(q["from"]);
    a.hurt(val(q, "amount"), p);
    return dict({{"health", a.hp}});
  }
  if (op == "scores")
    return dict({{"scores", scores(a)}});
  if (op == "player_act" || op == "social") {
    int other = op == "social" ? get(q.get("other", 0)).id : 0;
    check(id != other, "self interaction");
    a.relation(other, str(q, "act"));
    return {};
  }
  D acts = sub(a.sp, "activities");
  if (op == "complete") {
    S name = str(q, "activity");
    check(a.scheduled && acts.has(name), "unknown or autonomous activity");
    int partner = q.get("partner", 0);
    if (partner)
      get(partner);
    S need = str(sub(acts, name), "need");
    a.change(need, need == "Safety" ? 32 : -32);
    a.practise(name);
    a.learn(name);
    a.update_skills(.02f);
    if (name == "confide") {
      a.change("Distress", -42);
      a.fear = bound(a.fear - 25);
    } else if (A::make("shelter", "rally", "patrol", "watch").has(name))
      a.fear = bound(a.fear - 20);
    if (partner && partner != id) {
      S act = name == "share" || name == "meal" ? "Fed"
              : name == "market"                ? "Traded"
              : name == "teach"                 ? "Taught"
                                                : "Talked";
      a.relation(partner, act);
      if (name != "meal")
        get(partner).relation(id, act);
    }
    return {};
  }
  if (op == "line_burrow") {
    check(acts.has("line_burrow"), "species cannot line a burrow");
    bool active = q.get("active", false);
    if (!active && a.act == "line_burrow")
      a.clear();
    if (active && a.act != "line_burrow" &&
        A::make("choose", "dig", "wander", "groom", "watch", "forage", "mark")
            .has(a.activity()) &&
        a.fear < 30 && val(a.needs, "Hunger") < 80 &&
        val(a.needs, "Thirst") < 75) {
      a.clear();
      a.act = "line_burrow";
      a.time = 60;
    }
    return dict({{"active", a.act == "line_burrow"}});
  }
  throw std::runtime_error("unknown request");
}
} // namespace fauna
