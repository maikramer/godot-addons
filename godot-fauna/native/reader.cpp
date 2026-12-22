#include "simulation.hpp"
#include <cctype>
#include <charconv>
#include <limits>
#include <string>

namespace fauna {
// Reader for the data subset of RON used by Noetic species. Newtype variants
// retain their tag, while named record types become Godot dictionaries.
class Reader {
  std::string src;
  size_t pos = 0;
  char peek() {
    while (pos < src.size()) {
      if (isspace((unsigned char)src[pos])) {
        pos++;
        continue;
      }
      if (src.compare(pos, 2, "//") == 0) {
        pos = src.find('\n', pos);
        if (pos == std::string::npos)
          pos = src.size();
        continue;
      }
      if (src.compare(pos, 2, "/*") == 0) {
        auto end = src.find("*/", pos + 2);
        check(end != std::string::npos, "unfinished comment");
        pos = end + 2;
        continue;
      }
      return src[pos];
    }
    return 0;
  }
  bool take(char c) {
    if (peek() != c)
      return false;
    pos++;
    return true;
  }
  S token() {
    char c = peek();
    size_t start = pos;
    if (c == '"') {
      pos++;
      while (pos < src.size()) {
        if (src[pos] == '"') {
          pos++;
          return godot::JSON::parse_string(
              S::utf8(src.data() + start, pos - start));
        }
        if (src[pos] == '\\')
          pos++;
        pos++;
      }
      throw std::runtime_error("unfinished string");
    }
    while (pos < src.size() &&
           (isalnum((unsigned char)src[pos]) || src[pos] == '_' ||
            src[pos] == '-' || src[pos] == '.' || src[pos] == '+'))
      pos++;
    check(pos > start, "expected RON identifier");
    return S::utf8(src.data() + start, pos - start);
  }
  V sequence(int depth) {
    char opening = peek();
    pos++;
    char closing = opening == '(' ? ')' : opening == '{' ? '}' : ']';
    D fields;
    A items;
    bool record = opening == '{';
    while (!take(closing)) {
      V key = value(depth + 1);
      if (take(':')) {
        check(items.is_empty() && opening != '[' &&
                  key.get_type() == V::STRING && !fields.has(key),
              "invalid or duplicate field");
        record = true;
        fields[key] = value(depth + 1);
      } else {
        check(!record, "expected named field");
        items.push_back(key);
      }
      if (!take(',')) {
        check(take(closing), "missing comma or delimiter");
        break;
      }
    }
    return record ? V(fields) : V(items);
  }
  V value(int depth) {
    check(depth < 100, "RON nesting limit");
    char c = peek();
    if (c == '(' || c == '[' || c == '{')
      return sequence(depth);
    S name = token();
    if (c == '"')
      return name;
    if (c == '-' || c == '+' || isdigit(c)) {
      check(name.is_valid_float(), "invalid number");
      return name.to_float();
    }
    if (name == "true" || name == "false")
      return name == "true";
    if (name == "None")
      return {};
    if (peek() != '(')
      return name;
    V v = sequence(depth);
    if (arr(v).size() == 1)
      v = V(arr(v)[0]);
    if (name == "Some")
      return v;
    if (v.get_type() == V::DICTIONARY && name != "Freeze" && name != "Flee" &&
        name != "Charge" && name != "Group")
      return v;
    return dict({{name, v}});
  }

public:
  Reader(S s) : src(s.utf8().get_data()) {}
  D read() {
    D root = obj(value(0));
    check(!peek() && !root.is_empty(), "expected NoeticSpecies");
    return root;
  }
};
namespace {
// Schema 0 had a sequential reaction list. Repeated actions need distinct ids.
void migrate(D species) {
  D brain = sub(species, "brain");
  check(!brain.has("threat"), "schema 0 expects a reaction list");
  A steps = list(brain, "reaction"), first;
  D nodes;
  A next = first;
  for (int i = 0; i < steps.size(); i++) {
    D tagged = obj(steps[i]);
    S name = tagged.is_empty() ? S(steps[i]) : S(tagged.keys()[0]);
    if (name == "Alarm")
      name = str(tagged, name);
    S base = name == "Custom" ? str(tagged, "Custom") : name.to_snake_case();
    S id = base;
    for (int j = 2; nodes.has(id); j++)
      id = base + "_" + S::num_int64(j);
    next.push_back(A::make(id, 100));
    next = A();
    nodes[id] = dict({{"do", steps[i]}, {"next", next}});
  }
  brain.erase("reaction");
  brain["threat"] = dict({{"first", first}, {"reactions", nodes}});
  species["schema_version"] = 1;
}
void normalise(A edges, S name, D nodes, A warnings) {
  if (edges.is_empty())
    return;
  int total = 0;
  for (int i = 0; i < edges.size(); i++) {
    A e = arr(edges[i]);
    check(e.size() == 2 && nodes.has(e[0]) && float(e[1]) >= 0 &&
              float(e[1]) <= 255 && int(e[1]) == float(e[1]),
          "invalid reaction edge");
    total += int(e[1]);
  }
  if (total == 100)
    return;
  int left = 100;
  std::vector<std::pair<double, int>> order;
  for (int i = 0; i < edges.size(); i++) {
    A e = arr(edges[i]);
    double w = total ? 100. * int(e[1]) / total : 100. / edges.size();
    e[1] = int(w);
    left -= int(w);
    order.emplace_back(int(w) - w, i);
  }
  std::sort(order.begin(), order.end());
  for (int i = 0; i < left; i++) {
    A edge = arr(edges[order[i].second]);
    edge[1] = int(edge[1]) + 1;
  }
  warnings.push_back(S("WeightsNormalised(\"") + name + "\")");
}
void validate_graph(D branch, A warnings) {
  D nodes = sub(branch, "reactions");
  normalise(list(branch, "first"), "threat", nodes, warnings);
  A names = nodes.keys();
  names.sort();
  // Topological check avoids recursion for long graphs from the editor.
  std::map<S, int> incoming;
  for (int i = 0; i < names.size(); i++) {
    S key = names[i];
    incoming.try_emplace(key, 0);
    D node = sub(nodes, key);
    check(node.has("do"), "reaction without action");
    A links = list(node, "next");
    normalise(links, key, nodes, warnings);
    for (int j = 0; j < links.size(); j++)
      incoming[S(arr(links[j])[0])]++;
  }
  std::vector<S> queue;
  for (auto &[key, n] : incoming)
    if (!n)
      queue.push_back(key);
  for (size_t i = 0; i < queue.size(); i++) {
    A links = list(sub(nodes, queue[i]), "next");
    for (int j = 0; j < links.size(); j++) {
      S key = arr(links[j])[0];
      if (--incoming[key] == 0)
        queue.push_back(key);
    }
  }
  check(queue.size() == incoming.size(), "cycle in reaction graph");
}
void limit(D fields, S key, float low, float high, A warnings, S prefix) {
  if (fields.get(key, {}).get_type() == V::NIL)
    return;
  float n = val(fields, key);
  if (n >= low && n <= high)
    return;
  fields[key] = std::clamp(n, low, high);
  warnings.push_back(S("Clamped(\"") + prefix + "." + key + "\")");
}
void validate(D sp, A warnings) {
  S name = str(sp, "species").strip_edges();
  check(!name.is_empty() && name.length() <= 40, "invalid species name");
  for (S key :
       {"species", "color", "locomotion", "group", "shelter", "routine",
        "senses", "needs", "health", "personality", "brain", "activities"})
    check(sp.has(key), "missing required species field");
  D brain = sub(sp, "brain"), choose = sub(brain, "choose"),
    acts = sub(sp, "activities");
  check(brain.has("threat") && brain.has("choose"), "missing brain branch");
  validate_graph(sub(brain, "threat"), warnings);
  A options = list(choose, "options");
  for (int i = 0; i < options.size(); i++)
    check(acts.has(options[i]), "unknown activity in choose");
  auto range = [&](S field, S key, float low, float high) {
    limit(sub(sp, field), key, low, high, warnings, field);
  };
  range("locomotion", "speed", .2f, 8);
  range("locomotion", "flee_speed", 1, 20);
  for (S key : {"vision", "hearing", "smell"})
    range("senses", key, 0, 100);
  range("senses", "angle", 30, 360);
  range("senses", "night_vision", 0, 1);
  for (S key : {"hunger_per_h", "thirst_per_h", "fatigue_per_h"})
    range("needs", key, 0, 60);
  range("needs", "fear_threshold", 0, 100);
  range("health", "max", 5, 200);
  range("health", "pain_resist", 0, 1);
  range("health", "heal_per_h", 0, 20);
  range("health", "limp_below", 0, 1);
  limit(choose, "noise", 0, .4f, warnings, "brain.choose");
  range("scent_marks", "every_min", 5, 240);
  range("scent_marks", "lasts_h", 1, 168);
  A names = acts.keys();
  for (int i = 0; i < names.size(); i++) {
    D act = obj(acts[names[i]]);
    A steps = list(act, "steps");
    S prefix = S("activities.") + S(names[i]);
    check(!steps.is_empty() && act.has("need"), "invalid activity");
    limit(act, "weight", 0, 2, warnings, prefix);
    for (int j = 0; j < steps.size(); j++) {
      D step = obj(steps[j]);
      A secs = list(step, "secs");
      check(step.has("do") && secs.size() == 2, "invalid step");
      float lo = std::clamp(float(secs[0]), .1f, 120.f),
            hi = std::clamp(float(secs[1]), lo, 120.f);
      if (lo != float(secs[0]) || hi != float(secs[1]))
        warnings.push_back(S("Clamped(\"") + prefix + ".steps[" +
                           S::num_int64(j) + "].secs\")");
      secs[0] = lo;
      secs[1] = hi;
    }
  }
  A stages = list(sp, "stages");
  for (int i = 0; i < stages.size(); i++) {
    D stage = obj(stages[i]);
    S key = S("stages[") + S::num_int64(i) + "]";
    for (S field : {"speed", "senses", "needs"}) {
      if (!stage.has(field))
        stage[field] = 1.;
      limit(stage, field, .1f, 3, warnings, key);
    }
    if (!stage.has("until_h"))
      stage["until_h"] = V();
    limit(stage, "until_h", 0, 438000, warnings, key);
  }
  for (S field : {"rate", "max_shift", "forget_per_h"})
    range("learning", field, 0, 1);
  for (S field : {"base", "variation"}) {
    D traits = sub(sub(sp, "personality"), field);
    A keys = traits.keys();
    for (int j = 0; j < keys.size(); j++)
      limit(traits, keys[j], 0, field == "base" ? 100 : 50, warnings,
            S("personality.") + field);
  }
}
// Explicit field types distinguish RON enums from quoted names, and tuples
// from lists. Map keys are sorted separately from fixed record field order.
S print_ron(V v, S field, int depth = 0, S parent = "") {
  S indent = S("    ").repeat(depth), child = indent + "    ";
  auto quote = [](S text) { return godot::JSON::stringify(text); };
  if (v.get_type() == V::NIL)
    return "None";
  if (v.get_type() == V::BOOL)
    return bool(v) ? "true" : "false";
  if (v.get_type() == V::INT || v.get_type() == V::FLOAT) {
    if (field == "schema_version" || field == "train_reps" ||
        field == "Frights" || field == "FightsWon" || field == "weight_int" ||
        parent == "base" || parent == "variation")
      return S::num_int64(int64_t(v));
    char buf[64];
    auto result = std::to_chars(buf, buf + 64, float(v));
    S n = S::utf8(buf, result.ptr - buf).replace("e+", "e");
    return n.contains(".") || n.contains("e") ? n : n + ".0";
  }
  if (v.get_type() == V::STRING) {
    bool literal = field == "kind" || field == "shelter" || field == "group" ||
                   field == "routine" || field == "do" || field == "GoTo" ||
                   field == "Alarm" || field == "curve" || field == "need" ||
                   field == "to" || field == "meaning" || field == "kinds" ||
                   field == "outsiders" || field == "unlock";
    return literal ? S(v) : quote(v);
  }
  if (v.get_type() == V::ARRAY) {
    A items = arr(v);
    if (field == "secs")
      return S("(") + print_ron(items[0], "float") + ", " +
             print_ron(items[1], "float") + ")";
    S out = "[";
    for (int i = 0; i < items.size(); i++) {
      out += "\n" + child;
      if (field == "first" || field == "next") {
        A edge = arr(items[i]);
        out += "(" + quote(edge[0]) + ", " + print_ron(edge[1], "weight_int") +
               ")";
      } else
        out += print_ron(items[i], field, depth + 1, "list");
      out += ",";
    }
    return out + (items.is_empty() ? S("") : "\n" + indent) + "]";
  }
  D d = obj(v);
  if (field == "do" || field == "group" || field == "curve" ||
      field == "unlock") {
    check(d.size() == 1, "invalid variant");
    S tag = d.keys()[0];
    V data = d[tag];
    if (data.get_type() == V::DICTIONARY)
      return print_ron(data, tag, depth, "variant");
    return tag + "(" + print_ron(data, tag, depth + 1) + ")";
  }
  S tag;
  if (parent == "variant")
    tag = field;
  else if (field == "root")
    tag = "NoeticSpecies";
  else if (field == "locomotion")
    tag = "Locomotion";
  else if (field == "senses")
    tag = "Senses";
  else if (field == "needs")
    tag = "NeedRates";
  else if (field == "health")
    tag = "HealthSpec";
  else if (field == "personality")
    tag = "PersonalityBase";
  else if (field == "scent_marks")
    tag = "ScentMarks";
  else if (field == "learning")
    tag = "LearningSpec";
  else if (field == "social")
    tag = "SocialSpec";
  else if (field == "ways")
    tag = "Way";
  else if (field == "when" && parent == "ways")
    tag = "WayWhen";
  else if (field == "stages")
    tag = "LifeStage";
  else if (field == "brain")
    tag = "Brain";
  else if (field == "choose")
    tag = "ChooseSpec";
  else if (field == "threat")
    tag = "ThreatBranch";
  else if (field == "steps")
    tag = "Step";
  else if (field == "reaction")
    tag = "ReactionNode";
  else if (field == "activity")
    tag = "Activity";
  else if (field == "skill")
    tag = "Ability";
  bool map = tag.is_empty(), traits = field == "base" || field == "variation";
  S out = map ? S("{") : tag + "(";
  A keys = d.keys();
  if (map && !traits)
    keys.sort();
  auto order = [&](A fields) {
    keys = A();
    for (int i = 0; i < fields.size(); i++)
      if (d.has(fields[i]))
        keys.push_back(fields[i]);
    check(d.size() == keys.size(), "unknown field in RON record");
  };
  if (field == "root")
    order(A::make("schema_version", "species", "color", "locomotion", "group",
                  "shelter", "routine", "senses", "needs", "health",
                  "personality", "quirks", "scent_marks", "stages", "learning",
                  "social", "sensors", "brain", "activities",
                  "animation_clips"));
  if (field == "social")
    order(A::make("strangers_m", "fade_per_h", "resources_per_h",
                  "company_per_h", "settle_h", "ways"));
  if (field == "brain")
    order(A::make("threat", "choose"));
  if (field == "stages")
    order(A::make("name", "until_h", "speed", "senses", "needs", "activities"));
  if (field == "ways")
    order(A::make("name", "when", "outsiders", "talks", "eats_kills", "shake"));
  for (int i = 0; i < keys.size(); i++) {
    S key = keys[i], slot = key;
    if (map)
      slot = field == "reactions"    ? "reaction"
             : field == "activities" ? "activity"
             : field == "abilities"  ? "skill"
                                     : "value";
    out += "\n" + child + (map && !traits ? quote(key) : key) + ": " +
           print_ron(d[key], slot, depth + 1, field) + ",";
  }
  if (!keys.is_empty())
    out += "\n" + indent;
  return out + (map ? "}" : ")");
}
} // namespace
D Simulation::load(const D &q) {
  S text = str(q, "text");
  check(text.utf8().length() <= 2 * 1024 * 1024, "species file exceeds 2 MiB");
  D sp = Reader(text).read();
  check(!sp.has("schema_version") || val(sp, "schema_version") == 1,
        "unsupported schema version");
  if (!sp.has("schema_version"))
    migrate(sp);
  A warnings;
  sp.merge(dict({{"quirks", A()},
                 {"animation_clips", D()},
                 {"scent_marks", dict({{"enabled", false},
                                       {"kinds", A()},
                                       {"meaning", A()},
                                       {"every_min", 40.},
                                       {"lasts_h", 48.}})}}));
  validate(sp, warnings);
  D learning = sub(sp, "learning");
  if (val(learning, "rate", .05f) == .05f &&
      val(learning, "max_shift", .5f) == .5f &&
      val(learning, "forget_per_h", .01f) == .01f &&
      sub(learning, "abilities").is_empty() &&
      sub(learning, "bounds").is_empty())
    sp.erase("learning");
  D abilities = sub(sub(sp, "learning"), "abilities");
  A names = abilities.keys();
  for (int j = 0; j < names.size(); j++) {
    D ability = obj(abilities[names[j]]);
    if (!ability.has("train_reps"))
      ability["train_reps"] = 10;
  }
  A ways = list(sub(sp, "social"), "ways");
  for (int j = 0; j < ways.size(); j++) {
    D way = obj(ways[j]),
      when = dict({{"min_scarcity", 0.},
                   {"max_scarcity", 100.},
                   {"min_violence", 0.},
                   {"max_violence", std::numeric_limits<float>::max()},
                   {"min_openness", -100.},
                   {"max_openness", 100.}});
    when.merge(sub(way, "when"), true);
    way["when"] = when;
    way.merge(dict({{"outsiders", "AsTheyAre"},
                    {"talks", true},
                    {"eats_kills", false},
                    {"shake", 1.}}));
  }
  D canonical = sp.duplicate(true);
  A acts = sub(canonical, "activities").values();
  for (int i = 0; i < acts.size(); i++) {
    A steps = list(obj(acts[i]), "steps");
    for (int j = 0; j < steps.size(); j++) {
      D step = obj(steps[j]);
      if (!step.has("anim"))
        step["anim"] = V();
    }
  }
  S ron = print_ron(canonical, "root");
  S key = str(sp, "species");
  if (!bool(q.get("validate_only", false))) {
    for (auto &[id, a] : agents)
      check(a.species != key,
            "remove live agents before replacing their brain");
    sp["diet"] = sub(q, "diet").duplicate(true);
    species[key] = sp;
  }
  return dict({{"species", key},
               {"max_health", val(sub(sp, "health"), "max")},
               {"clips", sub(sp, "animation_clips")},
               {"shelter", str(sp, "shelter")},
               {"stages", list(sp, "stages")},
               {"warnings", warnings},
               {"brain", sp["brain"]},
               {"activities", sp["activities"]},
               {"ron", ron}})
      .duplicate(true);
}
} // namespace fauna
