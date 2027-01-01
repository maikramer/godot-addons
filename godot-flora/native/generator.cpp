#include "geometry.hpp"
#include <algorithm>
#include <charconv>
#include <cmath>
#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <map>

#include <string>
using namespace godot;
namespace flora {
namespace {
constexpr const char *common = "res://addons/godot_flora/templates/";
constexpr const char *local = "res://data/flora_templates/";
Dictionary error(String message) {
  Dictionary r;
  r["error"] = message;
  return r;
}
Variant load_data(String key, Dictionary &cache, bool retain = false) {
  if (retain && cache.has(key))
    return cache[key];
  // FileAccess avoids constructing or sharing Resource objects on a worker.
  if (!FileAccess::file_exists(key))
    return {};
  PackedByteArray payload = FileAccess::get_file_as_bytes(key);
  if (payload.size() < 5)
    return {};
  int64_t size = payload.decode_u32(0);
  if (size <= 0 || size > 256 * 1024 * 1024)
    return {};
  PackedByteArray bytes =
      payload.slice(4).decompress(size, FileAccess::COMPRESSION_ZSTD);
  if (bytes.size() != size)
    return {};
  Variant result = UtilityFunctions::bytes_to_var(bytes);
  if (retain)
    cache[key] = result;
  return result;
}
// The tree dialect uses nested maps and scalar fields. Record token spans so
// that a numeric inspector edit does not discard enums, pigments or optional
// sections.
struct Fields {
  struct Token {
    size_t begin, end;
    std::string name, value;
  };
  std::vector<Token> tokens;
  std::string text;
  std::map<std::string, std::string> scalar;
  bool valid = true;
  Fields(String source, bool yaml) : text(source.utf8().get_data()) {
    std::vector<std::string> path;
    size_t i = 0;
    while (i < text.size()) {
      char c = text[i];
      if (c == '#' || (c == '/' && text[i + 1] == '/')) {
        i = text.find('\n', i);
        continue;
      }
      if (!yaml && c == '(') {
        path.push_back("");
        ++i;
        continue;
      }
      if (!yaml && c == ')') {
        if (path.empty()) {
          valid = false;
          break;
        }
        path.pop_back();
        ++i;
        continue;
      }
      if (!isalpha((unsigned char)c) && c != '_') {
        ++i;
        continue;
      }
      size_t begin = i++;
      while (i < text.size() &&
             (isalnum((unsigned char)text[i]) || text[i] == '_'))
        ++i;
      auto name = text.substr(begin, i - begin);
      while (i < text.size() && (text[i] == ' ' || text[i] == '\t'))
        ++i;
      if (text[i] != ':')
        continue;
      if (yaml) {
        size_t line = text.rfind('\n', begin) + 1;
        size_t indent = (begin - line) / 2;
        if (indent > path.size()) {
          valid = false;
          break;
        }
        path.resize(indent);
      }
      ++i;
      while (i < text.size() && (text[i] == ' ' || text[i] == '\t'))
        ++i;
      auto start = i;
      while (i < text.size() && !isspace((unsigned char)text[i]) &&
             text[i] != ',' && text[i] != ')' && text[i] != '(')
        ++i;
      auto value = text.substr(start, i - start);
      std::string full;
      for (auto &part : path)
        if (!part.empty())
          full += part + ".";
      full += name;
      if (yaml)
        path.push_back(name);
      if (!yaml && text[i] == '(') {
        path.push_back(name);
        ++i;
      }
      if (!value.empty()) {
        tokens.push_back({start, i, full, value});
        scalar[full] = value;
      }
    }
    valid = valid && !tokens.empty() && (yaml || path.empty());
  }
  String write(Dictionary values, int32_t seed) const {
    auto output = text;
    for (auto it = tokens.rbegin(); it != tokens.rend(); ++it) {
      String name = it->name.c_str();
      if (name == "seed") {
        output.replace(it->begin, it->end - it->begin, std::to_string(seed));
        continue;
      }
      if (!values.has(name))
        continue;
      char buf[64];
      auto ptr = std::to_chars(buf, buf + sizeof(buf), float(values[name])).ptr;
      output.replace(it->begin, it->end - it->begin, buf, ptr - buf);
    }
    return String::utf8(output.c_str());
  }
};
Dictionary parameters(const Dictionary &q, Dictionary &cache, String &key,
                      bool &exact) {
  Dictionary index = load_data(String(common) + "catalog.flora", cache, true);
  if (index.is_empty())
    return error("Missing flora catalog");
  Dictionary templates = index["templates"];
  Dictionary catalog = index["catalog"];
  String format = q.get("format", ""), source = q.get("source", "");
  key = q.get("preset", "oak");
  Dictionary overrides = q.get("set", Dictionary());
  bool file = format == "ron" || format == "yaml";
  String root = common;
  if (file) {
    if (source.is_empty() || source.length() > 1024 * 1024)
      return error("Invalid tree source");
    Variant extra = load_data(String(local) + "catalog.flora", cache, true);
    if (extra.get_type() == Variant::DICTIONARY) {
      Dictionary world = Dictionary(extra)["templates"];
      for (auto id : world.keys()) {
        Dictionary t = world[id];
        if (t["source"] == source || t[format] == source) {
          templates = world;
          key = id;
          root = local;
          break;
        }
      }
    }
    if (root == common) {
      bool matched = false;
      for (auto id : templates.keys())
        if (Dictionary(templates[id])[format] == source) {
          matched = true;
          key = id;
          break;
        }
      if (!matched) {
        Fields parsed(source, format == "yaml");
        if (!parsed.valid)
          return error("Malformed tree source");
        double best = INFINITY;
        for (auto id : templates.keys()) {
          Dictionary t = templates[id], fields = t["fields"];
          double score = 0;
          for (auto &[path, text] : parsed.scalar) {
            String field = path.c_str();
            if (!fields.has(field))
              continue;
            auto x = float(fields[field]);
            double y = String(text.c_str()).to_float();
            score += std::min(1., std::abs(x - y) / (.001 + std::abs(x)));
          }
          if (score < best) {
            best = score;
            key = id;
          }
        }
      }
    }
  }
  if (!templates.has(key))
    return error("Unknown preset " + key);
  Dictionary original = templates[key], p = original.duplicate(true),
             fields = p["fields"];
  int32_t seed = int64_t(p["seed"]);
  bool custom = file && p[format] != source && p.get("source", "") != source;
  if (custom) {
    Fields parsed(source, format == "yaml");
    p[format] = source;
    bool any = false;
    for (auto &[path, text] : parsed.scalar) {
      String field = path.c_str(), value = text.c_str();
      if (field == "seed") {
        seed = value.to_int();
        any = true;
      }
      if (field == "style")
        p["style"] = value;
      if (field == "undergrowth")
        p["under"] = value == "true";
      if (fields.has(field)) {
        if (!value.is_valid_float())
          return error("Invalid number in " + field);
        if (float(fields[field]) != float(value.to_float()))
          fields[field] = float(value.to_float());
        any = true;
      }
    }
    if (!any)
      return error("Unknown tree schema");
    // Reject non-finite file input before it can determine loop bounds or array
    // sizes.
    for (Dictionary spec : Array(catalog["fields"])) {
      String path = spec["path"];
      if (!fields.has(path))
        continue;
      float v = fields[path];
      if (!std::isfinite(v))
        return error("Invalid number in " + path);
      if (v < float(spec["min"]) || v > float(spec["max"]))
        fields[path] = std::clamp(v, float(spec["min"]), float(spec["max"]));
    }
    for (auto [path, name] :
         {std::pair{"trunk_color", "wood"},
          {"foliage.color", "leaf"},
          {"foliage.autumn", "autumn"},
          {"foliage.blossom", "bloom"},
          {"foliage.fruit.color", "fruit"},
          {"foliage.shading.transmission_tint", "transmission"}}) {
      std::string k = path;
      if (parsed.scalar.count(k + ".red")) {
        Array rgb;
        for (auto component : {".red", ".green", ".blue"})
          rgb.push_back(
              String(parsed.scalar[k + component].c_str()).to_float());
        p[name] = rgb;
      } else if (parsed.scalar[k] == "None" || parsed.scalar[k] == "null")
        p[name] = Variant();
    }
    if (parsed.scalar["foliage.fruit"] == "None" ||
        parsed.scalar["foliage.fruit"] == "null") {
      p["fruit"] = Variant();
      p["fruit_shape"] = Variant();
    }
    if (parsed.scalar.count("foliage.fruit.shape"))
      p["fruit_shape"] = parsed.scalar["foliage.fruit.shape"].c_str();
  }
  for (auto id : overrides.keys()) {
    if (!fields.has(id))
      return error("Unknown field " + String(id));
    Variant v = overrides[id];
    if ((v.get_type() != Variant::INT && v.get_type() != Variant::FLOAT) ||
        !std::isfinite(double(v)))
      return error("Expected number");
    for (Dictionary spec : Array(catalog["fields"]))
      if (spec["path"] == id) {
        float value =
            std::clamp(float(v), float(spec["min"]), float(spec["max"]));
        fields[id] = String(spec["kind"]) == "Count" ? roundf(value) : value;
        break;
      }
  }
  int32_t variant = int64_t(q.get("variant", 0));
  if (q.has("seed"))
    seed = int64_t(q["seed"]);
  seed = int32_t(uint32_t(seed) + uint32_t(variant));
  exact = !custom && overrides.is_empty() &&
          seed == int32_t(int64_t(original["seed"]));
  key = root + key;
  String op = q.get("op", "");
  if (root == local && variant > 0 && variant < int(original["variants"]) &&
      overrides.is_empty() && !q.has("seed") && op != "state" && op != "gpu" &&
      op != "params") {
    key += "_" + String::num_int64(variant);
    exact = true;
  }
  p["seed"] = seed;
  if (!exact) {
    p["height"] = fields["trunk.height"];
    p["radius"] = fields["trunk.radius"];
    p["base"] = float(p["radius"]) * float(fields["trunk.flare"]) *
                (1.f + (float(fields["trunk.root_flare_count"]) > 0
                            ? float(fields["trunk.root_flare_spread"])
                            : 0.f));
    p["mature"] =
        float(p["mature"]) * float(fields["growth.maturity_age"]) /
        std::max(.001f,
                 float(Dictionary(original["fields"])["growth.maturity_age"]));
    p["smooth"] = fields["bark.smooth_below"];
    p["fissured"] = fields["bark.fissured_above"];
    for (auto group : {"wind", "shading"}) {
      Dictionary d = p[group];
      for (auto k : d.keys()) {
        String name =
            String(String(group) == "wind" ? "wind." : "foliage.shading.") +
            String(k);
        if (fields.has(name))
          d[k] = fields[name];
      }
    }
    if (op == "params") {
      for (auto f : {"ron", "yaml"})
        p[f] = Fields(p[f], String(f) == "yaml").write(fields, seed);
    }
  }
  p.erase("source");
  p.erase("variants");
  return p;
}
PackedByteArray growth_table(String key, float age, float mature,
                             Dictionary &cache) {
  Array frames = load_data(key + "_growth.flora", cache, true);
  if (frames.is_empty())
    return {};
  float time =
      (frames.size() - 1) *
      (age < 0 ? 1.f : std::clamp(age / std::max(.001f, mature), 0.f, 1.f));
  int index = int(time);
  PackedByteArray first = frames[index];
  float t = time - index;
  if (t <= 0 || index + 1 >= frames.size())
    return first;
  PackedByteArray second = frames[index + 1];
  if (first.size() != second.size() || first.size() < 16)
    return first;
  auto a = first.to_float32_array(), b = second.to_float32_array();
  float *x = a.ptrw();
  auto *y = b.ptr();
  int nodes = int(x[0]);
  for (int i = 3; i < a.size(); ++i) {
    // Flags and the negative flush sentinel are discrete fields.
    if (i >= 4 && i < 4 + 20 * nodes) {
      int slot = (i - 4) % 20;
      if (slot == 19 || (slot == 7 && (x[i] < 0 || y[i] < 0)))
        continue;
    }
    x[i] += (y[i] - x[i]) * t;
  }
  return a.to_byte_array();
}
} // namespace
static void add_switches(Dictionary &p, const Dictionary &q) {
  // Parse categorical switches once, outside the per-vertex generation loops.
  String format = q.get("format", "ron");
  if (format != "yaml")
    format = "ron";
  Fields features(p[format], format == "yaml");
  Dictionary switches;
  for (auto &[key, value] : features.scalar)
    switches[String(key.c_str())] = String(value.c_str());
  p["switches"] = switches;
}
Dictionary generate(const Dictionary &q, Dictionary &cache) {
  String op = q.get("op", "");
  for (auto field :
       {"cut", "top", "depth", "age", "keep1", "keep2", "min1", "min2"}) {
    if (q.has(field) && !std::isfinite(float(q[field])))
      return error(String("Invalid ") + field);
  }
  if (op == "catalog") {
    Dictionary index = load_data(String(common) + "catalog.flora", cache, true);
    if (!index.has("catalog"))
      return error("Missing flora catalog");
    return Dictionary(index["catalog"]).duplicate(true);
  }
  if (op == "scatter")
    return scatter(q);
  if (op == "fruit" || op == "veins") {
    String shape = op == "veins" ? String("veins") : String(q.get("shape", ""));
    if (op == "fruit" && shape != "Cone" && shape != "Nut" && shape != "Round")
      return error("Unknown fruit");
    return load_data(String(common) + shape + ".flora", cache);
  }
  if (op == "log" && float(q.get("top", float(q.get("cut", .7f)) + 2.f)) <=
                         float(q.get("cut", .7f)))
    return error("Log has no length");
  if (op != "params" && op != "tree" && op != "pool" && op != "gpu" &&
      op != "state" && op != "log" && op != "stump" && op != "notch" &&
      op != "fallen")
    return error("Unknown operation " + op);
  String key;
  bool exact = false;
  Dictionary p = parameters(q, cache, key, exact);
  if (!p.has("error") && op == "params" && bool(q.get("switches", false)))
    add_switches(p, q);
  if (p.has("error") || op == "params")
    return p;
  float age = q.get("age", -1.f), mature = p["mature"];
  bool gpu = op == "gpu" || op == "state";
  if (!gpu && age >= 0 && age < mature)
    exact = false;
  if (op == "pool" &&
      (q.has("keep1") || q.has("keep2") || q.has("min1") || q.has("min2")))
    exact = false;
  Dictionary r;
  Array surfaces;
  surfaces.resize(12);
  if (exact) {
    if (op != "state") {
      r = load_data(key + (gpu ? "_gpu.flora" : ".flora"), cache);
      if (!r.has("surfaces"))
        return error("Missing tree resource " + key);
      surfaces = r["surfaces"];
      if (op != "pool")
        for (int i = 4; i < 12; ++i)
          surfaces[i] = Variant();
    }
    if (gpu) {
      PackedByteArray state = growth_table(key, age, mature, cache);
      if (state.is_empty())
        return error("Missing growth data " + key);
      r["state"] = state;
    }
  } else {
    r = p.duplicate();
    r.erase("fields");
    r.erase("ron");
    r.erase("yaml");
    add_switches(p, q);
    grow(r, p, q);
    surfaces = r["surfaces"];
  }
  cut(surfaces, q);
  r["surfaces"] = surfaces;
  return r;
}
} // namespace flora
