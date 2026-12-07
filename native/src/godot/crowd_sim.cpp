#include "crowd_sim.h"

#include <cstring>

#include <memory>

#include <godot_cpp/classes/rendering_server.hpp>
#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/classes/worker_thread_pool.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <cmath>

using namespace godot;

namespace current {

namespace {
const Color FRENZY_OUTLINE(1.0f, 0.416f, 0.353f);  // ff6a5a
const Color SLOW_OUTLINE(0.498f, 0.769f, 1.0f);    // 7fc4ff
const Color BAR_BG(0.0f, 0.0f, 0.0f, 0.6f);
const int STRIDE = 12;  // Transform2D (8 floats) + Color (4)

Ref<ArrayMesh> make_mesh(const PackedVector2Array &verts, const PackedInt32Array &idx) {
	Array arrays;
	arrays.resize(Mesh::ARRAY_MAX);
	arrays[Mesh::ARRAY_VERTEX] = verts;
	arrays[Mesh::ARRAY_INDEX] = idx;
	Ref<ArrayMesh> m;
	m.instantiate();
	m->add_surface_from_arrays(Mesh::PRIMITIVE_TRIANGLES, arrays);
	return m;
}

inline void put(float *w, float cx, float cy, float sx, float sy, float ox, float oy, const Color &c) {
	// basis.x = (cx*sx, cy*sx); basis.y = (-cy*sy, cx*sy)
	w[0] = cx * sx;
	w[1] = -cy * sy;
	w[2] = 0.0f;
	w[3] = ox;
	w[4] = cy * sx;
	w[5] = cx * sy;
	w[6] = 0.0f;
	w[7] = oy;
	w[8] = c.r;
	w[9] = c.g;
	w[10] = c.b;
	w[11] = c.a;
}
} // namespace

namespace {
struct GroupJob {
	const std::function<void(int)> *fn;
};
void run_group_job(void *userdata, uint32_t index) {
	(*static_cast<GroupJob *>(userdata)->fn)(int(index));
}
void run_task(void *userdata) {
	(*static_cast<std::function<void()> *>(userdata))();
}
} // namespace

// Crowd work runs on Godot's WorkerThreadPool (shared with the engine's own jobs).
void CrowdSim::set_threaded(bool on) {
	threaded_ = on;
	if (!on) {
		crowd_.set_parallel(nullptr);
		return;
	}
	crowd_.set_parallel([](int count, const std::function<void(int)> &fn) {
		GroupJob job{&fn};
		WorkerThreadPool *pool = WorkerThreadPool::get_singleton();
		const int64_t id = pool->add_native_group_task(&run_group_job, &job, count, -1, true, "CrowdSim");
		pool->wait_for_group_task_completion(id);
	});
}

// Nothing touches the RenderingServer in the constructor: the editor instantiates
// classes to read default property values and frees them after the renderer is gone.
CrowdSim::CrowdSim() {
	set_threaded(true);
	// Background field rebuilds also go to the WorkerThreadPool.
	crowd_.set_background([](std::function<void()> job) {
		auto fn = std::make_shared<std::function<void()>>(std::move(job));
		const int64_t id = WorkerThreadPool::get_singleton()->add_native_task(&run_task, fn.get(), false, "CrowdSim field");
		return std::function<void()>([fn, id] { WorkerThreadPool::get_singleton()->wait_for_task_completion(id); });
	});
}

void CrowdSim::ensure_meshes() {
	if (body_mesh_.is_valid()) return;
	// Hive body: an arrowhead pointing +x, unit radius.
	PackedVector2Array v;
	v.push_back(Vector2(1.25f, 0.0f));
	v.push_back(Vector2(-0.8f, 0.85f));
	v.push_back(Vector2(-0.35f, 0.0f));
	v.push_back(Vector2(-0.8f, -0.85f));
	PackedInt32Array i;
	for (int k : {0, 1, 2, 0, 2, 3}) i.push_back(k);
	body_mesh_ = make_mesh(v, i);
	PackedVector2Array q;
	q.push_back(Vector2(0, 0));
	q.push_back(Vector2(1, 0));
	q.push_back(Vector2(1, 1));
	q.push_back(Vector2(0, 1));
	quad_mesh_ = make_mesh(q, i);
}

CrowdSim::~CrowdSim() {
	crowd_.finish_fields();  // never leave a field job running on the pool
	free_layer(outline_);
	free_layer(body_);
	free_layer(bars_);
}

void CrowdSim::free_layer(Layer &layer) {
	if (layer.multimesh.is_valid()) {
		RenderingServer::get_singleton()->free_rid(layer.multimesh);
		layer.multimesh = RID();
	}
}

void CrowdSim::ensure_layer(Layer &layer, const RID &mesh, int needed) {
	RenderingServer *rs = RenderingServer::get_singleton();
	if (!layer.multimesh.is_valid()) {
		layer.multimesh = rs->multimesh_create();
		rs->multimesh_set_mesh(layer.multimesh, mesh);
	}
	if (needed > layer.capacity) {
		int cap = layer.capacity > 0 ? layer.capacity : 256;
		while (cap < needed) cap *= 2;
		layer.capacity = cap;
		rs->multimesh_allocate_data(layer.multimesh, cap, RenderingServer::MULTIMESH_TRANSFORM_2D, true, false);
		layer.buffer.resize(cap * STRIDE);
		const GridField &g = crowd_.grid();
		rs->multimesh_set_custom_aabb(layer.multimesh, AABB(Vector3(-64, -64, -1), Vector3(g.width() * g.tile() + 128, g.height() * g.tile() + 128, 2)));
	}
}

// ------------------------------------------------------------------ input limits
// Every value from script is checked here, so bad input gives an error with a
// script backtrace and never reaches the core (which assumes sane numbers).

static constexpr int MAX_SIDE = 4096;               // cells per side
static constexpr int64_t MAX_CELLS = 8 * 1024 * 1024;
static constexpr int MAX_AGENTS = 250000;
static constexpr int MAX_KINDS = 1024;
static constexpr float MAX_COORD = 1.0e7f;          // pixels
static constexpr float MAX_RADIUS = 1.0e5f;         // pixels

static inline bool fin(float v) { return std::isfinite(v); }
static inline bool fin(const Vector2 &v) { return std::isfinite(v.x) && std::isfinite(v.y) && std::fabs(v.x) <= MAX_COORD && std::fabs(v.y) <= MAX_COORD; }
static inline bool radius_ok(float r) { return std::isfinite(r) && r >= 0.0f && r <= MAX_RADIUS; }

// ------------------------------------------------------------------ setup

void CrowdSim::configure(int width, int height, float tile, int64_t seed) {
	ERR_FAIL_COND_MSG(width <= 0 || height <= 0 || !fin(tile) || tile <= 0.0f, "CrowdSim.configure: size and tile must be positive");
	ERR_FAIL_COND_MSG(width > MAX_SIDE || height > MAX_SIDE || int64_t(width) * height > MAX_CELLS,
			vformat("CrowdSim.configure: at most %d cells per side and %d cells in total", MAX_SIDE, MAX_CELLS));
	ERR_FAIL_COND_MSG(tile > 1024.0f, "CrowdSim.configure: tile must be at most 1024 pixels");
	crowd_.finish_fields();
	crowd_.grid().resize(width, height, tile);
	crowd_.seed(uint64_t(seed));
	crowd_.clear();
}

void CrowdSim::set_terrain(const PackedByteArray &blocked) {
	const GridField &g = crowd_.grid();
	ERR_FAIL_COND_MSG(blocked.size() != int64_t(g.width()) * g.height(), "CrowdSim.set_terrain: expected width*height bytes");
	std::vector<uint8_t> b(blocked.ptr(), blocked.ptr() + blocked.size());
	crowd_.grid().set_blocked(b);
}

void CrowdSim::set_walls(const PackedInt64Array &handles) {
	const GridField &g = crowd_.grid();
	ERR_FAIL_COND_MSG(handles.size() != int64_t(g.width()) * g.height(), "CrowdSim.set_walls: expected width*height handles");
	std::vector<int64_t> w(handles.ptr(), handles.ptr() + handles.size());
	crowd_.grid().set_walls(w);
}

void CrowdSim::set_goal(const PackedInt32Array &cells, const Rect2 &rect) {
	ERR_FAIL_COND_MSG(!fin(rect.position) || !fin(rect.size) || rect.size.x < 0.0f || rect.size.y < 0.0f,
			"CrowdSim.set_goal: rect must be finite with a non-negative size");
	const int64_t n = int64_t(crowd_.grid().width()) * crowd_.grid().height();
	for (int64_t i = 0; i < cells.size(); i++) {
		ERR_FAIL_COND_MSG(cells[i] < 0 || cells[i] >= n, vformat("CrowdSim.set_goal: cell %d is outside the %d-cell grid", cells[i], n));
	}
	std::vector<int32_t> c(cells.ptr(), cells.ptr() + cells.size());
	crowd_.grid().set_goal(c);
	crowd_.set_goal_rect({rect.position.x, rect.position.y}, {rect.size.x, rect.size.y});
}

void CrowdSim::rebuild_field() {
	crowd_.rebuild_fields();
}

void CrowdSim::rebuild_field_later(int delay_steps) {
	ERR_FAIL_COND_MSG(delay_steps < 1 || delay_steps > 600, "CrowdSim.rebuild_field_later: delay_steps must be between 1 and 600");
	crowd_.rebuild_fields_later(delay_steps);
}

void CrowdSim::set_shelters(const PackedInt32Array &cells) {
	const int64_t n = int64_t(crowd_.grid().width()) * crowd_.grid().height();
	for (int64_t i = 0; i < cells.size(); i++) {
		ERR_FAIL_COND_MSG(cells[i] < 0 || cells[i] >= n, vformat("CrowdSim.set_shelters: cell %d is outside the %d-cell grid", cells[i], n));
	}
	crowd_.set_shelters(std::vector<int32_t>(cells.ptr(), cells.ptr() + cells.size()));
}

PackedInt32Array CrowdSim::get_shelter_field() const {
	const auto &d = crowd_.shelter_field().distances();
	PackedInt32Array out;
	out.resize(int64_t(d.size()));
	if (!d.empty()) std::memcpy(out.ptrw(), d.data(), d.size() * sizeof(int32_t));
	return out;
}

PackedInt32Array CrowdSim::get_field() const {
	const auto &d = crowd_.grid().distances();
	PackedInt32Array out;
	out.resize(int64_t(d.size()));
	if (!d.empty()) std::memcpy(out.ptrw(), d.data(), d.size() * sizeof(int32_t));
	return out;
}

int CrowdSim::add_kind(const Dictionary &def) {
	ERR_FAIL_COND_V_MSG(int(body_color_.size()) >= MAX_KINDS, -1, vformat("CrowdSim.add_kind: at most %d kinds", MAX_KINDS));
	CrowdKind k;
	k.name = String(def.get("name", "")).utf8().get_data();
	k.speed = float(def.get("speed", 2.0));
	k.radius = float(def.get("radius", 0.3));
	k.range = float(def.get("range", 0.0));
	k.hunt_civilians = float(def.get("hunt_civilians", 0.0));
	k.struct_seek = float(def.get("struct_seek", 0.0));
	k.aggro_melee = float(def.get("aggro_melee", 4.5));
	k.aggro_ranged = float(def.get("aggro_ranged", 7.0));
	k.civ_seek = float(def.get("civ_seek", 3.0));
	k.civilian = bool(def.get("civilian", false));
	k.flee_radius = float(def.get("flee_radius", 4.0));
	k.flee_speed = float(def.get("flee_speed", 1.5));
	ERR_FAIL_COND_V_MSG(!fin(k.flee_speed) || k.flee_speed < 0.0f || k.flee_speed > 10.0f, -1, "CrowdSim.add_kind: flee_speed must be between 0 and 10");
	const float tiles[] = { k.speed, k.range, k.hunt_civilians, k.struct_seek, k.aggro_melee, k.aggro_ranged, k.civ_seek, k.flee_radius };
	for (float v : tiles) {
		ERR_FAIL_COND_V_MSG(!fin(v) || v < 0.0f || v > 1000.0f, -1, "CrowdSim.add_kind: speed and ranges must be between 0 and 1000 tiles");
	}
	ERR_FAIL_COND_V_MSG(!fin(k.radius) || k.radius <= 0.0f || k.radius > 16.0f, -1, "CrowdSim.add_kind: radius must be above 0 and at most 16 tiles");
	const Color body = def.get("color", Color(1, 1, 1));
	body_color_.push_back(body);
	outline_color_.push_back(def.get("outline", body.lightened(0.45f)));
	const float bar = float(def.get("bar_min_hp", 25.0));
	bar_min_hp_.push_back(std::isnan(bar) ? 25.0f : bar);
	return crowd_.add_kind(k);
}

// ------------------------------------------------------------------ per frame

void CrowdSim::set_targets(const PackedInt64Array &handles, const PackedByteArray &kinds, const PackedFloat32Array &rects, const PackedFloat32Array &radii) {
	const int64_t n = handles.size();
	ERR_FAIL_COND_MSG(kinds.size() != n || radii.size() != n || rects.size() != n * 4, "CrowdSim.set_targets: handles, kinds, radii need one entry per target and rects four (x, y, w, h)");
	std::vector<CrowdTarget> t(n);
	for (int64_t i = 0; i < n; i++) {
		ERR_FAIL_COND_MSG(handles[i] == 0, "CrowdSim.set_targets: handle 0 is reserved for the goal");
		ERR_FAIL_COND_MSG(kinds[i] > TARGET_STRUCTURE, "CrowdSim.set_targets: kind must be 0 (soldier), 1 (civilian) or 2 (structure)");
		t[i].handle = handles[i];
		t[i].kind = TargetKind(kinds[i]);
		t[i].rect_pos = {rects[i * 4], rects[i * 4 + 1]};
		t[i].rect_size = {rects[i * 4 + 2], rects[i * 4 + 3]};
		t[i].radius = radii[i];
		ERR_FAIL_COND_MSG(!fin(Vector2(rects[i * 4], rects[i * 4 + 1])) || !fin(Vector2(rects[i * 4 + 2], rects[i * 4 + 3])) || !radius_ok(radii[i]),
				"CrowdSim.set_targets: rects and radii must be finite, radii non-negative");
	}
	crowd_.set_targets(t);
}

void CrowdSim::set_push_zones(const PackedFloat32Array &xyr) {
	ERR_FAIL_COND_MSG(xyr.size() % 3 != 0, "CrowdSim.set_push_zones: expected x, y, radius triples");
	for (int64_t i = 0; i < xyr.size(); i += 3) {
		ERR_FAIL_COND_MSG(!fin(Vector2(xyr[i], xyr[i + 1])) || !radius_ok(xyr[i + 2]), "CrowdSim.set_push_zones: values must be finite, radii non-negative");
	}
	crowd_.set_push_zones(std::vector<float>(xyr.ptr(), xyr.ptr() + xyr.size()));
}

int CrowdSim::advance(double delta) {
	ERR_FAIL_COND_V_MSG(!std::isfinite(delta) || delta < 0.0, 0, "CrowdSim.advance: delta must be finite and non-negative");
	const uint64_t t0 = Time::get_singleton()->get_ticks_usec();
	const int steps = crowd_.advance(float(delta));
	const uint64_t t1 = Time::get_singleton()->get_ticks_usec();
	sim_ms_ = float(t1 - t0) / 1000.0f;
	update_render();
	render_ms_ = float(Time::get_singleton()->get_ticks_usec() - t1) / 1000.0f;
	return steps;
}

Dictionary CrowdSim::take_attacks() {
	auto &a = crowd_.attacks();
	PackedInt64Array agents, targets;
	PackedInt32Array kinds;
	PackedFloat32Array dmg;
	PackedByteArray ranged, on_agent;
	PackedVector2Array from, to;
	const int64_t n = int64_t(a.size());
	agents.resize(n); kinds.resize(n); targets.resize(n); dmg.resize(n); ranged.resize(n); from.resize(n); to.resize(n);
	on_agent.resize(n);
	// raw pointers, taken once: Packed*Array::set checks bounds and copy-on-write per element
	int64_t *wa = agents.ptrw(), *wt = targets.ptrw();
	int32_t *wk = kinds.ptrw();
	float *wd = dmg.ptrw();
	uint8_t *wr = ranged.ptrw(), *wo = on_agent.ptrw();
	Vector2 *wf = from.ptrw(), *wto = to.ptrw();
	for (int64_t i = 0; i < n; i++) {
		const AttackEvent &e = a[size_t(i)];
		wa[i] = e.agent_id;
		wk[i] = e.kind;
		wt[i] = e.target;
		wd[i] = e.damage;
		wr[i] = e.ranged ? 1 : 0;
		wo[i] = e.on_agent ? 1 : 0;
		wf[i] = Vector2(e.from.x, e.from.y);
		wto[i] = Vector2(e.to.x, e.to.y);
	}
	a.clear();
	Dictionary d;
	d["agent"] = agents;
	d["kind"] = kinds;
	d["target"] = targets;
	d["damage"] = dmg;
	d["ranged"] = ranged;
	d["on_agent"] = on_agent;
	d["from"] = from;
	d["to"] = to;
	return d;
}

Dictionary CrowdSim::take_saved() {
	auto &a = crowd_.saved();
	PackedInt64Array ids;
	PackedInt32Array kinds;
	PackedVector2Array pos;
	const int64_t n = int64_t(a.size());
	ids.resize(n); kinds.resize(n); pos.resize(n);
	int64_t *wi = ids.ptrw();
	int32_t *wk = kinds.ptrw();
	Vector2 *wp = pos.ptrw();
	for (int64_t i = 0; i < n; i++) {
		wi[i] = a[size_t(i)].agent_id;
		wk[i] = a[size_t(i)].kind;
		wp[i] = Vector2(a[size_t(i)].pos.x, a[size_t(i)].pos.y);
	}
	a.clear();
	Dictionary d;
	d["id"] = ids;
	d["kind"] = kinds;
	d["pos"] = pos;
	return d;
}

int CrowdSim::get_agent_kind(int64_t id) const {
	if (id < 0 || id > int64_t(0xffffffffu)) return -1;
	return crowd_.kind_of(uint32_t(id));
}

Dictionary CrowdSim::take_deaths() {
	auto &a = crowd_.deaths();
	PackedInt64Array ids;
	PackedInt32Array kinds;
	PackedVector2Array pos;
	PackedFloat32Array radius;
	const int64_t n = int64_t(a.size());
	ids.resize(n); kinds.resize(n); pos.resize(n); radius.resize(n);
	int64_t *wi = ids.ptrw();
	int32_t *wk = kinds.ptrw();
	Vector2 *wp = pos.ptrw();
	float *wr = radius.ptrw();
	for (int64_t i = 0; i < n; i++) {
		wi[i] = a[size_t(i)].agent_id;
		wk[i] = a[size_t(i)].kind;
		wp[i] = Vector2(a[size_t(i)].pos.x, a[size_t(i)].pos.y);
		wr[i] = a[size_t(i)].radius;
	}
	a.clear();
	Dictionary d;
	d["id"] = ids;
	d["kind"] = kinds;
	d["pos"] = pos;
	d["radius"] = radius;
	return d;
}

// ------------------------------------------------------------------ agents

static inline uint32_t to_id(int64_t id) { return (id < 0 || id > 0xffffffffll) ? Crowd::INVALID : uint32_t(id); }

int64_t CrowdSim::spawn(int kind, const Vector2 &pos, float hp, float damage, float rate, bool frenzied) {
	ERR_FAIL_INDEX_V_MSG(kind, int(body_color_.size()), -1, "CrowdSim.spawn: unknown kind (add_kind first)");
	ERR_FAIL_COND_V_MSG(!fin(pos), -1, "CrowdSim.spawn: position must be finite");
	ERR_FAIL_COND_V_MSG(!fin(hp) || hp <= 0.0f || !fin(damage) || damage < 0.0f || !fin(rate) || rate <= 0.0f, -1,
			"CrowdSim.spawn: hp and rate must be positive, damage non-negative, all finite");
	ERR_FAIL_COND_V_MSG(int(crowd_.count()) >= MAX_AGENTS, -1, vformat("CrowdSim.spawn: at most %d agents", MAX_AGENTS));
	const uint32_t id = crowd_.spawn(kind, {pos.x, pos.y}, hp, damage, rate, frenzied);
	return id == Crowd::INVALID ? -1 : int64_t(id);
}

void CrowdSim::clear() { crowd_.clear(); }
int CrowdSim::count() const { return int(crowd_.count()); }
bool CrowdSim::is_alive(int64_t id) const { return crowd_.alive(to_id(id)); }

Vector2 CrowdSim::get_agent_position(int64_t id) const {
	const Vec2 p = crowd_.position(to_id(id));
	return Vector2(p.x, p.y);
}

float CrowdSim::get_agent_radius(int64_t id) const { return crowd_.radius_px(to_id(id)); }

int64_t CrowdSim::nearest(const Vector2 &p, float r) {
	ERR_FAIL_COND_V_MSG(!fin(p) || !radius_ok(r), -1, "CrowdSim.nearest: position and radius must be finite, radius non-negative");
	const uint32_t id = crowd_.nearest({p.x, p.y}, r);
	return id == Crowd::INVALID ? -1 : int64_t(id);
}

PackedInt64Array CrowdSim::query_radius(const Vector2 &p, float r) {
	ERR_FAIL_COND_V_MSG(!fin(p) || !radius_ok(r), PackedInt64Array(), "CrowdSim.query_radius: position and radius must be finite, radius non-negative");
	crowd_.query_radius({p.x, p.y}, r, ids_scratch_);
	PackedInt64Array out;
	out.resize(int64_t(ids_scratch_.size()));
	int64_t *w = out.ptrw();
	for (size_t i = 0; i < ids_scratch_.size(); i++) w[i] = ids_scratch_[i];
	return out;
}

Dictionary CrowdSim::query_segment(const Vector2 &a, const Vector2 &b, float extra, int max_hits) {
	if (!fin(a) || !fin(b) || !radius_ok(extra)) {
		Dictionary empty;
		empty["ids"] = PackedInt64Array();
		empty["pos"] = PackedVector2Array();
		ERR_FAIL_V_MSG(empty, "CrowdSim.query_segment: points and extra must be finite, extra non-negative");
	}
	crowd_.query_segment({a.x, a.y}, {b.x, b.y}, extra, max_hits, hits_scratch_);
	PackedInt64Array ids;
	PackedVector2Array pos;
	ids.resize(hits_scratch_.size());
	pos.resize(hits_scratch_.size());
	int64_t *wi = ids.ptrw();
	Vector2 *wp = pos.ptrw();
	for (size_t i = 0; i < hits_scratch_.size(); i++) {
		wi[i] = hits_scratch_[i].id;
		wp[i] = Vector2(hits_scratch_[i].pos.x, hits_scratch_[i].pos.y);
	}
	Dictionary d;
	d["ids"] = ids;
	d["pos"] = pos;
	return d;
}

PackedVector2Array CrowdSim::get_positions() const {
	PackedVector2Array out;
	const size_t n = crowd_.count();
	out.resize(n);
	Vector2 *w = out.ptrw();
	for (size_t i = 0; i < n; i++) w[i] = Vector2(crowd_.px()[i], crowd_.py()[i]);
	return out;
}

void CrowdSim::damage(int64_t id, float amount) {
	ERR_FAIL_COND_MSG(!fin(amount), "CrowdSim.damage: amount must be finite");
	crowd_.damage(to_id(id), amount);
}

int CrowdSim::damage_radius(const Vector2 &p, float r, float amount) {
	ERR_FAIL_COND_V_MSG(!fin(p) || !radius_ok(r) || !fin(amount), 0, "CrowdSim.damage_radius: values must be finite, radius non-negative");
	return crowd_.damage_radius({p.x, p.y}, r, amount);
}

void CrowdSim::push_radius(const Vector2 &p, float r, float dist) {
	ERR_FAIL_COND_MSG(!fin(p) || !radius_ok(r) || !fin(dist) || std::fabs(dist) > MAX_RADIUS, "CrowdSim.push_radius: values must be finite, radius non-negative");
	crowd_.push_radius({p.x, p.y}, r, dist);
}

void CrowdSim::slow_radius(const Vector2 &p, float r, float seconds) {
	ERR_FAIL_COND_MSG(!fin(p) || !radius_ok(r) || !fin(seconds) || seconds < 0.0f, "CrowdSim.slow_radius: values must be finite and non-negative");
	crowd_.slow_radius({p.x, p.y}, r, seconds);
}

void CrowdSim::set_max_steps(int n) {
	ERR_FAIL_COND_MSG(n < 1 || n > 1024, "CrowdSim.max_steps: must be between 1 and 1024");
	crowd_.set_max_steps(n);
}

void CrowdSim::set_frozen(bool f) {
	frozen_ = f;
	crowd_.set_frozen(f);
}

void CrowdSim::set_recycle_rect(const Rect2 &r) {
	ERR_FAIL_COND_MSG(!fin(r.position) || !fin(r.size), "CrowdSim.set_recycle_rect: rect must be finite");
	recycle_rect_ = r;
	crowd_.set_recycle(r.size.x > 0.0f && r.size.y > 0.0f, {r.position.x, r.position.y}, {r.size.x, r.size.y});
}

// ------------------------------------------------------------------ rendering

void CrowdSim::update_render() {
	if (!is_inside_tree()) return;
	ensure_meshes();
	RenderingServer *rs = RenderingServer::get_singleton();
	const int n = int(crowd_.count());
	ensure_layer(outline_, body_mesh_->get_rid(), n);
	ensure_layer(body_, body_mesh_->get_rid(), n);
	const float t = crowd_.grid().tile();
	const auto &px = crowd_.px(), &py = crowd_.py(), &hx = crowd_.hx(), &hy = crowd_.hy();
	const auto &hp = crowd_.hp(), &mhp = crowd_.max_hp(), &slow = crowd_.slow();
	const auto &kind = crowd_.kinds();
	const auto &fr = crowd_.frenzied();
	float *ow = outline_.buffer.ptrw();
	float *bw = body_.buffer.ptrw();
	int bars = 0, shown = 0;
	for (int i = 0; i < n; i++) {
		if (hp[i] <= 0.0f) continue;
		const uint16_t k = kind[i];
		const float r = crowd_.kind(k).radius * t;
		float cx = hx[i], cy = hy[i];
		const float l = std::sqrt(cx * cx + cy * cy);
		if (l < 0.1f) { cx = -1.0f; cy = 0.0f; } else { cx /= l; cy /= l; }
		const Color &oc = fr[i] ? FRENZY_OUTLINE : (slow[i] > 0.0f ? SLOW_OUTLINE : outline_color_[k]);
		const float grow = fr[i] ? 2.0f : 1.5f;
		put(ow + shown * STRIDE, cx, cy, r + grow, r + grow, px[i], py[i], oc);
		put(bw + shown * STRIDE, cx, cy, r, r, px[i], py[i], body_color_[k]);
		shown++;
		if (hp[i] < mhp[i] && mhp[i] >= bar_min_hp_[k]) bars++;
	}
	// Never upload into a multimesh that has no storage yet: WebGL rejects it.
	if (outline_.capacity > 0) {
		rs->multimesh_set_buffer(outline_.multimesh, outline_.buffer);
		rs->multimesh_set_buffer(body_.multimesh, body_.buffer);
		rs->multimesh_set_visible_instances(outline_.multimesh, shown);
		rs->multimesh_set_visible_instances(body_.multimesh, shown);
	}

	ensure_layer(bars_, quad_mesh_->get_rid(), bars * 2);
	float *qw = bars_.buffer.ptrw();
	int q = 0;
	if (bars > 0) {
		for (int i = 0; i < n; i++) {
			const uint16_t k = kind[i];
			if (hp[i] <= 0.0f || !(hp[i] < mhp[i] && mhp[i] >= bar_min_hp_[k])) continue;
			const float r = crowd_.kind(k).radius * t;
			const float x = px[i] - r, y = py[i] - r - 6.0f;
			put(qw + (q++) * STRIDE, 1, 0, r * 2.0f, 3.0f, x, y, BAR_BG);
			put(qw + (q++) * STRIDE, 1, 0, r * 2.0f * std::max(0.0f, hp[i] / mhp[i]), 3.0f, x, y, Color(0.702f, 0.424f, 1.0f));
		}
	}
	if (bars_.capacity > 0) {
		rs->multimesh_set_buffer(bars_.multimesh, bars_.buffer);
		rs->multimesh_set_visible_instances(bars_.multimesh, q);
	}
}

void CrowdSim::_notification(int what) {
	if (what == NOTIFICATION_DRAW && self_draw_) {
		add_to_canvas_item(get_canvas_item());
	}
}

// Issue the crowd's draw commands into any canvas item. Lets a parent's _draw()
// place the crowd between its own layers (ground below, units/effects above).
void CrowdSim::add_to_canvas_item(const RID &canvas_item) {
	ERR_FAIL_COND(!canvas_item.is_valid());
	if (!outline_.multimesh.is_valid()) {
		update_render();
	}
	if (!outline_.multimesh.is_valid()) {
		return;  // not in the tree yet
	}
	RenderingServer *rs = RenderingServer::get_singleton();
	rs->canvas_item_add_multimesh(canvas_item, outline_.multimesh);
	rs->canvas_item_add_multimesh(canvas_item, body_.multimesh);
	rs->canvas_item_add_multimesh(canvas_item, bars_.multimesh);
}

void CrowdSim::set_self_draw(bool on) {
	self_draw_ = on;
	queue_redraw();
}

// ------------------------------------------------------------------ bindings

void CrowdSim::_bind_methods() {
	ClassDB::bind_method(D_METHOD("configure", "width", "height", "tile", "seed"), &CrowdSim::configure);
	ClassDB::bind_method(D_METHOD("set_terrain", "blocked"), &CrowdSim::set_terrain);
	ClassDB::bind_method(D_METHOD("set_walls", "handles"), &CrowdSim::set_walls);
	ClassDB::bind_method(D_METHOD("set_goal", "cells", "rect"), &CrowdSim::set_goal);
	ClassDB::bind_method(D_METHOD("rebuild_field"), &CrowdSim::rebuild_field);
	ClassDB::bind_method(D_METHOD("set_shelters", "cells"), &CrowdSim::set_shelters);
	ClassDB::bind_method(D_METHOD("rebuild_field_later", "delay_steps"), &CrowdSim::rebuild_field_later, DEFVAL(6));
	ClassDB::bind_method(D_METHOD("is_field_pending"), &CrowdSim::is_field_pending);
	ADD_PROPERTY(PropertyInfo(Variant::BOOL, "field_pending", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "", "is_field_pending");
	ClassDB::bind_method(D_METHOD("get_shelter_field"), &CrowdSim::get_shelter_field);
	ClassDB::bind_method(D_METHOD("get_field"), &CrowdSim::get_field);
	ClassDB::bind_method(D_METHOD("add_kind", "definition"), &CrowdSim::add_kind);
	ClassDB::bind_method(D_METHOD("set_targets", "handles", "kinds", "rects", "radii"), &CrowdSim::set_targets);
	ClassDB::bind_method(D_METHOD("set_push_zones", "xyr"), &CrowdSim::set_push_zones);
	ClassDB::bind_method(D_METHOD("advance", "delta"), &CrowdSim::advance);
	ClassDB::bind_method(D_METHOD("take_attacks"), &CrowdSim::take_attacks);
	ClassDB::bind_method(D_METHOD("take_deaths"), &CrowdSim::take_deaths);
	ClassDB::bind_method(D_METHOD("take_saved"), &CrowdSim::take_saved);
	ClassDB::bind_method(D_METHOD("get_agent_kind", "id"), &CrowdSim::get_agent_kind);
	ClassDB::bind_method(D_METHOD("set_queries_include_civilians", "on"), &CrowdSim::set_queries_include_civilians);
	ClassDB::bind_method(D_METHOD("get_queries_include_civilians"), &CrowdSim::get_queries_include_civilians);
	ADD_PROPERTY(PropertyInfo(Variant::BOOL, "queries_include_civilians"), "set_queries_include_civilians", "get_queries_include_civilians");
	ClassDB::bind_method(D_METHOD("spawn", "kind", "position", "hp", "damage", "rate", "frenzied"), &CrowdSim::spawn);
	ClassDB::bind_method(D_METHOD("clear"), &CrowdSim::clear);
	ClassDB::bind_method(D_METHOD("count"), &CrowdSim::count);
	ClassDB::bind_method(D_METHOD("is_alive", "id"), &CrowdSim::is_alive);
	ClassDB::bind_method(D_METHOD("get_agent_position", "id"), &CrowdSim::get_agent_position);
	ClassDB::bind_method(D_METHOD("get_agent_radius", "id"), &CrowdSim::get_agent_radius);
	ClassDB::bind_method(D_METHOD("nearest", "position", "radius"), &CrowdSim::nearest);
	ClassDB::bind_method(D_METHOD("query_radius", "position", "radius"), &CrowdSim::query_radius);
	ClassDB::bind_method(D_METHOD("query_segment", "from", "to", "extra", "max_hits"), &CrowdSim::query_segment);
	ClassDB::bind_method(D_METHOD("get_positions"), &CrowdSim::get_positions);
	ClassDB::bind_method(D_METHOD("damage", "id", "amount"), &CrowdSim::damage);
	ClassDB::bind_method(D_METHOD("damage_radius", "position", "radius", "amount"), &CrowdSim::damage_radius);
	ClassDB::bind_method(D_METHOD("push_radius", "position", "radius", "distance"), &CrowdSim::push_radius);
	ClassDB::bind_method(D_METHOD("slow_radius", "position", "radius", "seconds"), &CrowdSim::slow_radius);
	ClassDB::bind_method(D_METHOD("update_render"), &CrowdSim::update_render);
	ClassDB::bind_method(D_METHOD("add_to_canvas_item", "canvas_item"), &CrowdSim::add_to_canvas_item);
	ClassDB::bind_method(D_METHOD("set_self_draw", "on"), &CrowdSim::set_self_draw);
	ClassDB::bind_method(D_METHOD("get_self_draw"), &CrowdSim::get_self_draw);
	ClassDB::bind_method(D_METHOD("set_frozen", "frozen"), &CrowdSim::set_frozen);
	ClassDB::bind_method(D_METHOD("is_frozen"), &CrowdSim::is_frozen);
	ClassDB::bind_method(D_METHOD("set_recycle_rect", "rect"), &CrowdSim::set_recycle_rect);
	ClassDB::bind_method(D_METHOD("get_recycle_rect"), &CrowdSim::get_recycle_rect);
	ClassDB::bind_method(D_METHOD("get_sim_ms"), &CrowdSim::get_sim_ms);
	ClassDB::bind_method(D_METHOD("get_render_ms"), &CrowdSim::get_render_ms);
	ClassDB::bind_method(D_METHOD("get_checksum"), &CrowdSim::get_checksum);
	ClassDB::bind_method(D_METHOD("set_max_steps", "steps"), &CrowdSim::set_max_steps);
	ClassDB::bind_method(D_METHOD("get_max_steps"), &CrowdSim::get_max_steps);
	ClassDB::bind_method(D_METHOD("get_dropped_seconds"), &CrowdSim::get_dropped_seconds);
	ADD_PROPERTY(PropertyInfo(Variant::INT, "max_steps", PROPERTY_HINT_RANGE, "1,1024"), "set_max_steps", "get_max_steps");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "dropped_seconds", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "", "get_dropped_seconds");
	ClassDB::bind_method(D_METHOD("set_threaded", "on"), &CrowdSim::set_threaded);
	ClassDB::bind_method(D_METHOD("is_threaded"), &CrowdSim::is_threaded);
	ADD_PROPERTY(PropertyInfo(Variant::BOOL, "threaded"), "set_threaded", "is_threaded");
	ADD_PROPERTY(PropertyInfo(Variant::BOOL, "frozen"), "set_frozen", "is_frozen");
	ADD_PROPERTY(PropertyInfo(Variant::BOOL, "self_draw"), "set_self_draw", "get_self_draw");
	ADD_PROPERTY(PropertyInfo(Variant::RECT2, "recycle_rect"), "set_recycle_rect", "get_recycle_rect");
	ADD_PROPERTY(PropertyInfo(Variant::INT, "agent_count", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "", "count");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "sim_ms", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "", "get_sim_ms");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "render_ms", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "", "get_render_ms");
}

} // namespace current
