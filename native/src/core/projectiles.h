// Projectile core: many short-lived shots (bullets, globs, grenades) stepped together.
// Each step moves every projectile along its velocity (with gravity and drag), sweeps
// its sphere along the move against a SpatialIndex of targets and, through a callback,
// against the world, and reports what happened as events: hit a target, hit the world,
// ran out of time. Nothing is a scene node, so a thousand shots cost a thousand rows of
// arrays, not a thousand nodes. No Godot headers: the engine binding lives in src/godot/.
//
// Same inputs, same events in the same order: projectiles are stepped in spawn order and
// SpatialIndex answers are sorted.
#pragma once

#include "spatial_index.h"

#include <cstdint>
#include <functional>
#include <vector>

namespace current {

struct ProjectileDesc {
	Vec3 pos;
	Vec3 vel;
	float radius = 0.05f;
	float life = 3.0f;           // seconds
	float damage = 0.0f;
	float gravity_scale = 0.0f;  // times the simulation's gravity
	float drag = 0.0f;           // 1/s: speed lost per second, as a fraction
	uint32_t layers = SpatialIndex::ALL_LAYERS;  // which targets it can hit
	int64_t owner = 0;           // never hits this target (0: none)
	int32_t pierce = 0;          // how many targets it passes through before it stops
	int32_t tag = 0;             // the caller's: a weapon or kind id, returned in events
};

enum ProjectileEventKind : uint8_t { PROJECTILE_HIT = 0, PROJECTILE_WORLD = 1, PROJECTILE_EXPIRED = 2 };

struct ProjectileEvent {
	uint64_t id = 0;
	ProjectileEventKind kind = PROJECTILE_HIT;
	int64_t target = 0;  // the target's handle for a hit, else 0
	int32_t tag = 0;
	float damage = 0.0f;
	Vec3 point;          // where it hit (or where it was when it expired)
	Vec3 normal;         // the surface normal there (zero when it expired)
	Vec3 vel;            // its velocity at that moment
	bool stopped = true; // false: it pierced the target and flies on
};

class Projectiles {
public:
	static constexpr size_t MAX_PROJECTILES = 1u << 20;
	static constexpr int RECENT = 8;  // targets a piercing shot remembers, so it hits each once

	// The world, when there is one: a sweep from `from` to `to` that returns true and fills
	// t (0..1 along it), point and normal for the first surface it meets.
	using WorldCast = std::function<bool(const Vec3 &from, const Vec3 &to, float radius, float &t, Vec3 &point, Vec3 &normal)>;
	void set_world_cast(WorldCast fn) { world_ = std::move(fn); }
	void set_gravity(Vec3 g) { gravity_ = g; }
	Vec3 gravity() const { return gravity_; }

	// Returns the new projectile's id (never 0), or 0 when the description is not usable
	// (a non-finite number, a negative radius, life or pierce) or the limit is reached.
	uint64_t spawn(const ProjectileDesc &d);
	bool remove(uint64_t id);
	bool alive(uint64_t id) const;
	void clear();
	size_t size() const { return id_.size(); }

	// Moves everything by dt seconds and fills events(). `targets` may be null. A projectile
	// that leaves +-1e7 units (or float range) expires where it last was.
	void step(float dt, const SpatialIndex *targets);
	const std::vector<ProjectileEvent> &events() const { return events_; }

	// Read access, in step order (index 0..size()-1).
	uint64_t id_at(size_t i) const { return id_[i]; }
	const Vec3 &pos_at(size_t i) const { return pos_[i]; }
	const Vec3 &vel_at(size_t i) const { return vel_[i]; }
	int32_t tag_at(size_t i) const { return tag_[i]; }
	bool get(uint64_t id, Vec3 &pos, Vec3 &vel) const;

private:
	void compact();
	int find(uint64_t id) const;

	WorldCast world_;
	Vec3 gravity_{0.0f, -9.8f, 0.0f};

	// Dense rows, in step order.
	std::vector<uint64_t> id_;
	std::vector<Vec3> pos_, vel_;
	std::vector<float> radius_, life_, damage_, gravity_scale_, drag_;
	std::vector<uint32_t> layers_;
	std::vector<int64_t> owner_;
	std::vector<int32_t> pierce_, tag_;
	std::vector<int64_t> recent_;  // RECENT per projectile, 0 = empty
	std::vector<uint8_t> dead_;

	// id = (generation << 32) | slot; slot -> dense row (or -1) and its current generation.
	std::vector<int32_t> row_of_slot_;
	std::vector<uint32_t> gen_;
	std::vector<uint32_t> free_slots_;

	std::vector<ProjectileEvent> events_;
	std::vector<SpatialHit> hits_;
	std::vector<int64_t> ignore_;
};

} // namespace current
