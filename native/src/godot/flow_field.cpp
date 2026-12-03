#include "flow_field.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <chrono>
#include <cmath>
#include <limits>

using namespace godot;

namespace current {

static const Vector2i NO_CELL(-1, -1);

#define NEEDS_GRID(ret) ERR_FAIL_COND_V_MSG(g_.width() == 0, ret, "FlowField: call configure() first")
#define NEEDS_BUILD(ret) \
	NEEDS_GRID(ret);     \
	ERR_FAIL_COND_V_MSG(!built_, ret, "FlowField: call rebuild() after setting goals")

float FlowField::to_cells(int32_t d) {
	return d >= GridField::UNREACHABLE ? std::numeric_limits<float>::infinity() : float(d) / float(GridField::STRAIGHT);
}

void FlowField::configure(const Vector2i &size, float cell_size) {
	ERR_FAIL_COND_MSG(size.x <= 0 || size.y <= 0 || size.x > MAX_SIDE || size.y > MAX_SIDE,
			vformat("FlowField.configure: size %s must be between 1 and %d on each side", size, MAX_SIDE));
	ERR_FAIL_COND_MSG(int64_t(size.x) * size.y > MAX_CELLS,
			vformat("FlowField.configure: %d cells is more than the limit of %d", int64_t(size.x) * size.y, MAX_CELLS));
	ERR_FAIL_COND_MSG(!std::isfinite(cell_size) || cell_size <= 0.0f, "FlowField.configure: cell_size must be a positive number");
	g_.resize(size.x, size.y, cell_size);
	blocked_.assign(size_t(size.x) * size.y, 0);
	g_.set_goal({});
	built_ = false;
}

void FlowField::set_blocked(const PackedByteArray &blocked) {
	NEEDS_GRID();
	ERR_FAIL_COND_MSG(blocked.size() != int64_t(blocked_.size()),
			vformat("FlowField.set_blocked: expected %d bytes (one per cell), got %d", int64_t(blocked_.size()), blocked.size()));
	for (int64_t i = 0; i < blocked.size(); i++) blocked_[i] = blocked[i] != 0;
	g_.set_blocked(blocked_);
}

void FlowField::set_costs(const PackedByteArray &costs) {
	NEEDS_GRID();
	ERR_FAIL_COND_MSG(!costs.is_empty() && costs.size() != int64_t(blocked_.size()),
			vformat("FlowField.set_costs: expected %d bytes (one per cell) or none, got %d", int64_t(blocked_.size()), costs.size()));
	std::vector<uint8_t> c(costs.ptr(), costs.ptr() + costs.size());
	g_.set_costs(c);
}

void FlowField::set_cell_blocked(const Vector2i &cell, bool blocked) {
	NEEDS_GRID();
	ERR_FAIL_COND_MSG(!cell_ok(cell), vformat("FlowField.set_cell_blocked: cell %s is outside the %s grid", cell, get_size()));
	const int i = g_.index(cell.x, cell.y);
	blocked_[i] = blocked;
	g_.set_blocked_cell(i, blocked);
}

bool FlowField::is_cell_blocked(const Vector2i &cell) const {
	return cell_ok(cell) && blocked_[g_.index(cell.x, cell.y)] != 0;
}

void FlowField::set_cell_cost(const Vector2i &cell, int cost) {
	NEEDS_GRID();
	ERR_FAIL_COND_MSG(!cell_ok(cell), vformat("FlowField.set_cell_cost: cell %s is outside the %s grid", cell, get_size()));
	ERR_FAIL_COND_MSG(cost < 0 || cost > 255, vformat("FlowField.set_cell_cost: cost %d must be 0 to 255", cost));
	g_.set_cost_cell(g_.index(cell.x, cell.y), uint8_t(cost));
}

void FlowField::set_goals(const TypedArray<Vector2i> &cells) {
	NEEDS_GRID();
	std::vector<int32_t> goal;
	goal.reserve(cells.size());
	for (int64_t k = 0; k < cells.size(); k++) {
		const Vector2i c = cells[k];
		ERR_FAIL_COND_MSG(!cell_ok(c), vformat("FlowField.set_goals: cell %s is outside the %s grid", c, get_size()));
		goal.push_back(g_.index(c.x, c.y));
	}
	g_.set_goal(goal);
}

void FlowField::rebuild() {
	NEEDS_GRID();
	const auto t0 = std::chrono::steady_clock::now();
	g_.rebuild();
	rebuild_ms_ = std::chrono::duration<float, std::milli>(std::chrono::steady_clock::now() - t0).count();
	built_ = true;
}

int FlowField::update() {
	NEEDS_GRID(0);
	const auto t0 = std::chrono::steady_clock::now();
	const int kind = g_.update();
	rebuild_ms_ = std::chrono::duration<float, std::milli>(std::chrono::steady_clock::now() - t0).count();
	built_ = true;
	return kind;
}

void FlowField::set_max_distance(float cells) {
	ERR_FAIL_COND_MSG(std::isnan(cells) || cells < 0.0f, "FlowField.max_distance must be 0 (no limit) or more");
	if (cells == 0.0f || !std::isfinite(cells) || cells * GridField::STRAIGHT >= float(GridField::UNREACHABLE)) {
		g_.set_max_distance(0);
	} else {
		g_.set_max_distance(std::max<int32_t>(1, int32_t(std::lround(cells * GridField::STRAIGHT))));
	}
}

float FlowField::get_max_distance() const {
	const int32_t d = g_.max_distance();
	return d >= GridField::UNREACHABLE ? 0.0f : float(d) / float(GridField::STRAIGHT);
}

Vector2i FlowField::cell_at(const Vector2 &p) const {
	if (g_.width() == 0 || !std::isfinite(p.x) || !std::isfinite(p.y)) return NO_CELL;
	const double cx = std::floor(double(p.x) / g_.tile()), cy = std::floor(double(p.y) / g_.tile());
	if (cx < 0 || cy < 0 || cx >= g_.width() || cy >= g_.height()) return NO_CELL;
	return {int(cx), int(cy)};
}

Vector2 FlowField::cell_center(const Vector2i &cell) const {
	return {(cell.x + 0.5f) * g_.tile(), (cell.y + 0.5f) * g_.tile()};
}

float FlowField::get_cell_distance(const Vector2i &cell) const {
	NEEDS_BUILD(std::numeric_limits<float>::infinity());
	if (!cell_ok(cell)) return std::numeric_limits<float>::infinity();
	return to_cells(g_.distance(g_.index(cell.x, cell.y)));
}

float FlowField::distance_at(const Vector2 &position) const {
	NEEDS_BUILD(std::numeric_limits<float>::infinity());
	const Vector2i c = cell_at(position);
	return c == NO_CELL ? std::numeric_limits<float>::infinity() : to_cells(g_.distance(g_.index(c.x, c.y)));
}

bool FlowField::is_reachable(const Vector2 &position) const {
	return std::isfinite(distance_at(position));
}

Vector2i FlowField::next_cell(const Vector2i &cell) const {
	NEEDS_BUILD(NO_CELL);
	if (!cell_ok(cell)) return NO_CELL;
	const int n = g_.next(g_.index(cell.x, cell.y));
	return {n % g_.width(), n / g_.width()};
}

Vector2 FlowField::direction_at(const Vector2 &position) const {
	NEEDS_BUILD(Vector2());
	const Vector2i c = cell_at(position);
	if (c == NO_CELL) return Vector2();
	const int i = g_.index(c.x, c.y);
	const int n = g_.next(i);
	if (n == i) return Vector2();  // at a goal, or nowhere to go
	const Vector2 d = cell_center({n % g_.width(), n / g_.width()}) - position;
	return d.length_squared() > 0.0f ? d.normalized() : Vector2();
}

PackedVector2Array FlowField::get_path(const Vector2 &from, int max_points) const {
	PackedVector2Array out;
	NEEDS_BUILD(out);
	ERR_FAIL_COND_V_MSG(max_points < 1, out, "FlowField.get_path: max_points must be at least 1");
	const Vector2i c = cell_at(from);
	if (c == NO_CELL) return out;
	int i = g_.index(c.x, c.y);
	if (g_.distance(i) >= GridField::UNREACHABLE) return out;
	while (out.size() < max_points) {
		out.push_back(cell_center({i % g_.width(), i / g_.width()}));
		const int n = g_.next(i);
		if (n == i) break;
		i = n;
	}
	return out;
}

PackedFloat32Array FlowField::get_distances() const {
	PackedFloat32Array out;
	NEEDS_BUILD(out);
	const auto &d = g_.distances();
	out.resize(int64_t(d.size()));
	float *w = out.ptrw();
	for (size_t i = 0; i < d.size(); i++) w[i] = to_cells(d[i]);
	return out;
}

void FlowField::_bind_methods() {
	ClassDB::bind_method(D_METHOD("configure", "size", "cell_size"), &FlowField::configure, DEFVAL(32.0f));
	ClassDB::bind_method(D_METHOD("get_size"), &FlowField::get_size);
	ClassDB::bind_method(D_METHOD("get_cell_size"), &FlowField::get_cell_size);
	ClassDB::bind_method(D_METHOD("set_blocked", "blocked"), &FlowField::set_blocked);
	ClassDB::bind_method(D_METHOD("set_costs", "costs"), &FlowField::set_costs);
	ClassDB::bind_method(D_METHOD("set_cell_blocked", "cell", "blocked"), &FlowField::set_cell_blocked);
	ClassDB::bind_method(D_METHOD("is_cell_blocked", "cell"), &FlowField::is_cell_blocked);
	ClassDB::bind_method(D_METHOD("set_cell_cost", "cell", "cost"), &FlowField::set_cell_cost);
	ClassDB::bind_method(D_METHOD("set_goals", "cells"), &FlowField::set_goals);
	ClassDB::bind_method(D_METHOD("update"), &FlowField::update);
	ClassDB::bind_method(D_METHOD("rebuild"), &FlowField::rebuild);
	ClassDB::bind_method(D_METHOD("set_diagonals", "enabled"), &FlowField::set_diagonals);
	ClassDB::bind_method(D_METHOD("get_diagonals"), &FlowField::get_diagonals);
	ClassDB::bind_method(D_METHOD("set_max_distance", "cells"), &FlowField::set_max_distance);
	ClassDB::bind_method(D_METHOD("get_max_distance"), &FlowField::get_max_distance);
	ClassDB::bind_method(D_METHOD("get_rebuild_ms"), &FlowField::get_rebuild_ms);
	ClassDB::bind_method(D_METHOD("cell_at", "position"), &FlowField::cell_at);
	ClassDB::bind_method(D_METHOD("cell_center", "cell"), &FlowField::cell_center);
	ClassDB::bind_method(D_METHOD("get_cell_distance", "cell"), &FlowField::get_cell_distance);
	ClassDB::bind_method(D_METHOD("distance_at", "position"), &FlowField::distance_at);
	ClassDB::bind_method(D_METHOD("is_reachable", "position"), &FlowField::is_reachable);
	ClassDB::bind_method(D_METHOD("next_cell", "cell"), &FlowField::next_cell);
	ClassDB::bind_method(D_METHOD("direction_at", "position"), &FlowField::direction_at);
	ClassDB::bind_method(D_METHOD("get_path", "from", "max_points"), &FlowField::get_path, DEFVAL(4096));
	ClassDB::bind_method(D_METHOD("get_distances"), &FlowField::get_distances);
	ADD_PROPERTY(PropertyInfo(Variant::BOOL, "diagonals"), "set_diagonals", "get_diagonals");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "max_distance"), "set_max_distance", "get_max_distance");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "rebuild_ms", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_READ_ONLY | PROPERTY_USAGE_DEFAULT), "", "get_rebuild_ms");
}

} // namespace current
