// Grid navigation: blocked cells, breakable walls, per-cell costs, and a
// Dijkstra flow field toward a goal region. Engine-independent (no Godot headers) so it can be
// unit-tested and benchmarked on its own.
#pragma once

#include <cstdint>
#include <vector>

namespace current {

struct Vec2 {
	float x = 0.0f, y = 0.0f;
	Vec2() = default;
	Vec2(float ax, float ay) : x(ax), y(ay) {}
	Vec2 operator+(Vec2 o) const { return {x + o.x, y + o.y}; }
	Vec2 operator-(Vec2 o) const { return {x - o.x, y - o.y}; }
	Vec2 operator*(float k) const { return {x * k, y * k}; }
	float dot(Vec2 o) const { return x * o.x + y * o.y; }
	float length_sq() const { return x * x + y * y; }
};

class GridField {
public:
	static constexpr int32_t UNREACHABLE = 1 << 30;
	static constexpr int32_t STRAIGHT = 10;
	static constexpr int32_t DIAGONAL = 14;

	void resize(int w, int h, float tile);
	int width() const { return w_; }
	int height() const { return h_; }
	float tile() const { return tile_; }

	// blocked: 1 = impassable terrain. walls: non-zero handle = a breakable
	// structure the crowd may path through at extra cost (and must attack).
	void set_blocked(const std::vector<uint8_t> &blocked);
	void set_walls(const std::vector<int64_t> &walls);
	void set_goal(const std::vector<int32_t> &goal_cells);
	// Extra cost to enter each cell, in the same units as STRAIGHT (10 = one
	// more tile of walking). Empty or all zero: every open cell costs the same.
	void set_costs(const std::vector<uint8_t> &costs);
	void set_blocked_cell(int i, bool b) { blocked_[i] = b ? 1 : 0; }
	void set_cost_cell(int i, uint8_t c);
	// false: four neighbours only.
	void set_diagonals(bool on) { diagonals_ = on; }
	bool diagonals() const { return diagonals_; }
	// Stop the search at this distance; cells further away stay UNREACHABLE.
	void set_max_distance(int32_t d) { max_distance_ = d > 0 ? d : UNREACHABLE; }
	int32_t max_distance() const { return max_distance_; }

	// Recompute distances and the per-cell "next step" table.
	void rebuild();

	bool in_bounds(int cx, int cy) const { return cx >= 0 && cy >= 0 && cx < w_ && cy < h_; }
	int index(int cx, int cy) const { return cy * w_ + cx; }
	int cell_index_of(Vec2 p) const;  // -1 when out of bounds
	Vec2 center_of(int i) const { return {((i % w_) + 0.5f) * tile_, ((i / w_) + 0.5f) * tile_}; }

	// Terrain only, or terrain plus walls.
	bool blocked(int cx, int cy) const { return !in_bounds(cx, cy) || blocked_[index(cx, cy)] != 0; }
	bool solid(int cx, int cy) const { return blocked(cx, cy) || walls_[index(cx, cy)] != 0; }
	bool solid_at(Vec2 p) const;
	int64_t wall_at(int i) const { return walls_[i]; }

	int32_t distance(int i) const { return dist_[i]; }
	// Downhill neighbour of cell i (i itself at the goal or when stuck).
	int32_t next(int i) const { return next_[i]; }
	const std::vector<int32_t> &distances() const { return dist_; }

private:
	int w_ = 0, h_ = 0;
	float tile_ = 32.0f;
	static constexpr int32_t WALL_COST = 160;  // extra cost to path through a breakable wall
	std::vector<uint8_t> blocked_;
	std::vector<int64_t> walls_;
	std::vector<int32_t> goal_;
	std::vector<int32_t> dist_;
	std::vector<int32_t> next_;
	std::vector<uint8_t> costs_;  // empty when every cell costs the same
	bool diagonals_ = true;
	int32_t max_distance_ = UNREACHABLE;
	std::vector<std::vector<int32_t>> buckets_;  // scratch for rebuild()
};

} // namespace current
