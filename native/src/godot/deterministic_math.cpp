#include "deterministic_math.h"

#include "../core/dmath.h"
#include "../core/drandom.h"

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

namespace current {

double DeterministicMath::sin(double x) { return dmath::sin(x); }
double DeterministicMath::cos(double x) { return dmath::cos(x); }
double DeterministicMath::atan(double x) { return dmath::atan(x); }
double DeterministicMath::atan2(double y, double x) { return dmath::atan2(y, x); }
double DeterministicMath::exp(double x) { return dmath::exp(x); }
double DeterministicMath::log(double x) { return dmath::log(x); }
double DeterministicMath::hypot(double a, double b) { return dmath::hypot(a, b); }
double DeterministicMath::hash01(int64_t a, int64_t b, int64_t c) { return current::hash01(uint64_t(a), uint64_t(b), uint64_t(c)); }

void DeterministicMath::_bind_methods() {
	const StringName cls = get_class_static();
	ClassDB::bind_static_method(cls, D_METHOD("sin", "x"), &DeterministicMath::sin);
	ClassDB::bind_static_method(cls, D_METHOD("cos", "x"), &DeterministicMath::cos);
	ClassDB::bind_static_method(cls, D_METHOD("atan", "x"), &DeterministicMath::atan);
	ClassDB::bind_static_method(cls, D_METHOD("atan2", "y", "x"), &DeterministicMath::atan2);
	ClassDB::bind_static_method(cls, D_METHOD("exp", "x"), &DeterministicMath::exp);
	ClassDB::bind_static_method(cls, D_METHOD("log", "x"), &DeterministicMath::log);
	ClassDB::bind_static_method(cls, D_METHOD("hypot", "a", "b"), &DeterministicMath::hypot);
	ClassDB::bind_static_method(cls, D_METHOD("hash01", "a", "b", "c"), &DeterministicMath::hash01, DEFVAL(0), DEFVAL(0));
}

} // namespace current
