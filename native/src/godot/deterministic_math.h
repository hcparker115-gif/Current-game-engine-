// Godot binding for the deterministic maths kit (src/core/dmath.h, drandom.h):
// static functions GDScript can use where results must replay identically on
// every platform (lockstep, replays, simulation rules).
#pragma once

#include <godot_cpp/classes/object.hpp>

namespace current {

class DeterministicMath : public godot::Object {
	GDCLASS(DeterministicMath, godot::Object)

public:
	static double sin(double x);
	static double cos(double x);
	static double atan(double x);
	static double atan2(double y, double x);
	static double exp(double x);
	static double log(double x);
	static double hypot(double a, double b);
	static double hash01(int64_t a, int64_t b, int64_t c);

protected:
	static void _bind_methods();
};

} // namespace current
