// Ephemerides and Vael exposure model adapted from bevy_elements 0.8.1 (MIT).
#include "environment.hpp"
namespace elements {
namespace {
double sin(double x) { return std::sin(x * rad); }
double cos(double x) { return std::cos(x * rad); }
double wrap(double x) { return x - 360 * floor(x / 360); }
double delta_t_seconds(double y) {

  if (y >= 1900.0 && y < 1920.0) {
    double t = y - 1900.0;
    return -2.79 + 1.494119 * t - 0.0598939 * t * t + 0.0061966 * t * t * t -
           0.000197 * t * t * t * t;
  } else if (y >= 1920.0 && y < 1941.0) {
    double t = y - 1920.0;
    return 21.20 + 0.84493 * t - 0.076100 * t * t + 0.0020936 * t * t * t;
  } else if (y >= 1941.0 && y < 1961.0) {
    double t = y - 1950.0;
    return 29.07 + 0.407 * t - t * t / 233.0 + t * t * t / 2547.0;
  } else if (y >= 1961.0 && y < 1986.0) {
    double t = y - 1975.0;
    return 45.45 + 1.067 * t - t * t / 260.0 - t * t * t / 718.0;
  } else if (y >= 1986.0 && y < 2005.0) {
    double t = y - 2000.0;
    return 63.86 + 0.3345 * t - 0.060374 * t * t + 0.0017275 * t * t * t +
           0.000651814 * t * t * t * t + 0.00002373599 * t * t * t * t * t;
  } else if (y >= 2005.0 && y < 2050.0) {
    double t = y - 2000.0;
    return 62.92 + 0.32217 * t + 0.005589 * t * t;
  } else if (y >= 2050.0 && y < 2150.0) {
    double u = (y - 1820.0) / 100.0;
    return -20.0 + 32.0 * u * u - 0.5628 * (2150.0 - y);
  } else {
    double u = (y - 1820.0) / 100.0;
    return -20.0 + 32.0 * u * u;
  }
}
constexpr int MOON_LR[][6] = {
    {0, 0, 1, 0, 6288774, -20905355},
    {2, 0, -1, 0, 1274027, -3699111},
    {2, 0, 0, 0, 658314, -2955968},
    {0, 0, 2, 0, 213618, -569925},
    {0, 1, 0, 0, -185116, 48888},
    {0, 0, 0, 2, -114332, -3149},
    {2, 0, -2, 0, 58793, 246158},
    {2, -1, -1, 0, 57066, -152138},
    {2, 0, 1, 0, 53322, -170733},
    {2, -1, 0, 0, 45758, -204586},
    {0, 1, -1, 0, -40923, -129620},
    {1, 0, 0, 0, -34720, 108743},
    {0, 1, 1, 0, -30383, 104755},
    {2, 0, 0, -2, 15327, 10321},
    {0, 0, 1, 2, -12528, 0},
    {0, 0, 1, -2, 10980, 79661},
    {4, 0, -1, 0, 10675, -34782},
    {0, 0, 3, 0, 10034, -23210},
    {4, 0, -2, 0, 8548, -21636},
    {2, 1, -1, 0, -7888, 24208},
    {2, 1, 0, 0, -6766, 30824},
    {1, 0, -1, 0, -5163, -8379},
    {1, 1, 0, 0, 4987, -16675},
    {2, -1, 1, 0, 4036, -12831},
    {2, 0, 2, 0, 3994, -10445},
    {4, 0, 0, 0, 3861, -11650},
    {2, 0, -3, 0, 3665, 14403},
    {0, 1, -2, 0, -2689, -7003},
    {2, 0, -1, 2, -2602, 0},
    {2, -1, -2, 0, 2390, 10056},
    {1, 0, 1, 0, -2348, 6322},
    {2, -2, 0, 0, 2236, -9884},
    {0, 1, 2, 0, -2120, 5751},
    {0, 2, 0, 0, -2069, 0},
    {2, -2, -1, 0, 2048, -4950},
    {2, 0, 1, -2, -1773, 4130},
    {2, 0, 0, 2, -1595, 0},
    {4, -1, -1, 0, 1215, -3958},
    {0, 0, 2, 2, -1110, 0},
    {3, 0, -1, 0, -892, 3258},
    {2, 1, 1, 0, -810, 2616},
    {4, -1, -2, 0, 759, -1897},
    {0, 2, -1, 0, -713, -2117},
    {2, 2, -1, 0, -700, 2354},
    {2, 1, -2, 0, 691, 0},
    {2, -1, 0, -2, 596, 0},
    {4, 0, 1, 0, 549, -1423},
    {0, 0, 4, 0, 537, -1117},
    {4, -1, 0, 0, 520, -1571},
    {0, 0, 2, -2, -381, -4421},
    {2, 0, -1, -2, 0, 8752},
};
constexpr int MOON_B[][5] = {
    {0, 0, 0, 1, 5128122}, {0, 0, 1, 1, 280602},  {0, 0, 1, -1, 277693},
    {2, 0, 0, -1, 173237}, {2, 0, -1, 1, 55413},  {2, 0, -1, -1, 46271},
    {2, 0, 0, 1, 32573},   {0, 0, 2, 1, 17198},   {2, 0, 1, -1, 9266},
    {0, 0, 2, -1, 8822},   {2, -1, 0, -1, 8216},  {2, 0, -2, -1, 4324},
    {2, 0, 1, 1, 4200},    {2, 1, 0, -1, -3359},  {2, -1, -1, 1, 2463},
    {2, -1, 0, 1, 2211},   {2, -1, -1, -1, 2065}, {0, 1, -1, -1, -1870},
    {4, 0, -1, -1, 1828},  {0, 1, 0, 1, -1794},   {0, 0, 0, 3, -1749},
    {0, 1, -1, 1, -1565},  {1, 0, 0, 1, -1491},   {0, 1, 1, 1, -1475},
    {0, 1, 1, -1, -1410},  {0, 1, 0, -1, -1344},  {1, 0, 0, -1, -1335},
    {0, 0, 3, 1, 1107},    {4, 0, 0, -1, 1021},   {4, 0, -1, 1, 833},
    {0, 0, 1, -3, 777},    {4, 0, -2, 1, 671},    {2, 0, 0, -3, 607},
    {2, 0, 2, -1, 596},
};
struct Body {
  double ra, dec, distance, lambda;
};
Body lunar(double t, double eps, double dpsi) {

  double lp = 218.3164477 + 481267.88123421 * t - 0.0015786 * t * t +
              t * t * t / 538841.0 - t * t * t * t / 65194000.0;
  double d = 297.8501921 + 445267.1114034 * t - 0.0018819 * t * t +
             t * t * t / 545868.0 - t * t * t * t / 113065000.0;
  double m = 357.5291092 + 35999.0502909 * t - 0.0001536 * t * t +
             t * t * t / 24490000.0;
  double mp = 134.9633964 + 477198.8675055 * t + 0.0087414 * t * t +
              t * t * t / 69699.0 - t * t * t * t / 14712000.0;
  double f = 93.272095 + 483202.0175233 * t - 0.0036539 * t * t -
             t * t * t / 3526000.0 + t * t * t * t / 863310000.0;
  double a1 = 119.75 + 131.849 * t;
  double a2 = 53.09 + 479264.29 * t;
  double a3 = 313.45 + 481266.484 * t;
  double e = 1.0 - 0.002516 * t - 0.0000074 * t * t;

  auto ecc = [&](int i) { return i == 0 ? 1. : abs(i) == 1 ? e : e * e; };
  double sl = 0, sr = 0, sb = 0;
  for (auto &[cd, cm, cmp, cf, l, r] : MOON_LR) {
    double arg = d * cd + m * cm + mp * cmp + f * cf;
    sl += l * ecc(cm) * sin(arg);
    sr += r * ecc(cm) * cos(arg);
  }
  for (auto &[cd, cm, cmp, cf, b] : MOON_B)
    sb += b * ecc(cm) * sin(d * cd + m * cm + mp * cmp + f * cf);
  sl += 3958.0 * sin(a1) + 1962.0 * sin(lp - f) + 318.0 * sin(a2);
  sb += -2235.0 * sin(lp) + 382.0 * sin(a3) + 175.0 * sin(a1 - f) +
        175.0 * sin(a1 + f) + 127.0 * sin(lp - mp) - 115.0 * sin(lp + mp);

  double lambda = lp + sl * 1e-6 + dpsi, beta = sb * 1e-6;
  return {
      atan2(sin(lambda) * cos(eps) - tan(beta * rad) * sin(eps), cos(lambda)) /
          rad,
      asin(sin(beta) * cos(eps) + cos(beta) * sin(eps) * sin(lambda)) / rad,
      385000.56 + sr * .001, lambda};
}
Body solar(double t, double eps0) {

  double l0 = 280.46646 + 36000.76983 * t + 0.0003032 * t * t;
  double m = 357.52911 + 35999.05029 * t - 0.0001537 * t * t;
  double e = 0.016708634 - 0.000042037 * t - 0.0000001267 * t * t;
  double c = (1.914602 - 0.004817 * t - 0.000014 * t * t) * sin(m) +
             (0.019993 - 0.000101 * t) * sin(2.0 * m) + 0.000289 * sin(3.0 * m);
  double true_long = l0 + c;
  double nu = m + c;
  double r_au = 1.000001018 * (1.0 - e * e) / (1.0 + e * cos(nu));
  double omega = 125.04 - 1934.136 * t;
  double lambda = true_long - 0.00569 - 0.00478 * sin(omega);
  double eps = eps0 + 0.00256 * cos(omega);

  return {atan2(cos(eps) * sin(lambda), cos(lambda)) / rad,
          asin(sin(eps) * sin(lambda)) / rad, r_au * 149597870.7, lambda};
}
double threshold(double la) {
  double x = log10(std::max(la, 1e-12));
  if (x < -3.94)
    return -2.86;
  if (x < -1.44)
    return pow(.405 * x + 1.6, 2.18) - 2.86;
  if (x < -.0184)
    return x - .395;
  if (x < 1.9)
    return pow(.249 * x + .65, 2.7) - .72;
  return x - 1.255;
}
double glow(double alt) {
  constexpr double levels[][2] = {

      {-13.91, 4.648e-5}, {-12.04, 1.079e-3}, {-10.70, 1.057e-2},
      {-9.29, 1.054e-1},  {-8.19, 5.721e-1},  {-7.05, 3.063},
      {-6.28, 9.431},     {-5.49, 2.301e1},   {-3.87, 9.334e1},
      {-2.20, 3.878e2},   {-0.49, 1.981e3},   {2.18, 4.476e3},
      {6.81, 8.167e3},    {11.65, 1.069e4},   {27.02, 1.432e4},
      {65.40, 1.524e4},   {90.0, 1.524e4},
  };
  auto last = levels[0];
  for (auto &r : levels) {
    if (alt <= r[0])
      return r == last ? r[1]
                       : exp(std::lerp(log(last[1]), log(r[1]),
                                       (alt - last[0]) / (r[0] - last[0])));
    last = r;
  }
  return last[1];
}
} // namespace
D celestial(const D &q, double jd, double year, double cover, bool jump) {
  double lat = std::clamp(val(q, "latitude", 50), -90., 90.),
         t = (jd + delta_t_seconds(year) / 86400. - 2451545.) / 36525.;

  double omega = 125.04452 - 1934.136261 * t;
  double l = 280.4665 + 36000.7698 * t;
  double lp = 218.3165 + 481267.8813 * t;
  double dpsi = (-17.20 * sin(omega) - 1.32 * sin(2.0 * l) -
                 0.23 * sin(2.0 * lp) + 0.21 * sin(2.0 * omega)) /
                3600.0;
  double deps = (9.20 * cos(omega) + 0.57 * cos(2.0 * l) +
                 0.10 * cos(2.0 * lp) - 0.09 * cos(2.0 * omega)) /
                3600.0;
  double eps0 =
      23.0 + 26.0 / 60.0 + 21.448 / 3600.0 +
      (-46.8150 * t - 0.00059 * t * t + 0.001813 * t * t * t) / 3600.0;

  double eps = eps0 + deps, d = jd - 2451545., tu = d / 36525.;
  double lst =
      wrap(280.46061837 + 360.98564736629 * d + .000387933 * tu * tu -
           tu * tu * tu / 38710000. + dpsi * cos(eps) + val(q, "longitude"));
  auto sun = solar(t, eps0), moon = lunar(t, eps, dpsi);
  auto altitude = [&](Body b) {
    return asin(std::clamp(sin(lat) * sin(b.dec) +
                               cos(lat) * cos(b.dec) * cos(lst - b.ra),
                           -1., 1.)) /
           rad;
  };
  auto azimuth = [&](Body b) {
    return wrap(atan2(sin(lst - b.ra), cos(lst - b.ra) * sin(lat) -
                                           tan(b.dec * rad) * cos(lat)) /
                    rad +
                180);
  };
  double alt = altitude(sun), az = azimuth(sun), geo = altitude(moon);
  double ma =
      atan2(sin(geo) * moon.distance - 6378.137, cos(geo) * moon.distance) /
      rad;
  auto apparent = [](double a) {
    return a < -.8333 ? a
                      : a + 1.02 / (60 * tan((a + 10.3 / (a + 5.11)) * rad));
  };
  auto dir = [&](double a, double z) {
    a = apparent(a);
    return A::make(cos(a) * sin(z), sin(a), -cos(a) * cos(z));
  };
  auto factor = [&](double a) {
    a = apparent(a);
    double u = sin(a), x = 753.66156,
           m = (x + 1) * std::cos(asin(x * cos(a) / (x + 1))) - x * u;
    return std::max(0., exp(-.21 * m) * u +
                            .0289 * exp(-.042 * m) * (1 + (a + 90) * u * rad));
  };
  double psi =
      acos(std::clamp(sin(sun.dec) * sin(moon.dec) +
                          cos(sun.dec) * cos(moon.dec) * cos(sun.ra - moon.ra),
                      -1., 1.));
  double phase = atan2(sun.distance * std::sin(psi),
                       moon.distance - sun.distance * std::cos(psi)) /
                 rad;
  double lux = .31331 * pow(10., -.4 * (.026 * phase + 4e-9 * pow(phase, 4)));
  // The shader and the reference photometry both subtract in single precision.
  double beam = 1.f - std::pow(float(unit(cover)), 3.4f), diffuse = .25 * (1 - beam),
         total = beam + diffuse;
  double night = 1 - smooth(-9, -1, alt),
         mix = smooth(2, -1, alt) * (.12 + .88 * night);
  double played = lux * std::clamp(val(q, "moon_gain", 20000), 0., 1e7) *
                  smooth(0, std::max(1., val(q, "moon_full", 5)), ma);
  double twilight = alt >= 0    ? 1
                    : alt >= -6 ? exp(.44 * alt)
                    : alt > -18 ? exp(-2.64 + .983 * (alt + 6))
                                : 0;
  double sunlux = 130000 * twilight *
                  std::lerp(total, beam, unit(.5 + alt * rad / .00930842));
  double meter = (130000 * factor(alt) + lux * factor(ma)) * total + .0005;
  double sl = alt > -18 ? 130000 * factor(alt) * diffuse : 0,
         ml = ma > -.5 ? played * factor(ma) * diffuse : 0;
  double air =
      .0005 *
      std::lerp(1., std::clamp(val(q, "night_gain", 3e6), 1., 1e9), mix);
  V tint = V(1, 1, 1).lerp(V(1, .55, .3),
                           unit(alt >= 0 ? 1 - alt / 10 : 1 + alt / 6));
  V ambient = tint * sl + V(.88, .92, 1) * ml + V(.72, .95, 1.28) * air;
  ambient /= ambient.dot(V(.2126, .7152, .0722));
  double floor_ev =
      val(q, "floor_ev", 8) + (.6 + 3.64 * night) * (1 - night) * (1 - night);
  double ev =
      -log2(.012 * pow(10., threshold(50) - threshold(.18 * meter / pi)));
  // Rotate the J2000 catalog into east, up, south, correcting precession.
  auto local = [&](V p) {
    double n = p.x * cos(lst) + p.y * sin(lst);
    return V(-p.x * sin(lst) + p.y * cos(lst), n * cos(lat) + p.z * sin(lat),
             n * sin(lat) - p.z * cos(lat));
  };
  double zeta = (2306.2181 * t + .30188 * t * t + .017998 * t * t * t) / 3600,
         z = (2306.2181 * t + 1.09468 * t * t + .018203 * t * t * t) / 3600,
         theta = (2004.3109 * t - .42665 * t * t - .041833 * t * t * t) / 3600;
  A stars;
  for (V axis : {V(1, 0, 0), V(0, 1, 0), V(0, 0, 1)})
    stars.append_array(arr(local(axis.rotated(V(0, 0, 1), zeta * rad)
                                     .rotated(V(0, 1, 0), -theta * rad)
                                     .rotated(V(0, 0, 1), z * rad))));
  D r;
  r["stars"] = stars;
  r["pole"] = arr(local({0, float(-sin(eps)), float(cos(eps))}));
  r["sun"] = dir(alt, az);
  r["altitude"] = alt;
  r["azimuth"] = az;
  r["moon"] = dir(ma, azimuth(moon));
  r["moon_altitude"] = ma;
  r["phase"] = wrap(moon.lambda - sun.lambda) / 360;
  r["illuminated"] = (1 + cos(phase)) / 2;
  r["diameter"] = 2 * asin(1737.4 / (moon.distance - 6378.137 * sin(ma))) / rad;
  r["moon_lux"] = lux;
  r["played_moon_lux"] = played;
  r["moon_light_lux"] = played * beam;
  r["sun_lux"] = sunlux;
  r["meter"] = meter;
  r["ev"] = std::max({floor_ev, ev, log2(glow(alt) * beam / 3.84)});
  r["ev_floor"] = floor_ev;
  r["jump"] = jump;
  r["night"] = night;
  r["warm"] = smooth(24, 8, alt);
  r["daylight"] = smooth(-3, 10, alt);
  r["sun_color"] = arr(tint);
  r["ambient_color"] = arr(ambient);
  r["ambient_lux"] = sl + ml + air;
  r["cloud_luma"] = (sl + ml + .0005) / pi;
  r["beam"] = beam;
  return r;
}
} // namespace elements
