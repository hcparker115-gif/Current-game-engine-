// Spatial index core: spheres (a handle, a centre, a radius, layer bits) in a hashed
// grid over the ground plane (x, z), for the questions game code asks every frame:
// what is near this point, what is nearest, what does this segment hit first, which
// bodies overlap and how hard they push apart. No Godot headers: the engine binding
// lives in src/godot/.
//
// Answers never depend on insertion order or on how the hash lays items out: every
// list comes back sorted by distance (or along the segment), ties broken by handle.
// The index rebuilds itself lazily on the first query after a change, with one
// counting sort, so moving every item each frame costs O(items), not O(items log items).
#pragma once

#include <cmath>
#include <cstdint>
#include <unordered_map>
#include <vector>

namespace current {

struct Vec3 {
	float x = 0.0f, y = 0.0f, z = 0.0f;
	Vec3() = default;
	Vec3(float x_, float y_, float z_) : x(x_), y(y_), z(z_) {}
	Vec3 operator+(const Vec3 &o) const { return {x + o.x, y + o.y, z + o.z}; }
	Vec3 operator-(const Vec3 &o) const { return {x - o.x, y - o.y, z - o.z}; }
	Vec3 operator*(float s) const { return {x * s, y * s, z * s}; }
	Vec3 &operator+=(const Vec3 &o) { x += o.x; y += o.y; z += o.z; return *this; }
	float dot(const Vec3 &o) const { return x * o.x + y * o.y + z * o.z; }
	float length_sq() const { return x * x + y * y + z * z; }
	float length() const { return std::sqrt(length_sq()); }
	bool finite() const { return std::isfinite(x) && std::isfinite(y) && std::isfinite(z); }
};

struct SpatialHit {
	int64_t handle = 0;
	float t = 0.0f;   // 0..1 along the segment
	Vec3 point;       // where the swept sphere first touches the item
	Vec3 normal;      // the item's surface normal there
};

class SpatialIndex {
public:
	static constexpr int64_t NONE = 0;  // handles are any int64 except 0
	static constexpr uint32_t ALL_LAYERS = 0xffffffffu;
	static constexpr size_t MAX_ITEMS = 1u << 24;

	// Grid cell edge in world units. A good value is about the radius of the typical query;
	// the answers are the same for any value, only the speed changes.
	bool set_cell_size(float s);
	float cell_size() const { return cell_; }

	// Adds or replaces an item. False (and nothing changes) for handle 0, a non-finite
	// position, a negative or non-finite radius, or a full index.
	bool set(int64_t handle, Vec3 pos, float radius, uint32_t layers);
	bool move(int64_t handle, Vec3 pos);
	bool remove(int64_t handle);
	void clear();
	bool has(int64_t handle) const { return slot_.count(handle) != 0; }
	size_t size() const { return handle_.size(); }
	bool get(int64_t handle, Vec3 &pos, float &radius, uint32_t &layers) const;
	const std::vector<int64_t> &handles() const { return handle_; }  // in no promised order

	// Items in `layers` whose sphere touches the query sphere, nearest surface first.
	// max_results 0 = all.
	void query_sphere(Vec3 c, float r, uint32_t layers, size_t max_results, std::vector<int64_t> &out) const;
	// Items whose sphere touches the box [lo, hi], sorted by handle.
	void query_box(Vec3 lo, Vec3 hi, uint32_t layers, std::vector<int64_t> &out) const;
	// The k items whose surfaces are nearest to c, within max_distance (of the surface), nearest
	// first. `ignore` is left out (0 ignores nothing).
	void nearest(Vec3 c, size_t k, float max_distance, uint32_t layers, int64_t ignore, std::vector<int64_t> &out) const;
	// A sphere of `radius` swept from `from` to `to`: every item it touches, in order along the
	// segment (an item it starts inside is hit at t 0). Items in `ignore` are skipped; at most
	// max_hits (0 = all).
	void sweep(Vec3 from, Vec3 to, float radius, uint32_t layers, const int64_t *ignore, size_t n_ignore,
			size_t max_hits, std::vector<SpatialHit> &out) const;
	// Every pair of items in `layers` whose spheres overlap (or come within `margin`), as
	// handle pairs (lower first), sorted.
	void pairs(float margin, uint32_t layers, std::vector<int64_t> &out) const;
	// The push that keeps bodies apart, for each of `handles` in order: the sum, over the items
	// in `layers` that overlap it, of the direction away from each scaled by how deep the
	// overlap is (0 touching, 1 same centre). planar: in x and z only (bodies on the ground).
	void separation(const int64_t *handles, size_t n, uint32_t layers, bool planar, std::vector<Vec3> &out) const;

	// Work done by the last rebuild and the queries since, for tests and benchmarks.
	struct Stats { uint64_t rebuilds = 0, visited = 0; };
	const Stats &stats() const { return stats_; }

private:
	struct Key { int32_t x, z; bool operator==(const Key &o) const { return x == o.x && z == o.z; } };
	Key key_of(float x, float z) const;
	uint32_t bucket_of(Key k) const;
	void rebuild() const;
	// Calls fn(item index) once for each item whose cell is in the cells covering [x0, x1] x [z0, z1]
	// (already widened by the largest radius). Falls back to every item when that is cheaper.
	template <typename Fn> void visit(float x0, float z0, float x1, float z1, Fn fn) const;

	float cell_ = 2.0f;
	std::vector<int64_t> handle_;
	std::vector<Vec3> pos_;
	std::vector<float> radius_;
	std::vector<uint32_t> layers_;
	std::unordered_map<int64_t, uint32_t> slot_;

	mutable bool dirty_ = true;
	mutable float max_radius_ = 0.0f;
	mutable uint32_t mask_ = 0;                 // buckets - 1
	mutable std::vector<uint32_t> start_;       // bucket -> first entry in order_
	mutable std::vector<uint32_t> order_;       // item indices grouped by bucket
	mutable std::vector<Key> key_;              // each item's cell
	mutable Stats stats_;
};

} // namespace current
