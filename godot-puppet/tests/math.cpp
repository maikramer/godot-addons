#include "../native/drive.hpp"
#include <iostream>
using namespace puppet;

int main() {
  int failures = 0, count = 0;
  auto check = [&](bool success, const char *msg) {
    ++count;
    if (!success) {
      std::cerr << "FAIL " << msg << "\n";
      ++failures;
    }
  };
  for (int hz : {30, 60, 120}) {
    float dt = 1.f / hz;
    Vector3 pos = Y, vel;
    for (int tick = 0; tick < hz; tick++) {
      vel += servo(190, 1, -pos, vel, dt) * dt;
      pos += vel * dt;
    }
    check(pos.length() < .0001f && vel.length() < .0001f, "implicit pin stability");
    MotorPool pool;
    bool bounded = true;
    for (int tick = 0; tick < hz * 6; tick++) {
      pool.demand = 1;
      pool.step(dt);
      bounded &= pool.active >= 0 && pool.fatigued >= 0 && pool.active + pool.fatigued < 1.00001f;
      if (tick == hz / 4) {
        check(pool.scale() == 1, "short effort preserves strength");
      }
    }
    check(bounded, "bounded motor recruitment");
    check(pool.scale() >= .82f && pool.scale() < .95f, "prolonged effort reduces strength");
    for (int tick = 0; tick < hz * 5; tick++) {
      pool.step(dt);
    }
    check(pool.scale() == 1 && pool.active < .001f && pool.fatigued < .01f, "motor recovery");
  }
  check(hill(-20) > 1 && hill(0) == 1 && hill(25) < 1 && hill(1000) >= .30f,
        "Hill velocity envelope");
  auto hull = convex_hull({{-.25f, .15f},
                           {-.15f, .15f},
                           {-.25f, -.15f},
                           {-.15f, -.15f},
                           {.25f, .15f},
                           {.15f, .15f},
                           {.25f, -.15f},
                           {.15f, -.15f}});
  check(hull.size() == 4 && signed_distance(hull, {}) < 0, "convex support polygon");
  check(signed_distance(hull, {0, .5f}) > 0 && std::isinf(signed_distance({}, {})),
        "distance outside support");
  check(limit_tilt(Y, Y, .65f) == Y && std::abs(limit_tilt(X, Y, .65f).angle_to(Y) - .65f) < .001f,
        "floor normal cap");
  check(std::abs(capture_offset(X * .1f, 1, 10).length() - .1f / std::sqrt(10.f)) < .0001f,
        "low speed capture");
  check(capture_offset(X * 10, 1, 10).length() > 10 / std::sqrt(10.f), "high speed capture");
  Vector3 mid = two_bone({}, X, 1, 1, Y);
  check(mid.y > 0 && std::abs(mid.length() - 1) < 1e-5 && std::abs((mid - X).length() - 1) < 1e-5,
        "two bone lengths and pole");
  check(two_bone({}, {}, 0, 0, Y).is_finite(), "zero length chain");
  Quaternion aimed = align_hinge(Quaternion(Y, 1.8f), Y, X, Z, X);
  check(aimed.xform(Y).is_equal_approx(Z) && aimed.xform(X).is_equal_approx(X), "hinge twist");
  Quaternion turn = align_hinge(Quaternion(), Z, Y, -Z, Y);
  check(turn.xform(Z).is_equal_approx(-Z) && turn.xform(Y).is_equal_approx(Y), "half turn");
  check(rotation_error(-turn, turn).is_zero_approx(), "antipodal quaternion");
  for (int i = 1; i < 16; i++) {
    check(parent[i] >= 0 && parent[i] < i, "parents first");
  }
  std::cout << "Controller math: " << count << " checks / " << failures << " failures\n";
  return failures ? 1 : 0;
}
