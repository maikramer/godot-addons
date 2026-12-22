#include "simulation.hpp"
namespace fauna {
namespace {
bool active(const Agent &a, float h) {
  S r = str(a.sp, "routine");
  if (r == "Crepuscular")
    return (h >= 5 && h < 9) || (h >= 17 && h < 21);
  if (r == "Nocturnal")
    return h >= 20 || h < 6;
  if (r == "MorningAfternoon")
    return (h >= 6 && h < 10) || (h >= 15 && h < 19);
  return h >= 6 && h < 19;
}
bool locked(const Agent &a, S name) {
  D abilities = sub(sub(a.sp, "learning"), "abilities");
  if (abilities.is_empty() || sub(a.learning, "unlocked").has(name))
    return false;
  if (abilities.has(name))
    return true;
  A specs = abilities.values();
  for (int i = 0; i < specs.size(); i++)
    if (list(obj(specs[i]), "trains_into").has(name))
      return true;
  return false;
}
D branch(const Agent &a) { return sub(sub(a.sp, "brain"), "threat"); }
D reaction(const Agent &a) { return sub(sub(branch(a), "reactions"), a.node); }
D current(const Agent &a) {
  if (a.act.is_empty())
    return {};
  A steps = list(sub(sub(a.sp, "activities"), a.act), "steps");
  return a.index < steps.size() ? obj(steps[a.index]) : D();
}
S action(const D &step) {
  V kind = step.get("do", {});
  D tagged = obj(kind);
  return tagged.is_empty() ? S(kind) : S(tagged.keys()[0]);
}
void enter(Agent &a) {
  a.goal.reset();
  D step = current(a);
  while (step.has("ability") &&
         !sub(a.learning, "unlocked").has(step["ability"])) {
    a.index++;
    step = current(a);
  }
  if (step.is_empty()) {
    a.learn(a.act, a.hp > a.started_health - .01f);
    a.clear();
    a.anim = "idle";
    return;
  }
  if (a.index == 0) {
    a.practise(a.act);
    a.started_health = a.hp;
  }
  A secs = list(step, "secs");
  a.time = a.rng.range(secs[0], secs[1]);
  a.anim = str(step, "anim");
}
P unit(float angle) { return P(std::cos(angle), std::sin(angle)); }
} // namespace
Point Simulation::nearest(const Agent &a, S kind) const {
  bool mark = kind == "MarkSpot";
  if (kind == "Shelter" || mark)
    kind = str(a.sp, "shelter");
  if (kind == "Perch")
    kind = "Tree";
  float best = 300;
  Point result;
  auto add = [&](P p, float radius = 0.f) {
    P d = a.pos - p;
    float distance = std::max(0.f, d.length() - radius);
    if (distance > best || (result && distance == best) ||
        (a.avoid > 0 && a.blocked && a.blocked->distance_to(p) < 1))
      return;
    best = distance;
    result = distance == 0 ? a.pos : p + d.normalized() * radius;
  };
  if (kind == "Friend" || kind == "Rival") {
    for (auto &[id, b] : agents)
      if (id != a.id && b.hp > 0 && b.species == a.species &&
          (kind == "Rival" || a.known.has(S::num_int64(id))))
        add(b.pos);
  } else if (kind == "Carcass" || (kind == "Food" && a.act == "feast")) {
    A food = list(frame, "carcasses");
    for (int i = 0; i < food.size(); i++) {
      A entry = arr(food[i]);
      if (!entry.is_empty())
        add(point(entry[0]));
    }
  } else {
    if (kind == "Food" && bool(a.diet.get("berries", false))) {
      A fruit = list(frame, "fruit");
      for (int i = 0; i < fruit.size(); i++)
        add(point(fruit[i]));
    }
    for (auto &s : sites)
      if (s.kind == kind)
        add(s.p, s.radius);
  }
  if (!result && mark)
    return a.pos;
  return result;
}
int Simulation::victim(const Agent &a) const {
  A prey = list(a.diet, "prey");
  if (prey.is_empty())
    return 0;
  float distance = val(sub(a.sp, "senses"), "vision", 50);
  int best = 0;
  for (auto &[id, b] : agents)
    if (id != a.id && b.hp > 0 && !b.engaged && prey.has(b.species)) {
      Point shelter = nearest(b, "Shelter");
      if (shelter && shelter->distance_to(b.pos) <= 1.5f)
        continue;
      float d = a.pos.distance_to(b.pos);
      if (d < distance) {
        distance = d;
        best = id;
      }
    }
  return best;
}
D Simulation::scores(Agent &a) {
  D result, choose = sub(sub(a.sp, "brain"), "choose"),
            acts = sub(a.sp, "activities"), when = sub(choose, "when");
  A names = list(choose, "options"), allowed = list(a.stage(), "activities");
  bool awake = active(a, hour);
  for (int i = 0; i < names.size(); i++) {
    S name = names[i];
    D act = sub(acts, name);
    if (locked(a, name) || (!allowed.is_empty() && !allowed.has(name)))
      continue;
    S test = str(when, name);
    bool injured = a.hp < val(sub(a.sp, "health"), "max") * .45f;
    if ((test == "water_near" && !nearest(a, "Water")) ||
        (test == "pasture_near" && !nearest(a, "Food")) ||
        (test == "shelter_near" && !nearest(a, "Shelter")) ||
        (test == "carcass_near" && !nearest(a, "Carcass")) ||
        (test == "injured" && !injured) ||
        (test == "sentinel_duty" && a.role != "Sentinel" && a.role != "Alpha"))
      continue;
    if (test == "prey_near" || test == "pack_hunting") {
      bool hunting = false;
      if (a.group)
        for (auto &[id, b] : agents)
          if (b.group == a.group && b.prey)
            hunting = true;
      if ((test == "pack_hunting" && !hunting) || injured || !victim(a) ||
          val(a.needs, "Hunger") <
              val(a.diet, "hunt_hunger") * (hunting ? .5f : 1.f))
        continue;
    }
    A steps = list(act, "steps");
    if (str(sub(obj(steps[0]), "do"), "GoTo") == "Friend" &&
        !nearest(a, "Friend"))
      continue;
    S need = str(act, "need"), curve = str(act, "curve");
    float x = val(a.needs, need);
    if (need == "Safety")
      x = 100 - x;
    if (need == "Fight" && x < 70)
      x = 0;
    if (need == "Fatigue")
      x += (awake ? 0 : 55) + (a.limping ? 35 : 0);
    if (need == "Fear")
      x = 25 + .8f * a.fear;
    if (need == "Calm")
      x = .55f * (100 - a.fear);
    if (need == "Curiosity")
      x = 20 + val(a.traits, "Curiosity") * .6f;
    if (need == "Boredom")
      x = 30 + val(a.traits, "Energy") * .2f;
    x /= 100;
    if (curve == "Accelerating")
      x *= x;
    else if (curve == "FastStart")
      x = std::sqrt(x);
    else if (curve == "Step")
      x = x < .6f ? 0 : 1;
    x *= val(act, "weight", 1) * (awake               ? 1.f
                                  : need == "Fatigue" ? 1.6f
                                                      : .35f);
    if (need == "Fatigue" || need == "Company" || need == "Hunger")
      x *= 1 + (need == "Fatigue" ? -.3f : .3f) *
                   (val(a.traits, need == "Fatigue"   ? "Energy"
                                  : need == "Company" ? "Social"
                                                      : "Appetite") -
                    50) /
                   50;
    A shifts = list(a.learning, "shifts");
    for (int j = 0; j < shifts.size(); j++) {
      A shift = arr(shifts[j]);
      if (shift.size() == 2 && str(obj(shift[0]), "Activity") == name)
        x *= 1 + float(shift[1]);
    }
    for (int j = 0; j < a.quirks.size(); j++)
      if ((S(" ") + S(a.quirks[j]).to_lower()).contains(S(" ") + name)) {
        x *= 1.2f;
        break;
      }
    result[name] = x * (1 + val(choose, "noise") * (2 * a.rng.unit() - 1));
  }
  return result;
}
void Simulation::react(Agent &a, A choices) {
  S next_node = a.node;
  if (!choices.is_empty()) {
    float total = 0;
    std::vector<float> weights;
    A shifts = list(a.learning, "shifts");
    for (int i = 0; i < choices.size(); i++) {
      A edge = arr(choices[i]);
      S key = edge[0];
      float weight = locked(a, key) ? 0.f : float(edge[1]);
      for (int j = 0; j < shifts.size(); j++) {
        A entry = arr(shifts[j]);
        if (entry.size() == 2 && str(obj(entry[0]), "Reaction") == key)
          weight *= std::max(0.f, 1 + float(entry[1]));
      }
      total += weight;
      weights.push_back(weight);
    }
    float pick = a.rng.unit() * total;
    for (int i = 0; i < choices.size(); i++) {
      A edge = arr(choices[i]);
      pick -= weights[i];
      if (pick < 0) {
        next_node = edge[0];
        break;
      }
    }
  } else if (a.fear <= val(sub(a.sp, "needs"), "fear_threshold")) {
    if (a.hp < a.started_health - .01f || !a.threat ||
        a.threat->distance_to(a.pos) >= a.danger)
      for (auto &choice : a.fright)
        a.learn(choice, a.hp >= a.started_health - .01f, "Reaction");
    a.fright.clear();
    a.learning["frights_survived"] = val(a.learning, "frights_survived") + 1;
    a.clear();
    a.threat.reset();
    return;
  }
  if (next_node.is_empty())
    return;
  if (a.node.is_empty()) {
    a.started_health = a.hp;
    a.danger = a.threat ? a.threat->distance_to(a.pos) : 0;
    bool existing = false;
    for (auto &[p, h] : a.spots)
      if (p.distance_to(a.pos) <= 5) {
        existing = true;
        h = 24;
        break;
      }
    if (!existing)
      a.spots.push_back({a.pos, 24});
    a.scares = a.spots.size();
  }
  a.practise(next_node);
  a.fright.push_back(next_node);
  a.clear();
  a.node = next_node;
  D node = reaction(a);
  S kind = action(node);
  D details = sub(node, "do");
  a.time = .5f;
  if (kind == "Freeze")
    a.time = val(sub(details, kind), "secs", 1) * (1.4f - a.fear / 100 * .8f);
  if (kind == "SniffAir")
    a.time = 1.2f;
  if (kind == "Charge") {
    a.time = 2.4f;
    a.goal = a.threat;
  }
  if (kind == "Flee" || kind == "TakeOff") {
    a.time = 9;
    S dest =
        kind == "TakeOff" ? S("Tree") : str(sub(details, kind), "to", "Away");
    a.goal = nearest(a, dest);
    if (!a.goal || a.goal->distance_to(a.pos) > 60) {
      P origin = a.pos;
      if (a.sp.get("group", {}) == V("Flock") ||
          bool(sub(sub(a.sp, "group"), "Group").get("leader", false))) {
        for (auto &[id, b] : agents)
          if (id < a.id && b.hp > 0 && b.species == a.species &&
              a.pos.distance_to(b.pos) <= 40) {
            origin = b.pos;
            break;
          }
      }
      P away = a.threat ? (origin - *a.threat).normalized() : a.heading;
      a.goal = a.pos + (away.is_zero_approx() ? a.heading : away) * 28;
    }
  }
  if (kind == "Hide") {
    Point near = nearest(a, "Shelter");
    a.time = near && near->distance_to(a.pos) <= 1.5
                 ? 8 + val(a.traits, "Fear") * .25f
                 : 3;
  }
  if (kind == "Alarm")
    events.push_back(dict({{"kind", "alarm"},
                           {"id", a.id},
                           {"alarm", details["Alarm"]},
                           {"threat", pair(a.threat.value_or(a.pos))}}));
}
void Simulation::think(Agent &a, float dt) {
  float hours = dt / period;
  a.age += hours;
  D rates = sub(a.sp, "needs"), stage = a.stage(), social = sub(a.sp, "social"),
    health = sub(a.sp, "health"), scent = sub(a.sp, "scent_marks");
  float k = val(stage, "needs", 1);
  a.update_skills(hours);
  D unlocked = sub(a.learning, "unlocked"), taught = sub(a.learning, "taught");
  A abilities = sub(sub(a.sp, "learning"), "abilities").keys();
  if (abilities.size() > unlocked.size() &&
      !bool(a.learning.get("locked", false))) {
    for (auto &[id, b] : agents)
      if (a.id != id && a.species == b.species && b.hp > 0 &&
          a.pos.distance_to(b.pos) <= 8) {
        float pace =
            (.5f +
             (val(a.traits, "Curiosity") + val(a.traits, "Social")) / 200) *
            hours;
        if (str(stage, "name") == "young" || str(stage, "name") == "child")
          pace *= 2;
        if (action(current(b)) == "Teach")
          pace *= 3;
        if (a.faction.get_type() != V::NIL && a.faction != b.faction)
          pace *= .3f;
        for (int j = 0; j < abilities.size(); j++) {
          S key = abilities[j];
          if (unlocked.has(key) || !sub(b.learning, "unlocked").has(key))
            continue;
          taught[key] = val(taught, key) + .5f * pace;
          if (val(taught, key) >= 1) {
            taught.erase(key);
            unlocked[key] = "Taught";
            if (!social.is_empty())
              a.relation(id, "Taught");
          }
        }
      }
  }
  a.change("Thirst", val(rates, "thirst_per_h") * k * hours);
  a.change("Hunger", val(rates, "hunger_per_h") *
                         (.6f + val(a.traits, "Appetite") / 125) * k * hours);
  if (action(current(a)) != "Rest")
    a.change("Fatigue", val(rates, "fatigue_per_h") *
                            (active(a, hour) ? 1.f : 1.6f) *
                            (1.3f - val(a.traits, "Energy") / 150) * k * hours);
  if (!social.is_empty()) {
    float fade = val(social, "fade_per_h") * hours;
    A relations = a.known.values();
    relations.push_back(a.player);
    for (int j = 0; j < relations.size(); j++) {
      D r = obj(relations[j]);
      for (S key : {"trust", "hostility"})
        r[key] = bound(val(r, key) - fade);
    }
    for (auto &[id, b] : agents)
      if (a.id != id && a.species == b.species && b.hp > 0) {
        if (a.faction.get_type() != V::NIL && b.faction.get_type() != V::NIL &&
            a.faction != b.faction) {
          std::pair<int, int> key = std::minmax(int(a.faction), int(b.faction));
          auto &scores = forced.contains(key) ? forced : stances;
          if (scores.contains(key) && scores.at(key) == "Hostile" &&
              a.pos.distance_to(b.pos) < val(social, "strangers_m")) {
            a.threat = b.pos;
            if (val(sub(a.known, S::num_int64(id)), "hostility") < 29) {
              a.relation(id, "Attacked");
              a.fear = bound(a.fear + 45);
            }
            continue;
          }
        }
        if (a.known.has(S::num_int64(id)))
          continue;
        if (a.pos.distance_to(b.pos) > val(social, "strangers_m")) {
          a.watching.erase(id);
          continue;
        }
        a.watching[id] += dt;
        if (a.watching[id] >= 3 &&
            b.fear < val(sub(b.sp, "needs"), "fear_threshold")) {
          a.watching.erase(id);
          a.relation(id, "Talked");
          if (!a.scheduled)
            events.push_back(dict({{"kind", "social"},
                                   {"action", "Talked"},
                                   {"id", a.id},
                                   {"target", id}}));
        }
      }

    a.change("Resources", val(social, "resources_per_h") * k * hours);
    a.change("Company", val(social, "company_per_h") * hours);
    a.change("Distress", -2 * hours);
  }
  a.change("Heat", (hour >= 10.5 && hour < 16.5 ? 40 : -30) * hours);
  a.change("Sing",
           ((hour >= 5 && hour < 10) || (hour >= 16 && hour < 19) ? 90 : -50) *
               hours);
  a.change("Fight", 6 * (val(a.traits, "Aggro") / 100) * hours);
  if (bool(scent.get("enabled", false)) && val(scent, "every_min") > 0)
    a.change("Mark", 6000 / val(scent, "every_min") * hours);
  if (a.scheduled)
    return;
  if (a.hp < val(health, "max")) {
    a.hp = std::min(val(health, "max"),
                    a.hp + val(health, "heal_per_h") * hours *
                               (action(current(a)) == "Rest" ? 2 : 1));
    a.limping = a.hp < val(health, "max") * val(health, "limp_below");
  }
  D senses = sub(a.sp, "senses");
  float sense = val(stage, "senses", 1);
  float day = std::clamp(std::min(hour - 5, 20 - hour) / 2, 0.f, 1.f);
  float light = .05f + .95f * day * day * (3 - 2 * day);
  float night = val(senses, "night_vision"),
        vision = val(senses, "vision") * (night + (1 - night) * light) * sense;
  P wind = point(frame.get("wind", A::make(0, 0))).limit_length(1);
  float best = 0;
  bool running = false, still = false;
  auto perceive = [&](P p, float speed, bool noise) {
    P delta = p - a.pos;
    float distance = delta.length();
    auto strength = [&](float reach) {
      return reach <= 0 ? 0.f : std::max(0.f, 1 - distance / reach);
    };
    bool cover = false;
    if (speed < .5)
      for (auto &site : sites)
        if (site.kind == "Cover" && site.p.distance_to(p) <= site.radius)
          cover = true;
    float sight = std::abs(a.heading.angle_to(delta)) <=
                          val(senses, "angle") * .00872664626f
                      ? strength(vision) *
                            (speed < .5f ? .6f
                             : speed < 3 ? 1.f
                                         : 1.3f) *
                            (cover ? .35f : 1.f)
                      : 0;
    float hearing =
        strength(std::min(val(senses, "hearing") * sense, speed < .5f ? 0.f
                                                          : speed < 3 ? 15.f
                                                                      : 40.f));
    float smell =
        noise ? 0
              : strength(
                    val(senses, "smell") * sense *
                    (.3f + .7f * std::max(0.f, wind.dot(-delta.normalized()))));
    float value = std::min(1.f, std::max({sight, hearing, smell})) *
                  (noise ? 1 : 1 - a.habit);
    if (!noise && value > 0) {
      running |= speed >= 3;
      still |= speed < .5f && sight >= std::max(hearing, smell);
    }
    if (value > best) {
      best = value;
      a.threat = p;
    }
  };
  A players = list(frame, "players"), noises = list(frame, "noises");
  for (int i = 0; i < players.size(); i++) {
    A row = arr(players[i]);
    check(row.size() == 2, "invalid player");
    perceive(point(row[0]), row[1], false);
  }
  for (int i = 0; i < noises.size(); i++)
    perceive(point(noises[i]), 4, true);
  if (list(a.sp, "sensors").has("predator"))
    for (auto &[id, b] : agents)
      if (b.hp > 0 && list(b.diet, "prey").has(a.species))
        perceive(b.pos, b.measured, true);
  float threshold = val(rates, "fear_threshold", 60);
  if (running && !a.running)
    a.habit = std::max(0.f, a.habit - .3f);
  else if (!running && still && a.node.is_empty() && a.fear < threshold)
    a.habit = std::min(.8f, a.habit + .02f * dt);
  a.running = running;
  bool scared = false, safe = false;
  for (auto &[p, time] : a.spots) {
    time -= hours;
    if (time > 0 && a.pos.distance_to(p) <= 10)
      scared = true;
  }
  std::erase_if(a.spots, [](auto &s) { return s.second <= 0; });
  a.scares = a.spots.size();
  for (auto &mark : marks)
    if (mark.species == a.species && mark.meaning == "Safe" &&
        a.pos.distance_to(mark.p) <= 6)
      safe = true;
  float fear = val(a.traits, "Fear") / 100;
  a.fear = bound(a.fear +
                 best * (.4f + fear * 1.2f) * 60 * dt * (scared ? 1.2f : 1.f) -
                 8 * (.5f + (1 - fear)) * (safe ? 1.5f : 1.f) * dt);
  if (!a.node.is_empty()) {
    if (a.time <= 0)
      react(a, list(reaction(a), "next"));
  } else if (a.fear > threshold)
    react(a, list(branch(a), "first"));
  if (a.activity() == "choose") {
    D options = scores(a);
    A keys = options.keys();
    float highest = -1;
    for (int i = 0; i < keys.size(); i++) {
      S name = keys[i];
      float score = val(options, name);
      if (score > highest || (score == highest && name < a.act)) {
        a.act = name;
        highest = score;
      }
    }
    if (!a.act.is_empty())
      enter(a);
  }
}
void Simulation::move(Agent &a, float dt) {
  a.speed = 0;
  a.target.reset();
  a.gaze.reset();
  a.gait = "Still";
  a.avoid = std::max(0.f, a.avoid - dt);
  a.bite = std::max(0.f, a.bite - dt);
  if (a.scheduled || a.hp <= 0)
    return;
  if (a.failed && a.goal) {
    a.avoid = 30;
    a.blocked = a.goal;
    a.goal.reset();
    a.time = 0;
    if (a.node.is_empty())
      a.clear();
  }
  a.failed = false;
  if (!a.node.is_empty()) {
    a.time -= dt;
    if (a.goal && a.pos.distance_to(*a.goal) <= .75f)
      a.time = 0;
  } else {
    if (bool(frame.get("storm", false)) && !a.engaged && a.act != "hunt" &&
        a.act != "shelter" && sub(a.sp, "activities").has("shelter") &&
        nearest(a, "Shelter")) {
      a.clear();
      a.act = "shelter";
      enter(a);
    }
    if (!a.act.is_empty()) {
      D step = current(a);
      S kind = action(step);
      a.anim = str(step, "anim");
      if (kind == "GoTo" && !a.goal) {
        a.goal = nearest(a, str(sub(step, "do"), "GoTo"));
        if (!a.goal) {
          a.clear();
          a.anim = "idle";
          kind = "";
        }
      }
      if (kind == "Wander" && !a.goal) {
        P direction = unit(a.rng.range(0, 6.2831853f));
        a.goal = a.pos + direction * a.rng.range(3, 10);
      }
      float ran = std::clamp(a.time, 0.f, dt);
      a.time -= dt;
      if (kind == "Eat")
        a.change("Hunger", -14 * ran);
      if (kind == "Drink")
        a.change("Thirst", -20 * ran);
      if (kind == "Rest")
        a.change("Fatigue", -9 * ran);
      if (kind == "Wallow")
        a.change("Heat", -14 * ran);
      if (kind == "Sing")
        a.change("Sing", -20 * ran);
      if (kind == "Gather")
        a.change("Resources", -10 * ran);
      if (kind == "Build")
        a.change("Resources", -4 * ran);
      if (kind == "Trade")
        a.change("Resources", -15 * ran);
      if (kind == "Talk") {
        a.change("Company", -12 * ran);
        a.change("Distress", -6 * ran);
      }
      if (!a.act.is_empty() &&
          (a.time <= 0 || (a.goal && (kind == "GoTo" || kind == "Wander") &&
                           a.pos.distance_to(*a.goal) <= .5f))) {
        if (kind == "Eat" && !a.engaged)
          events.push_back(dict({{"kind", "ate"},
                                 {"id", a.id},
                                 {"activity", a.act},
                                 {"pos", pair(a.pos)}}));
        if (kind == "Mark") {
          D spec = sub(a.sp, "scent_marks");
          A kinds = list(spec, "kinds"), meaning = list(spec, "meaning");
          if (bool(spec.get("enabled", false)) && !kinds.is_empty()) {
            a.rng.below(kinds.size());
            a.needs["Mark"] = 0.;
            for (int j = 0; j < meaning.size(); j++)
              marks.push_back(
                  {a.pos, val(spec, "lasts_h", 24), a.species, meaning[j]});
          }
        }
        if (kind == "Talk" || kind == "Share" || kind == "Trade" ||
            kind == "Teach" || kind == "Fight") {
          for (auto &[id, b] : agents)
            if (a.id != id && b.hp > 0 && a.species == b.species &&
                a.pos.distance_to(b.pos) < 8) {
              if (kind == "Fight") {
                if (a.pos.distance_to(b.pos) > 4)
                  continue;
                a.needs["Fight"] = 0.;
                float damage =
                    (2 + val(a.traits, "Aggro") / 20) * a.rng.range(.7f, 1.3f);
                events.push_back(dict({{"id", a.id},
                                       {"kind", "damage"},
                                       {"target", id},
                                       {"amount", damage}}));
                events.push_back(dict(
                    {{"id", a.id}, {"kind", "challenge"}, {"target", id}}));
              } else {
                S act = kind == "Share"   ? "Fed"
                        : kind == "Trade" ? "Traded"
                        : kind == "Teach" ? "Taught"
                                          : "Talked";
                a.relation(id, act);
                events.push_back(dict({{"id", a.id},
                                       {"kind", "social"},
                                       {"target", id},
                                       {"action", act}}));
              }
              break;
            }
        }
        a.index++;
        enter(a);
      }
    } else
      a.anim = "idle";
  }
  bool fleeing = !a.node.is_empty();
  D locomotion = sub(a.sp, "locomotion");
  if (a.act == "hunt" && !a.engaged) {
    if (a.prey && agents.contains(a.prey)) {
      auto &prey = get(a.prey);
      Point shelter = nearest(prey, "Shelter");
      if (shelter && shelter->distance_to(prey.pos) <= 1.5f)
        a.prey = 0;
    }
    if (!a.prey || !agents.contains(a.prey) || get(a.prey).hp <= 0) {
      a.prey = victim(a);
      if (a.group)
        for (auto &[id, b] : agents)
          if (id != a.id && b.group == a.group && b.prey &&
              agents.contains(b.prey) && a.pos.distance_to(b.pos) < 45 &&
              get(b.prey).hp > 0) {
            Point refuge = nearest(get(b.prey), "Shelter");
            if (!refuge || get(b.prey).pos.distance_to(*refuge) > 1.5f) {
              a.prey = b.prey;
              break;
            }
          }
    }
    if (a.prey) {
      Agent &b = get(a.prey);
      float d = a.pos.distance_to(b.pos);
      a.goal = b.pos;
      fleeing = a.panic >= 3 || d < val(a.diet, "stalk_distance", 10) ||
                !b.node.is_empty() ||
                b.measured > val(sub(b.sp, "locomotion"), "speed") * 1.2f;
      a.breath = std::clamp(a.breath + (fleeing ? dt : -.65f * dt), 0.f, 13.f);
      a.panic += dt;
      if (d <= val(a.diet, "reach", 1.2f) && a.bite == 0) {
        a.bite = 1.f;
        events.push_back(dict({{"id", a.id},
                               {"kind", "bite"},
                               {"target", a.prey},
                               {"amount", val(a.diet, "bite", 5)}}));
      }
      if (a.panic > 25 || d > std::max(10.f, val(a.diet, "give_up", 40)))
        a.clear();
    } else
      a.clear();
  } else {
    a.breath = std::max(0.f, a.breath - .65f * dt);
    a.prey = 0;
    a.panic = 0;
  }
  if (!fleeing && !a.prey && !a.engaged && a.act != "line_burrow") {
    int leader = a.mother && agents.contains(a.mother) ? a.mother : a.alpha;
    if (!leader &&
        (a.sp.get("group", {}) == V("Flock") ||
         bool(sub(sub(a.sp, "group"), "Group").get("leader", false)))) {
      for (auto &[id, b] : agents)
        if (b.species == a.species && id < a.id && b.hp > 0 &&
            a.pos.distance_to(b.pos) < 40) {
          leader = id;
          break;
        }
    }
    if (leader && leader != a.id && agents.contains(leader)) {
      P slot = get(leader).pos +
               unit((a.id - (bool(frame.get("simple_motion", false)) ? 0 : 1)) *
                    2.399963f) *
                   4;
      S kind = action(current(a));
      if (a.pos.distance_to(slot) > (a.role == "Young" ? 4 : 8) &&
          ((kind != "GoTo" && kind != "Wander") || a.role == "Young"))
        a.goal = slot;
    }
  }
  if (!a.goal)
    return;
  a.target = a.gaze = a.goal;
  if (a.radius > 0 && !fleeing && !a.prey)
    a.target = a.home + (*a.goal - a.home).limit_length(a.radius);
  bool hop = locomotion.get("hop", false);
  a.gait = str(locomotion, "kind") == "Bird" ? "Fly"
           : fleeing                         ? (hop ? "Zigzag" : "Run")
                                             : (hop ? "Hop" : "Walk");
  a.speed = val(locomotion, fleeing ? "flee_speed" : "speed") *
            (a.limping ? .6f : 1.f) * val(a.stage(), "speed", 1);
  if (a.prey && fleeing)
    a.speed =
        val(a.diet, "chase", a.speed) * (1 - std::max(0.f, a.breath - 5) / 16);
  if (a.prey && a.pos.distance_to(*a.goal) < val(a.diet, "reach") * .75f)
    a.speed = 0;
  if (fleeing && !a.prey && a.radius > 0 && hop) {
    P delta = *a.goal - a.pos;
    float distance = delta.length();
    if (distance > 2.5f)
      a.target = *a.goal + delta.normalized().orthogonal() *
                               std::sin(elapsed * 7 + (a.id % 97) * .37f) *
                               std::min(2.f, distance * .22f);
  }
}
D Simulation::step(D input) {
  float dt = val(input, "dt");
  check(dt >= .00001f && dt <= 1, "invalid fixed step");
  frame = input;
  events = A();
  tick++;
  elapsed += dt;
  unsigned stride =
      std::max(1.f, std::round(1 / (dt * std::clamp(val(frame, "think_hz", 10),
                                                    1.f, 240.f))));
  period = std::max(.01f, val(frame, "seconds_per_hour", period));
  hour = std::fmod(val(frame, "hour", hour + dt / period), 24.f);
  if (hour < 0)
    hour += 24;
  A bodies = list(frame, "bodies");
  for (int i = 0; i < bodies.size(); i++) {
    A row = arr(bodies[i]);
    check(row.size() == 4, "bad body");
    int id = row[0];
    if (!agents.contains(id))
      continue;
    Agent &a = get(id);
    P next_position = point(row[1]), delta = next_position - a.pos;
    a.measured = delta.length() / dt;
    if (delta.length() > .0001)
      a.heading = delta.normalized();
    a.pos = next_position;
    a.failed = row[2];
    a.engaged = row[3];
  }
  std::map<std::pair<int64_t, S>, std::vector<Agent *>> groups;
  for (auto &[id, a] : agents)
    if (a.group && a.hp > 0)
      groups[{a.group, a.species}].push_back(&a);
  for (auto &[key, pack] : groups) {
    Agent *alpha = nullptr;
    Agent *source = nullptr;
    for (auto *a : pack) {
      bool young = str(a->stage(), "name") == "young";
      if (!young && (!alpha || a->seat < alpha->seat))
        alpha = a;
      if (!source && a->threat &&
          ((young && a->hp < .85f * val(sub(a->sp, "health"), "max")) ||
           !a->node.is_empty() ||
           a->fear > val(sub(a->sp, "needs"), "fear_threshold")))
        source = a;
    }
    if (!alpha)
      alpha = pack.front();
    for (auto *a : pack) {
      a->alpha = alpha->id;
      a->role = str(a->stage(), "name") == "young" ? "Young"
                : a == alpha                       ? "Alpha"
                : a->seat % 3 == 1                 ? "Sentinel"
                : list(a->diet, "prey").is_empty() ? "Forager"
                                                   : "Hunter";
      float threshold = val(sub(a->sp, "needs"), "fear_threshold");
      if (source && source != a && threshold < 99 && !a->prey &&
          a->pos.distance_to(*source->threat) <
              std::max(45.f, val(sub(a->sp, "senses"), "hearing")) &&
          a->fear < threshold + 12) {
        a->fear = bound(threshold + 12);
        a->threat = source->threat;
      }
    }
  }
  for (auto &[id, a] : agents)
    if (a.hp > 0 && ((tick + id - 1) % stride) == 0)
      think(a, dt * stride);
  for (auto &[id, a] : agents)
    move(a, dt);
  for (int i = 0; i < events.size(); i++) {
    D event = obj(events[i]);
    Agent &a = get(event["id"]);
    S kind = str(event, "kind");
    if (kind == "alarm") {
      S type = str(event, "alarm");
      float radius = type == "Thump" ? 15 : type == "Chirp" ? 35 : 40;
      for (auto &[id, b] : agents)
        if (a.id != id && b.hp > 0) {
          float share = std::max(0.f, 1 - a.pos.distance_to(b.pos) / radius) *
                        (type == "Shout" ? (a.faction.get_type() != V::NIL &&
                                                    a.faction == b.faction
                                                ? 1.f
                                                : 0.f)
                         : a.species == b.species || type == "Chirp" ? 1.f
                         : type == "Thump"                           ? .5f
                                                                     : 0.f) *
                        (.5f + val(b.traits, "Fear") / 100);
          if (share > 0) {
            b.fear = bound(b.fear + 60 * share);
            b.threat = point(event["threat"]);
          }
        }
    } else if (kind == "bite" || kind == "damage") {
      Agent &b = get(event["target"]);
      b.hurt(val(event, "amount"), a.pos);
      if (b.hp <= 0)
        a.kills++;
      if (kind == "damage" && b.sp.has("social"))
        b.relation(a.id, "Attacked");
      if (kind == "bite") {
        event["killed"] = b.hp <= 0;
        if (b.hp <= 0) {
          a.clear();
          if (val(a.needs, "Hunger") >= 15 &&
              sub(a.sp, "activities").has("feast")) {
            a.act = "feast";
            enter(a);
          }
        }
      }
    } else if (kind == "challenge") {
      Agent &b = get(event["target"]);
      if (b.hp <= 0 || b.act == "fight")
        continue;
      b.threat = a.pos;
      if (val(b.traits, "Stubborn") + val(b.traits, "Aggro") >
              90 + b.rng.below(40) &&
          b.node.is_empty() && sub(b.sp, "activities").has("fight")) {
        b.clear();
        b.act = "fight";
        enter(b);
      } else
        b.fear = bound(b.fear + 45);
    } else if (kind == "social")
      get(event["target"]).relation(a.id, str(event, "action"));
  }
  for (auto &mark : marks)
    mark.time -= dt / period;
  std::erase_if(marks, [](auto &mark) { return mark.time <= 0; });
  update_factions(dt / period);
  A rows;
  for (auto &[id, a] : agents)
    rows.push_back(a.row());
  return dict({{"agents", rows},
               {"events", events},
               {"marks", int(marks.size())},
               {"hour", hour}});
}
D Simulation::sandbox(D scenario) const {
  A ids = list(scenario, "ids"), results;
  float duration = std::clamp(val(scenario, "seconds"), 0.f, 600.f);
  bool together = scenario.get("together", false);
  for (int i = 0; i < ids.size(); i++) {
    int id = ids[i];
    if (!agents.contains(id))
      continue;
    Simulation test;
    test.sites = sites;
    test.hour = hour;
    test.period = period;
    for (int j = 0; j < ids.size(); j++) {
      int other = ids[j];
      if ((other != id && !together) || !agents.contains(other))
        continue;
      Agent a = agents.at(other);
      a.learning = a.learning.duplicate(true);
      a.needs = a.needs.duplicate(true);
      a.known = a.known.duplicate(true);
      a.player = a.player.duplicate(true);
      test.agents.emplace(other, std::move(a));
    }
    Agent &a = test.get(id);
    P p = a.pos + a.heading * std::max(0.f, val(scenario, "distance")) *
                      (bool(scenario.get("behind", false)) ? -1 : 1);
    D input = dict(
        {{"dt", .1},
         {"wind", pair((a.pos - p).normalized() * val(scenario, "wind"))}});
    if (bool(scenario.get("noise", false)))
      input["noises"] = A::make(pair(p));
    else
      input["players"] = A::make(A::make(pair(p), val(scenario, "speed")));
    bool reacted = false;
    A segments;
    S previous;
    for (int n = 0; n < duration * 10; n++) {
      test.step(input);
      reacted |= !a.node.is_empty();
      S state = godot::JSON::stringify(a.doing());
      if (state != previous) {
        segments.push_back(dict({{"doing", state}, {"seconds", 0.}}));
        previous = state;
      }
      D segment = obj(segments[segments.size() - 1]);
      segment["seconds"] = val(segment, "seconds") + .1;
      for (auto &[k, b] : test.agents)
        if (b.target)
          b.pos = b.pos.move_toward(*b.target, b.speed * .1f);
    }
    results.push_back(
        dict({{"id", id}, {"reacted", reacted}, {"segments", segments}}));
  }
  return dict({{"results", results}});
}
} // namespace fauna
