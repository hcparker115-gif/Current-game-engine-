// Crowd simulation core: thousands of hostile agents that follow a flow field,
// pick targets, attack, and keep apart. Structure-of-arrays storage, a
// counting-sort spatial hash, fixed timestep, and its own RNG so a run with the
// same inputs is reproducible. No Godot headers: the engine binding lives in
// src/godot/.
//
// Game rules that stay in script (soldiers, civilians, structures, damage
// numbers) talk to the crowd through three narrow channels:
//   * set_targets(): what the crowd can attack this frame (handle + rect + radius)
//   * attack events: what the crowd hit, for the script to apply
//   * queries/damage: what the script's guns and abilities hit in the crowd
#pragma once

#include "grid_field.h"

#include <cstdint>
#include <functional>
#include <string>
#include <vector>

namespace current {

struct CrowdKind {
	std::string name;
	float speed = 2.0f;           // tiles / second
	float radius = 0.3f;          // tiles
	float range = 0.0f;           // tiles; > 0 means ranged attacker
	float hunt_civilians = 0.0f;  // tiles; > 0 means seeks civilians first within this radius
	float struct_seek = 0.0f;     // tiles; > 0 means attacks nearby structures unprovoked
	float aggro_melee = 4.5f;     // tiles
	float aggro_ranged = 7.0f;    // tiles
	float civ_seek = 3.0f;        // tiles
	uint32_t color = 0xffffffff;  // RGBA8
	// Civilian role: the agent never attacks. It walks to the nearest shelter
	// (set_shelters), runs from hostile agents within flee_radius at
	// flee_speed x its speed, and leaves the crowd as "saved" on arrival.
	// Hostile kinds hunt civilian agents with hunt_civilians and civ_seek, as
	// they do script civilians.
	bool civilian = false;
	float flee_radius = 4.0f;     // tiles
	float flee_speed = 1.5f;      // multiplier while a hostile is near
};

enum TargetKind : uint8_t { TARGET_SOLDIER = 0, TARGET_CIVILIAN = 1, TARGET_STRUCTURE = 2 };

struct CrowdTarget {
	int64_t handle = 0;  // opaque script-side id, never 0
	TargetKind kind = TARGET_SOLDIER;
	Vec2 rect_pos;       // structures: rect; point targets: size 0
	Vec2 rect_size;
	float radius = 0.0f;
	Vec2 center() const { return rect_pos + rect_size * 0.5f; }
	Vec2 closest_point(Vec2 from) const;
};

struct AttackEvent {
	uint32_t agent_id = 0;
	uint16_t kind = 0;
	int64_t target = 0;  // script handle; 0 = the goal (evac point); a civilian agent's id when on_agent
	float damage = 0.0f;
	bool ranged = false;
	Vec2 from, to;
	bool on_agent = false;  // hit a civilian agent: the crowd has already applied the damage
};

// A civilian agent that reached a shelter and left the crowd.
struct SavedEvent {
	uint32_t agent_id = 0;
	uint16_t kind = 0;
	Vec2 pos;
};

struct DeathEvent {
	uint32_t agent_id = 0;
	uint16_t kind = 0;
	Vec2 pos;
	float radius = 0.0f;  // pixels
};

struct SegmentHit {
	uint32_t id = 0;
	Vec2 pos;
};

class Crowd {
public:
	static constexpr uint32_t INVALID = 0xffffffffu;
	static constexpr float FIXED_DT = 1.0f / 60.0f;

	// Runs fn(0..count-1), possibly in parallel. The crowd always splits work
	// into the same fixed chunks and merges results in chunk order, so results
	// are identical whether this runs on one thread or many.
	using ParallelFor = std::function<void(int count, const std::function<void(int)> &fn)>;
	void set_parallel(ParallelFor pf) { parallel_ = std::move(pf); }
	static constexpr int CHUNKS = 64;
	static constexpr size_t PARALLEL_MIN = 1024;  // below this, threading costs more than it saves

	GridField &grid() { return grid_; }
	const GridField &grid() const { return grid_; }

	void seed(uint64_t s) { rng_ = s ? s : 0x9e3779b97f4a7c15ull; }
	int add_kind(const CrowdKind &k);
	const CrowdKind &kind(int i) const { return kinds_[i]; }

	// Goal rect in pixels; agents with no target attack it when within reach.
	void set_goal_rect(Vec2 pos, Vec2 size) { goal_pos_ = pos; goal_size_ = size; }
	// Benchmark mode: agents reaching the goal teleport to this rect instead of attacking.
	void set_recycle(bool on, Vec2 pos = {}, Vec2 size = {}) { recycle_ = on; recycle_pos_ = pos; recycle_size_ = size; }
	void set_targets(const std::vector<CrowdTarget> &t);
	void set_push_zones(const std::vector<float> &xyr) { push_zones_ = xyr; }
	void set_frozen(bool f) { frozen_ = f; }
	// Shelter cells for civilian agents. Civilians path over terrain and
	// around walls (they cannot break them). Call rebuild_shelters() after
	// this and whenever terrain or walls change; rebuild_fields() does both fields.
	void set_shelters(const std::vector<int32_t> &cells) { shelters_ = cells; }
	void rebuild_shelters();
	// Both fields; only what changed is recomputed (GridField::update), with
	// the same result as a full rebuild.
	void rebuild_fields() { finish_fields(); grid_.update(); rebuild_shelters(); }

	// Big maps: rebuild both fields in the background. The next `delay_steps`
	// steps follow the old fields; the step after switches to the new ones,
	// waiting for the work if it is not done.
	// The switch step does not depend on timing, so results are the same as a
	// synchronous rebuild_fields() called just before that step, on any
	// machine. Calling either again first completes the pending one.
	// Runs `job` somewhere and returns a function that waits for it; without
	// one, the work runs inside rebuild_fields_later().
	using Background = std::function<std::function<void()>(std::function<void()> job)>;
	void set_background(Background b) { background_ = std::move(b); }
	void rebuild_fields_later(int delay_steps);
	bool fields_pending() const { return swap_at_ >= 0; }
	void finish_fields();  // complete a pending rebuild now (also on resize and destruction)
	~Crowd();
	const GridField &shelter_field() const { return safe_; }
	// Whether nearest(), query_radius(), query_segment() and the *_radius
	// effects see civilian agents. Off by default: a game's guns aim at the
	// hostiles. damage(id) always works.
	void set_queries_include_civilians(bool on) { queries_civ_ = on; }
	bool queries_include_civilians() const { return queries_civ_; }
	int kind_of(uint32_t id) const;  // -1 when not alive
	// Spatial hash layout: 0 picks by map size and agent count, 1 one bucket
	// per cell, 2 a table of occupied cells. Results are identical; only speed
	// and memory differ. For tests and benchmarks.
	void set_hash_mode(int m) { hash_mode_ = m; hash_dirty_ = true; }

	uint32_t spawn(int kind, Vec2 pos, float hp, float damage, float rate, bool frenzied);
	void clear();

	// Advances by whole fixed steps; returns how many were taken. At most
	// max_steps per call; time beyond that is dropped (spiral-of-death guard)
	// and counted in dropped_seconds() so it is never silent.
	int advance(float delta);
	void set_max_steps(int n) { max_steps_ = n < 1 ? 1 : n; }
	int max_steps() const { return max_steps_; }
	double dropped_seconds() const { return dropped_; }
	void step(float dt);

	// --- queries (positions are pixels) ---
	size_t count() const { return n_; }
	bool alive(uint32_t id) const;
	Vec2 position(uint32_t id) const;
	float radius_px(uint32_t id) const;
	uint32_t nearest(Vec2 p, float r);
	void query_radius(Vec2 p, float r, std::vector<uint32_t> &out);
	// Agents whose body touches segment a-b (within extra px), nearest to `a` first, at most max_hits.
	void query_segment(Vec2 a, Vec2 b, float extra, int max_hits, std::vector<SegmentHit> &out);

	// --- effects ---
	void damage(uint32_t id, float amount);
	int damage_radius(Vec2 p, float r, float amount);
	void push_radius(Vec2 p, float r, float dist);
	void slow_radius(Vec2 p, float r, float seconds);

	std::vector<AttackEvent> &attacks() { return attacks_; }
	std::vector<DeathEvent> &deaths() { return deaths_; }
	std::vector<SavedEvent> &saved() { return saved_; }

	// Raw SoA access for renderers.
	const std::vector<float> &px() const { return px_; }
	const std::vector<float> &py() const { return py_; }
	const std::vector<float> &hx() const { return hx_; }
	const std::vector<float> &hy() const { return hy_; }
	const std::vector<float> &hp() const { return hp_; }
	const std::vector<float> &max_hp() const { return max_hp_; }
	const std::vector<float> &slow() const { return slow_; }
	const std::vector<uint16_t> &kinds() const { return kind_; }
	const std::vector<uint8_t> &frenzied() const { return frenzied_; }

	uint64_t checksum() const;  // for determinism tests

private:
	float rand01();
	float agent_rand(size_t i, uint32_t salt) const;
	void step_agent(size_t i, float dt, std::vector<AttackEvent> &out);
	void run_chunks(const std::function<void(size_t begin, size_t end, int chunk)> &fn);
	void compact();
	void release_index(uint32_t index);
	void build_hash();
	void ensure_hash() { if (hash_dirty_) build_hash(); }
	int target_index(int64_t handle) const;
	int64_t pick_target(size_t i);
	uint32_t nearest_civilian(Vec2 p, float r) const;  // slot or INVALID; reads the step snapshot
	void step_civilian(size_t i, float dt, std::vector<uint32_t> &saved);
	bool chase_civilian(size_t i, float dt, float speed, std::vector<AttackEvent> &out);
	void move(size_t i, Vec2 dir, float dist);
	void separate();
	void kill(size_t i);

	GridField grid_;
	std::vector<CrowdKind> kinds_;
	uint64_t rng_ = 0x9e3779b97f4a7c15ull;

	// Structure of arrays, slots [0, n_).
	size_t n_ = 0;
	std::vector<float> px_, py_, hx_, hy_, hp_, max_hp_, dmg_, rate_, cd_, slow_, retarget_;
	std::vector<uint16_t> kind_;
	std::vector<uint8_t> frenzied_;
	std::vector<int64_t> target_;
	std::vector<uint32_t> prey_;      // civilian agent id being hunted, or INVALID
	std::vector<float> flee_x_, flee_y_;  // civilians: direction away from threats, (0,0) when safe
	std::vector<uint32_t> id_;
	std::vector<uint32_t> slot_of_;   // id -> slot
	std::vector<uint16_t> gen_;       // per id index, 12-bit generation
	std::vector<uint32_t> free_ids_;
	bool needs_compact_ = false;

	// Spatial hash: counting sort of slots by cell (cell size = tile).
	bool hash_dirty_ = true;
	int hw_ = 0, hh_ = 0;
	std::vector<uint32_t> cell_start_;  // hw*hh + 1
	std::vector<uint32_t> sorted_;      // slots ordered by cell
	std::vector<uint32_t> cell_of_;     // per slot
	std::vector<uint32_t> bucket_of_;   // per slot: the cell, or its table entry when sparse
	bool sparse_ = false;
	int hash_mode_ = 0;
	int table_bits_ = 6;
	std::vector<int32_t> table_key_;    // sparse: occupied cell per entry, -1 when free
	struct Range { uint32_t begin, end; };
	Range cell_range(int c) const;
	uint32_t table_hash(int32_t c) const { return (uint32_t(c) * 0x9e3779b1u) >> (32 - table_bits_); }
	std::vector<float> push_x_, push_y_;
	// separate(): positions and radii gathered in hash order, so the neighbour loop reads memory
	// in a stream instead of jumping through sorted_
	std::vector<float> sep_x_, sep_y_, sep_r_;
	std::vector<uint32_t> scratch_;

	std::vector<CrowdTarget> targets_;
	std::vector<std::pair<int64_t, int>> target_lookup_;  // sorted by handle
	std::vector<float> push_zones_;
	Vec2 goal_pos_, goal_size_;
	bool recycle_ = false;
	Vec2 recycle_pos_, recycle_size_;
	bool frozen_ = false;
	float accum_ = 0.0f;
	uint64_t step_count_ = 0;
	ParallelFor parallel_;
	std::vector<AttackEvent> chunk_attacks_[CHUNKS];
	std::vector<uint32_t> chunk_saved_[CHUNKS];
	// Civilians: shelter field, and positions as they were when the step began
	// (agents read each other's positions, so they must not see this step's moves).
	GridField safe_;
	std::vector<int32_t> shelters_;
	static void build_shelter_field(const GridField &src, const std::vector<int32_t> &shelters, GridField &dst);
	Background background_;
	GridField job_grid_, job_safe_;
	std::vector<int32_t> job_shelters_;
	std::function<void()> job_wait_;
	int64_t swap_at_ = -1;
	int civilian_kinds_ = 0;
	bool queries_civ_ = false;
	bool skip(size_t i) const { return hp_[i] <= 0.0f || (!queries_civ_ && kinds_[kind_[i]].civilian); }
	void apply_push_zones(size_t i, float dt);
	std::vector<float> snap_x_, snap_y_;
	// the snapshot again in hash order, with each slot's role (0 dead, 1 hostile, 2 civilian), so
	// the flee and prey scans stream through memory
	std::vector<float> hsnap_x_, hsnap_y_;
	std::vector<uint8_t> hrole_;
	size_t civ_live_ = 0;  // live civilian agents in the step snapshot
	int max_steps_ = 64;  // 64 steps = ~1 s of game time per frame (covers 4x speed at 15 fps)
	double dropped_ = 0.0;

	std::vector<AttackEvent> attacks_;
	std::vector<DeathEvent> deaths_;
	std::vector<SavedEvent> saved_;
};

} // namespace current
