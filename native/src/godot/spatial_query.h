// Godot binding for the spatial index (src/core/spatial_index.h): spheres keyed by an
// int handle (an instance id, an entity id), with the per-frame questions game code asks
// of many bodies at once (near, nearest, swept shots, overlapping pairs, separation)
// answered in C++ in a stable order.
#pragma once

#include "../core/spatial_index.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/aabb.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/vector3.hpp>

namespace current {

class SpatialQuery : public godot::RefCounted {
	GDCLASS(SpatialQuery, godot::RefCounted)

public:
	void set_cell_size(float s);
	float get_cell_size() const { return idx_.cell_size(); }

	bool set_item(int64_t handle, const godot::Vector3 &position, float radius, int64_t layers);
	bool move_item(int64_t handle, const godot::Vector3 &position);
	int move_items(const godot::PackedInt64Array &handles, const godot::PackedVector3Array &positions);
	bool remove_item(int64_t handle);
	bool has_item(int64_t handle) const { return idx_.has(handle); }
	void clear() { idx_.clear(); }
	int get_item_count() const { return int(idx_.size()); }
	godot::Vector3 get_item_position(int64_t handle) const;
	float get_item_radius(int64_t handle) const;
	godot::PackedInt64Array get_handles() const;

	godot::PackedInt64Array query_sphere(const godot::Vector3 &center, float radius, int64_t layers, int max_results) const;
	godot::PackedInt64Array query_box(const godot::AABB &box, int64_t layers) const;
	int64_t nearest(const godot::Vector3 &center, float max_distance, int64_t layers, int64_t ignore) const;
	godot::PackedInt64Array nearest_k(const godot::Vector3 &center, int count, float max_distance, int64_t layers, int64_t ignore) const;
	godot::Dictionary sweep(const godot::Vector3 &from, const godot::Vector3 &to, float radius, int64_t layers,
			const godot::PackedInt64Array &ignore, int max_hits) const;
	godot::Dictionary raycast(const godot::Vector3 &from, const godot::Vector3 &to, float radius, int64_t layers,
			const godot::PackedInt64Array &ignore) const;
	godot::PackedInt64Array get_pairs(float margin, int64_t layers) const;
	godot::PackedVector3Array get_separation(const godot::PackedInt64Array &handles, int64_t layers, bool planar) const;

	const SpatialIndex &index() const { return idx_; }

protected:
	static void _bind_methods();

private:
	SpatialIndex idx_;
	mutable std::vector<int64_t> ids_;
	mutable std::vector<SpatialHit> hits_;
	mutable std::vector<Vec3> vecs_;
};

} // namespace current
