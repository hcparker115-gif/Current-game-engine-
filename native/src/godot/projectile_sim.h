// Godot binding for the projectile core (src/core/projectiles.h): shots as rows of
// arrays instead of scene nodes. step() moves them all, sweeps each against a
// SpatialQuery of targets and (with a World3D and a collision mask) against the
// physics world, and returns what happened as one set of event arrays. A MultiMesh
// draws them in one call.
#pragma once

#include "../core/projectiles.h"
#include "spatial_query.h"

#include <godot_cpp/classes/multi_mesh.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/world3d.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/rid.hpp>
#include <godot_cpp/variant/typed_array.hpp>

namespace current {

class ProjectileSim : public godot::RefCounted {
	GDCLASS(ProjectileSim, godot::RefCounted)

public:
	enum EventKind { EVENT_HIT = PROJECTILE_HIT, EVENT_WORLD = PROJECTILE_WORLD, EVENT_EXPIRED = PROJECTILE_EXPIRED };

	ProjectileSim();

	void set_gravity(const godot::Vector3 &g);
	godot::Vector3 get_gravity() const;
	void set_targets(const godot::Ref<SpatialQuery> &t) { targets_ = t; }
	godot::Ref<SpatialQuery> get_targets() const { return targets_; }
	void set_world(const godot::Ref<godot::World3D> &w) { world_ = w; }
	godot::Ref<godot::World3D> get_world() const { return world_; }
	void set_world_collision_mask(int64_t m) { world_mask_ = uint32_t(m & 0xffffffffll); }
	int64_t get_world_collision_mask() const { return world_mask_; }
	void set_world_exclude(const godot::TypedArray<godot::RID> &rids) { exclude_ = rids; }
	godot::TypedArray<godot::RID> get_world_exclude() const { return exclude_; }

	int64_t spawn(const godot::Vector3 &position, const godot::Vector3 &velocity, float damage, float radius, float life,
			int64_t layers, int64_t owner, int pierce, int tag, float gravity_scale, float drag);
	bool remove(int64_t id);
	bool is_alive(int64_t id) const;
	void clear() { p_.clear(); }
	int get_count() const { return int(p_.size()); }

	int step(float delta);
	godot::Dictionary get_events() const;

	godot::PackedInt64Array get_ids() const;
	godot::PackedVector3Array get_positions() const;
	godot::PackedVector3Array get_velocities() const;
	godot::Vector3 get_position(int64_t id) const;
	godot::Vector3 get_velocity(int64_t id) const;
	void update_multimesh(const godot::Ref<godot::MultiMesh> &mm, float stretch) const;

protected:
	static void _bind_methods();

private:
	Projectiles p_;
	godot::Ref<SpatialQuery> targets_;
	godot::Ref<godot::World3D> world_;
	uint32_t world_mask_ = 0;
	godot::TypedArray<godot::RID> exclude_;
};

} // namespace current

VARIANT_ENUM_CAST(current::ProjectileSim::EventKind);
