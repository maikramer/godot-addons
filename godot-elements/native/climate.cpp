// Climate model, seasonal curves and deterministic weather chain from
// bevy_elements (MIT).
#include "environment.hpp"
#include <godot_cpp/classes/json.hpp>
#include <limits>
namespace elements {
namespace {
using namespace std::chrono;
constexpr auto epoch = sys_days{year{2000} / 1 / 1};
struct Date {
  int y, m, d;
  double hour, day;
  Date(double now) {
    double i = floor(now / 24);
    auto date = epoch + days{int(i)};
    year_month_day civil(date);
    y = int(civil.year());
    m = unsigned(civil.month());
    d = unsigned(civil.day());
    hour = now - 24 * i;
    day = 1 + (date - sys_days{civil.year() / 1 / 1}).count() + hour / 24;
  }
  D data() const {
    D r;
    r["year"] = y;
    r["month"] = m;
    r["day"] = d;
    return r;
  }
  int season(bool south) const { return ((m % 12) / 3 + (south ? 2 : 0)) % 4; }
  D foliage(bool south) const {
    const char *names[] = {"Winter", "Spring", "Summer", "Autumn"};
    D r;
    double k = south ? fmod(day + 183, 365) : day;
    r["season"] = names[season(south)];
    r["year_fraction"] = (day - 1) / (year{y}.is_leap() ? 366 : 365);
    r["autumn"] = k <= 334 ? smooth(244, 288, k) : 0;
    r["leaf_fall"] = k < 182 ? 1 - smooth(91, 130, k) : smooth(288, 334, k);
    r["blossom"] = smooth(91, 110, k) * (1 - smooth(110, 130, k));
    return r;
  }
};
uint64_t mix64(uint64_t z) {
  z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
  z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
  return z ^ (z >> 31);
}
uint64_t hash64(uint64_t seed, uint64_t i) {
  return mix64(seed ^ (i * 0x9e3779b97f4a7c15ULL));
}
double fraction(uint64_t n) { return (n & 0xffffff) / 16777216.; }
constexpr const char *names[] = {
    "Clear", "PartlyCloudy", "Overcast", "Fog",      "Drizzle",
    "Rain",  "Thunderstorm", "Snow",     "Blizzard", "DustStorm"};
constexpr const char *keys[] = {"cover",   "mm_h",       "rh",    "wind",
                                "gust",    "visibility", "storm", "dust",
                                "delta_t", "snow_cap"};
constexpr const char *fields[] = {
    "cloud_cover", "precipitation_mm_h", "relative_humidity", "wind_speed_ms",
    "gustiness",   "visibility_m",       "storminess",        "dust"};
constexpr double targets[10][10] = {
    {0.05, 0.0, 0.50, 3.0, 0.20, 40000.0, 0.0, 0.0, 2.0},
    {0.40, 0.0, 0.60, 4.0, 0.30, 30000.0, 0.0, 0.0, 1.0},
    {0.95, 0.0, 0.75, 5.0, 0.30, 20000.0, 0.0, 0.0, -1.0},
    {0.60, 0.0, 0.99, 1.0, 0.05, 300.0, 0.0, 0.0, -1.0},
    {0.95, 0.5, 0.92, 4.0, 0.30, 5000.0, 0.0, 0.0, -2.0},
    {1.00, 4.0, 0.95, 7.0, 0.50, 3000.0, 0.0, 0.0, -3.0},
    {1.00, 25.0, 0.97, 14.0, 0.90, 1500.0, 6.0, 0.0, -5.0},
    {1.00, 1.5, 0.90, 4.0, 0.30, 1500.0, 0.0, 0.0, -4.0},
    {1.00, 4.0, 0.90, 18.0, 0.90, 200.0, 0.0, 0.0, -6.0},
    {0.30, 0.0, 0.15, 16.0, 0.80, 800.0, 0.0, 0.9, 3.0},
};
int preset(String name) {
  for (int i = 0; i < 10; i++)
    if (name.nocasecmp_to(names[i]) == 0)
      return i;
  if (name.nocasecmp_to("auto") == 0 || name.is_empty())
    return -1;
  throw std::invalid_argument("Unknown preset");
}
struct Climate {
  double mean, annual, diurnal, wet, storm, fog, dust, wind;
  static Climate read(String name) {
    if (name == "Temperate")
      return {11, 9, 5, .35, .05, .08, 0, 4};
    if (name == "Alpine")
      return {2, 10, 7, .4, .04, .06, 0, 6};
    if (name == "Tundra")
      return {-8, 18, 4, .25, 0, .05, 0, 7};
    if (name == "Desert")
      return {24, 9, 14, .03, .01, 0, .08, 5};
    if (name == "Tropical")
      return {27, 2, 6, .55, .2, .03, 0, 3};
    throw std::invalid_argument("Unknown climate");
  }
  double temperature(Date date, bool south) const {
    return mean +
           annual *
               cos(2 * pi * (date.day - 200 - (south ? 182 : 0)) / 365.25) +
           diurnal * cos(2 * pi * (date.hour - 15) / 24);
  }
  int next(int prev, int hour, bool south, uint64_t h) const {
    static const std::vector<int> near[] = {
        {1, 9, 3}, {0, 2, 9, 3}, {1, 4, 5, 7, 3}, {2, 0, 1}, {2},
        {2, 6},    {5},          {2, 8},          {7},       {0, 1}};
    Date date(hour);
    double temp = temperature(date, south);
    auto gated = [&](int i) {
      return (i == 7 || i == 8)   ? temp > 1
             : (i >= 4 && i <= 6) ? temp < -1
                                  : i == 9 && dust <= 0;
    };
    if (!gated(prev) && fraction(h >> 40) < .85)
      return prev;
    auto weight = [&](int i) {
      if (gated(i))
        return 0.;
      double w = targets[i][1] > 0 ? wet / .35 : 1;
      if (i == 6)
        w *= storm / .05 * (date.season(south) == 2 ? 1 : .3);
      if (i == 3)
        w *= .3 * fog / .08 *
             (date.hour >= 4 && date.hour <= 9 && targets[prev][2] > .85 ? 3
                                                                         : 1);
      if (i == 9)
        w *= .2 * dust / .08;
      return w;
    };
    double sum = 0;
    for (int i : near[prev])
      sum += weight(i);
    double pick = fraction(h >> 16) * sum;
    for (int i : near[prev])
      if ((pick -= weight(i)) < 0)
        return i;
    return gated(prev) ? 2 : prev;
  }
  D target(int index, P wind_dir, bool forced) const {
    D t;
    for (int j = 0; j < 10; j++)
      t[keys[j]] = targets[index][j];
    t["direction"] = arr(wind_dir);
    t["wind"] = targets[index][3] * wind / 4;
    t["snow_cap"] = forced && (index == 7 || index == 8) ? 1. : 0.;
    return t;
  }
};
struct BoltRandom {
  uint64_t seed;
  double draw() {
    return ((mix64(seed += 0x9E3779B97F4A7C15ULL) >> 11) + .5) /
           9007199254740992.;
  }
  float range(float a, float b) { return a + (b - a) * float(draw()); }
  int count(int a, int b) { return std::min(b, a + int(draw() * (b - a + 1))); }
  float normal() {
    double u = draw();
    return float(sqrt(-2 * log(u)) * cos(2 * pi * draw()));
  }
};
V deflect(V n, float theta, float phi) {
  float sign = std::copysign(1.f, n.z), a = -1 / (sign + n.z),
        b = n.x * n.y * a;
  V u(1 + sign * n.x * n.x * a, sign * b, -sign * n.x),
      v(b, sign + n.y * n.y * a, -n.y);
  return (n * std::cos(theta) +
          (u * std::cos(phi) + v * std::sin(phi)) * std::sin(theta))
      .normalized();
}
D bolt(const D &q) {
  Variant input = q.get("seed", 42);
  uint64_t seed = input.get_type() == Variant::STRING
                      ? strtoull(String(input).utf8().get_data(), nullptr, 10)
                      : uint64_t(input);
  BoltRandom rng{seed};
  A lines, times = A::make(0.), amps = A::make(1.);
  float height = std::clamp(val(q, "height", 850), 50., 4000.);
  struct Branch {
    V start, axis;
    int level;
    float width, glow;
  };
  std::vector<Branch> pending{{V(), V(0, 1, 0), 0, 1, 1}};
  for (size_t i = 0; i < pending.size(); i++) {
    auto [p, axis, level, width, glow] = pending[i];
    int count = 0;
    if (level) {
      width *= rng.range(.45, .6);
      glow *= rng.range(.45, .6);
      float angle = rng.range(.18, .75);
      axis = deflect(axis, angle, rng.range(0, 2 * pi));
      count = rng.count(10, 20);
    }
    A points = A::make(arr(p));
    for (int j = 0; level ? j < count : p.y < height; j++) {
      float theta = std::abs(16 + 8 * rng.normal()) * float(rad);
      V dir = deflect(axis, theta, rng.range(0, 2 * pi));
      p += dir * rng.range(5, 15);
      points.append(arr(p));
      if (level < 2 && rng.draw() < (level ? .025f : .15f))
        pending.push_back({p, dir, level + 1, width, glow});
    }
    lines.append(A::make(width, glow, points));
  }
  rng.seed = seed ^ 0x57424F4B45535452ULL;
  double time = 0;
  for (int n = rng.count(1, 3); n > 0; n--) {
    time += rng.range(.04, .08);
    times.append(time);
    amps.append(rng.range(.1, .25));
  }
  D r;
  r["channels"] = lines;
  r["times"] = times;
  r["amplitudes"] = amps;
  return r;
}
A lightning(D &state, uint64_t seed, double dt, double rate) {
  D strikes = state.get("strikes", D());
  uint64_t i = val(strikes, "index");
  seed = val(strikes, "seed", seed);
  auto draw = [&](int k) {
    return hash64(seed ^ 0x6c696768746e696eULL, i * 8 + k);
  };
  auto number = [&](int k) {
    return ((draw(k) >> 11) + .5) / 9007199254740992.;
  };
  double need = val(strikes, "need", -log(number(0))), time = 0,
         left = dt * rate;
  A records;
  while (left >= need && rate > 0 && records.size() < 64) {
    time += need / rate;
    left -= need;
    double radius = 8000 * sqrt(number(1)), angle = 2 * pi * number(2);
    records.append(A::make(A::make(radius * cos(angle), radius * sin(angle)),
                           String::num_uint64(draw(3)), time));
    ++i;
    need = -log(number(0));
  }
  strikes["index"] = i;
  strikes["need"] = need - left;
  strikes["seed"] = seed;
  state["strikes"] = strikes;
  return records;
}
void surface(D &state, D &r, double hours, double altitude) {
  D g = state.get("surface", D());
  double t = val(r, "temperature_c"), mm = val(r, "precipitation_mm_h"),
         snow = unit((2 - t) / 3), water = val(g, "snow_water_mm"),
         density = val(g, "snow_density", 100);
  double added = mm * snow * hours;
  if (added > 0)
    density = (water + added) / std::max(1e-6, water / density + added / 100);
  density = std::lerp(density, 300., 1 - exp(-hours / 72));
  water = std::max(0., water + added - std::max(t, 0.) * hours / 6.);
  double dry = .05 * (1 + val(r, "wind_speed_ms") / 5) *
               (1 + std::max(t, 0.) / 20) * (1 - val(r, "relative_humidity")) *
               (1 + std::max(0., sin(altitude * rad)));
  g["wetness"] = unit(val(g, "wetness") + hours * (mm * (1 - snow) * .5 - dry));
  g["snow_density"] = water > 0 ? density : 100;
  g["snow_water_mm"] = water;
  g["snow_depth_m"] = water / density;
  g["snow_cover"] = smooth(0, .05, water / density);
  for (auto key : {"wetness", "snow_depth_m", "snow_cover"})
    r[key] = g[key];
  r["snow_fraction"] = snow;
  state["surface"] = g;
}
D history(D &state, int window) {
  D h = state.get("history", D()), r, summary;
  A days = h.get("days", A());
  r["days"] = days.duplicate(true);
  r["today"] =
      h.has("today") ? Variant(D(h["today"]).duplicate(true)) : Variant();
  r["summary"] = Variant();
  int n = std::min(int(days.size()), std::clamp(window, 0, 31));
  if (!n)
    return r;
  double temp = 0, humidity = 0, rain = 0, snow = 0;
  int frost = 0, wet = 0, icing = 0;
  double hours = 0, low = std::numeric_limits<double>::infinity(), high = -low;
  for (int i = days.size() - n; i < days.size(); ++i) {
    D day = days[i];
    double h = val(day, "observed_hours");
    hours += h;
    low = std::min(low, val(day, "min_temperature_c"));
    high = std::max(high, val(day, "max_temperature_c"));
    temp += h * val(day, "mean_temperature_c");
    humidity += h * val(day, "mean_relative_humidity");
    rain += val(day, "precipitation_mm");
    snow += val(day, "snowfall_mm");
    frost += val(day, "min_temperature_c") < 0;
    icing += val(day, "max_temperature_c") < 0;
    wet += val(day, "precipitation_mm") >= 1;
  }
  if (hours <= 0)
    return r;
  summary["min_temperature_c"] = low;
  summary["max_temperature_c"] = high;
  summary["observed_hours"] = hours;
  summary["days"] = n;
  summary["mean_temperature_c"] = temp / hours;
  summary["mean_relative_humidity"] = humidity / hours;
  summary["precipitation_mm"] = rain;
  summary["snowfall_mm"] = snow;
  summary["wet_days"] = wet;
  summary["frost_days"] = frost;
  summary["icing_days"] = icing;
  r["summary"] = summary;
  return r;
}
void record(D &state, D r, double now, double hours) {
  D h = state.get("history", D());
  A days = h.get("days", A());
  D today = h.get("today", D());
  auto key = [](D date) {
    return 10000 * val(date, "year") + 100 * val(date, "month") +
           val(date, "day");
  };
  auto close = [&]() {
    if (!today.is_empty())
      days.append(today);
    today = D();
    if (days.size() > 31)
      days.pop_front();
  };
  if (hours < 0) {
    today = D();
    while (!days.is_empty() &&
           key(D(days.back()).get("date", D())) >= key(Date(now).data()))
      days.pop_back();
  } else if (hours > 24) {
    close();
    hours = 0;
  }
  for (double a = now - hours; a < now;) {
    Date date(a);
    double next = std::min(now, a + 24 - date.hour), dt = next - a;
    if (dt <= 0)
      break;
    if (!today.is_empty() && key(today["date"]) != key(date.data()))
      close();
    today["date"] = date.data();
    double t = val(r, "temperature_c"), n = val(today, "observed_hours");
    today["min_temperature_c"] =
        std::min(val(today, "min_temperature_c", t), t);
    today["max_temperature_c"] =
        std::max(val(today, "max_temperature_c", t), t);
    today["mean_temperature_c"] =
        std::lerp(val(today, "mean_temperature_c"), t, dt / (dt + n));
    today["mean_relative_humidity"] =
        std::lerp(val(today, "mean_relative_humidity"),
                  val(r, "relative_humidity"), dt / (dt + n));
    today["observed_hours"] = n + dt;
    today["precipitation_mm"] =
        val(today, "precipitation_mm") + dt * val(r, "precipitation_mm_h");
    today["snowfall_mm"] =
        val(today, "snowfall_mm") +
        dt * val(r, "precipitation_mm_h") * val(r, "snow_fraction");
    a = next;
  }
  if (!today.is_empty() && key(today["date"]) != key(Date(now).data()))
    close();
  h["days"] = days;
  h["today"] = today;
  if (today.is_empty())
    h.erase("today");
  state["history"] = h;
}
} // namespace
D Environment::run(const D &q) {
  String op = q.get("op", "");
  D r;
  if (op == "reset") {
    state.clear();
    restored = false;
    return r;
  }
  if (op == "bolt")
    return bolt(q);
  if (op == "history")
    return history(state, val(q, "days", 7));
  if (op == "save") {
    r["data"] = JSON::stringify(state, "", false, true);
    return r;
  }
  if (op == "restore") {
    Variant snapshot = JSON::parse_string(q.get("data", "{}"));
    if (snapshot.get_type() != Variant::DICTIONARY)
      throw std::invalid_argument("Invalid snapshot");
    D data = snapshot;
    if (data.get("director", Variant()).get_type() != Variant::DICTIONARY ||
        data.get("surface", Variant()).get_type() != Variant::DICTIONARY ||
        data.get("history", Variant()).get_type() != Variant::DICTIONARY ||
        data.get("strikes", Variant()).get_type() != Variant::DICTIONARY ||
        val(data.get("strikes", D()), "need") <= 0)
      throw std::invalid_argument("Invalid snapshot");
    // Older snapshots accumulated weighted sums for the open day.
    D h = data.get("history", D());
    if (h.has("today") && h["today"].get_type() == Variant::NIL)
      h.erase("today");
    D today = h.get("today", D());
    if (today.has("hours")) {
      double n = val(today, "hours");
      if (n <= 0)
        h.erase("today");
      else {
        today["observed_hours"] = n;
        today["mean_temperature_c"] = val(today, "temperature") / n;
        today["mean_relative_humidity"] = val(today, "humidity") / n;
        today["min_temperature_c"] = today.get("min_c", 0.);
        today["max_temperature_c"] = today.get("max_c", 0.);
        for (auto k : {"hours", "temperature", "humidity", "min_c", "max_c"})
          today.erase(k);
      }
    }
    state = data;
    restored = true;
    r["ok"] = true;
    return r;
  }
  auto y = year(int(std::clamp(val(q, "year", 2026), 1., 9999.)));
  auto m = month(unsigned(std::clamp(val(q, "month", 6), 1., 12.)));
  auto date = y / m / day(unsigned(std::clamp(val(q, "day", 21), 1., 31.)));
  if (!date.ok())
    date = y / m / last;
  double now = (sys_days(date) - epoch).count() * 24. +
               std::clamp(val(q, "hours", 8), -8e7, 8e7);
  Date clock(now);
  int index = floor(now);
  uint64_t seed = val(q, "seed");
  auto climate = Climate::read(q.get("profile", "Temperate"));
  bool south = val(q, "latitude", 50) < 0;
  D director = state.get("director", D());
  int scheduled = preset(director.get("scheduled", "Clear"));
  if (scheduled < 0)
    throw std::invalid_argument("Invalid schedule");
  int prev = val(director, "last_hour", index);
  if (index < prev || index - prev > 8784)
    prev = index;
  P wind = pair(director.get("scheduled_direction", A::make(1, 0)));
  D current = director.get("current", D()),
    transition = director.get("transition", D());
  int forced = preset(director.get("forced", "Auto").get_type() == Variant::NIL
                          ? String("Auto")
                          : String(director.get("forced", "Auto")));
  auto start = [&](int id, double at, double duration) {
    D to = climate.target(id, wind, forced >= 0);
    transition["from"] = current.is_empty() ? to : current;
    transition["to"] = to;
    transition["start_h"] = at;
    transition["duration_h"] = duration;
    transition["preset"] = names[id];
  };
  for (int i = prev + 1; i <= index; ++i) {
    uint64_t h = hash64(seed, i);
    int next = climate.next(scheduled, i, south, h);
    if (next != scheduled) {
      scheduled = next;
      wind = P(1, 0).rotated((fraction(mix64(h) >> 40) * 2 - 1) * 30 * rad);
      if (forced < 0 && op != "forecast")
        start(next, i, (20 + 40 * (h & 65535) / 65536.) / 60);
    }
  }
  if (op == "forecast") {
    A plan;
    int n = std::clamp(int(val(q, "count", 24)), 0, 8760);
    for (int i = 1; i <= n; ++i) {
      scheduled =
          climate.next(scheduled, index + i, south, hash64(seed, index + i));
      plan.append(names[scheduled]);
    }
    r["forecast"] = plan;
    return r;
  }
  int desired = preset(q.get("preset", "Auto"));
  if (transition.is_empty() || desired != forced) {
    forced = desired;
    start(forced < 0 ? scheduled : forced, now,
          std::clamp(val(q, "transition"), 0., 86400.) / 3600);
  }
  double duration = val(transition, "duration_h"),
         elapsed = now - val(transition, "start_h");
  double alpha =
      duration > 0 && elapsed >= 0 ? smooth(0, duration, elapsed) : 1;
  D from = transition["from"], to = transition["to"], blend;
  for (int i = 0; i < 10; ++i) {
    double v = std::lerp(val(from, keys[i]), val(to, keys[i]), alpha);
    blend[keys[i]] = v;
    if (i < 8)
      r[fields[i]] = v;
  }
  P dir =
      pair(from["direction"]).lerp(pair(to["direction"]), alpha).normalized();
  blend["direction"] = arr(dir);
  r["wind_direction"] = arr(dir);
  double temp = climate.temperature(clock, south) + val(blend, "delta_t");
  r["temperature_c"] =
      std::lerp(temp, std::min(temp, -2.), val(blend, "snow_cap"));
  r["snow_possible"] = 1.;
  r["weather"] = transition["preset"];
  r["scheduled"] = names[scheduled];
  director["scheduled"] = names[scheduled];
  director["scheduled_direction"] = arr(wind);
  director["forced"] = forced < 0 ? Variant() : Variant(names[forced]);
  director["current"] = blend;
  director["transition"] = transition;
  director["last_hour"] = index;
  state["director"] = director;
  r["date"] = clock.data();
  r["hour"] = clock.hour;
  r["season"] = clock.foliage(south);
  double delta = now - val(state, "last", now);
  D sky = celestial(q, 2451544.5 + (now - val(q, "utc")) / 24.,
                    clock.y + (clock.m - .5) / 12., val(r, "cloud_cover"),
                    !state.has("last") || fabs(delta) > 1. / 60);
  r["sky"] = sky;
  state["last"] = now;
  bool distant = restored && fabs(delta) > 1;
  restored = false;
  double hours = distant ? 0. : std::clamp(delta, 0., 24.);
  surface(state, r, hours, val(sky, "altitude"));
  record(state, r, now, distant && delta > 0 ? 25. : delta);
  r["strikes"] = lightning(state, seed, std::clamp(val(q, "dt"), 0., 10.),
                           val(r, "storminess") / 60.);
  return r;
}
} // namespace elements
