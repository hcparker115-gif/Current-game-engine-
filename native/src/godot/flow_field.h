// Godot binding for a standalone flow field (src/core/grid_field.h): one
// Dijkstra pass from the goals gives every cell its distance and the next cell
// toward the nearest goal, so any number of units can path for the price of one.
#pragma once

#include "../core/grid_field.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/typed_array.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector2i.hpp>

namespace current {

class FlowField : public godot::RefCounted {
	GDCLASS(FlowField, godot::RefCounted)

public:
	static constexpr int MAX_SIDE = 8192;
	static constexpr int64_t MAX_CELLS = 4096 * 1024;  // 4M cells, about 70 MB

	void configure(const godot::Vector2i &size, float cell_size);
	godot::Vector2i get_size() const { return {g_.width(), g_.height()}; }
	float get_cell_size() const { return g_.tile(); }

	void set_blocked(const godot::PackedByteArray &blocked);
	void set_costs(const godot::PackedByteArray &costs);
	void set_cell_blocked(const godot::Vector2i &cell, bool blocked);
	bool is_cell_blocked(const godot::Vector2i &cell) const;
	void set_cell_cost(const godot::Vector2i &cell, int cost);
	void set_goals(const godot::TypedArray<godot::Vector2i> &cells);
	void rebuild();
	int update();

	void set_diagonals(bool on) { g_.set_diagonals(on); }
	bool get_diagonals() const { return g_.diagonals(); }
	void set_max_distance(float cells);
	float get_max_distance() const;
	float get_rebuild_ms() const { return rebuild_ms_; }

	godot::Vector2i cell_at(const godot::Vector2 &position) const;
	godot::Vector2 cell_center(const godot::Vector2i &cell) const;
	float get_cell_distance(const godot::Vector2i &cell) const;
	float distance_at(const godot::Vector2 &position) const;
	bool is_reachable(const godot::Vector2 &position) const;
	godot::Vector2i next_cell(const godot::Vector2i &cell) const;
	godot::Vector2 direction_at(const godot::Vector2 &position) const;
	godot::PackedVector2Array get_path(const godot::Vector2 &from, int max_points) const;
	godot::PackedFloat32Array get_distances() const;

protected:
	static void _bind_methods();

private:
	bool cell_ok(const godot::Vector2i &c) const { return g_.in_bounds(c.x, c.y); }
	static float to_cells(int32_t d);
	GridField g_;
	std::vector<uint8_t> blocked_;
	bool built_ = false;
	float rebuild_ms_ = 0.0f;
};

} // namespace current
