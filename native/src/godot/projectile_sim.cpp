#include "projectile_sim.h"

#include <godot_cpp/classes/physics_direct_space_state3d.hpp>
#include <godot_cpp/classes/physics_ray_query_parameters3d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>

#include <cmath>
#include <cstring>

using namespace godot;

namespace current {

static bool fin(const Vector3 &v) { return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z); }
static Vec3 v3(const Vector3 &v) { return Vec3(float(v.x), float(v.y), float(v.z)); }
static Vector3 gv(const Vec3 &v) { return Vector3(v.x, v.y, v.z); }

ProjectileSim::ProjectileSim() {}

void ProjectileSim::set_gravity(const Vector3 &g) {
	ERR_FAIL_COND_MSG(!fin(g), "ProjectileSim.gravity must be finite");
	p_.set_gravity(v3(g));
}

Vector3 ProjectileSim::get_gravity() const { return gv(p_.gravity()); }

int64_t ProjectileSim::spawn(const Vector3 &position, const Vector3 &velocity, float damage, float radius, float life,
		int64_t layers, int64_t owner, int pierce, int tag, float gravity_scale, float drag) {
	ProjectileDesc d;
	d.pos = v3(position);
	d.vel = v3(velocity);
	d.damage = damage;
	d.radius = radius;
	d.life = life;
	d.layers = uint32_t(layers & 0xffffffffll);
	d.owner = owner;
	d.pierce = pierce;
	d.tag = tag;
	d.gravity_scale = gravity_scale;
	d.drag = drag;
	const uint64_t id = p_.spawn(d);
	ERR_FAIL_COND_V_MSG(id == 0, 0,
			p_.size() >= Projectiles::MAX_PROJECTILES
					? vformat("ProjectileSim.spawn: the limit of %d projectiles is reached", int64_t(Projectiles::MAX_PROJECTILES))
					: String("ProjectileSim.spawn: position, velocity and the numbers must be finite; radius, life, drag and pierce 0 or more"));
	return int64_t(id);
}

bool ProjectileSim::remove(int64_t id) { return p_.remove(uint64_t(id)); }
bool ProjectileSim::is_alive(int64_t id) const { return p_.alive(uint64_t(id)); }

int ProjectileSim::step(float delta) {
	ERR_FAIL_COND_V_MSG(!std::isfinite(delta) || delta < 0.0f, 0, "ProjectileSim.step: delta must be a finite number, 0 or more");
	PhysicsDirectSpaceState3D *space = nullptr;
	if (world_.is_valid() && world_mask_ != 0) space = world_->get_direct_space_state();
	Ref<PhysicsRayQueryParameters3D> q;
	if (space) {
		q.instantiate();
		q->set_collision_mask(world_mask_);
		q->set_exclude(exclude_);
		q->set_collide_with_areas(false);
		p_.set_world_cast([space, &q](const Vec3 &from, const Vec3 &to, float, float &t, Vec3 &point, Vec3 &normal) {
			q->set_from(gv(from));
			q->set_to(gv(to));
			const Dictionary r = space->intersect_ray(q);
			if (r.is_empty()) return false;
			const Vector3 p = r["position"];
			const Vector3 n = r["normal"];
			const Vec3 d = to - from;
			const float dd = d.length_sq();
			t = dd > 0.0f ? (v3(p) - from).dot(d) / dd : 0.0f;
			point = v3(p);
			normal = v3(n);
			return true;
		});
	} else {
		p_.set_world_cast(nullptr);
	}
	p_.step(delta, targets_.is_valid() ? &targets_->index() : nullptr);
	p_.set_world_cast(nullptr);  // the lambda holds a pointer into this call
	return int(p_.events().size());
}

Dictionary ProjectileSim::get_events() const {
	const auto &ev = p_.events();
	const int64_t n = int64_t(ev.size());
	PackedInt64Array ids, targets;
	PackedByteArray kinds, stopped;
	PackedInt32Array tags;
	PackedFloat32Array damage;
	PackedVector3Array points, normals, vels;
	ids.resize(n);
	targets.resize(n);
	kinds.resize(n);
	stopped.resize(n);
	tags.resize(n);
	damage.resize(n);
	points.resize(n);
	normals.resize(n);
	vels.resize(n);
	int64_t *wi = ids.ptrw(), *wt = targets.ptrw();
	uint8_t *wk = kinds.ptrw(), *ws = stopped.ptrw();
	int32_t *wg = tags.ptrw();
	float *wd = damage.ptrw();
	Vector3 *wp = points.ptrw(), *wn = normals.ptrw(), *wv = vels.ptrw();
	for (int64_t i = 0; i < n; i++) {
		wi[i] = int64_t(ev[i].id);
		wt[i] = ev[i].target;
		wk[i] = uint8_t(ev[i].kind);
		ws[i] = ev[i].stopped ? 1 : 0;
		wg[i] = ev[i].tag;
		wd[i] = ev[i].damage;
		wp[i] = gv(ev[i].point);
		wn[i] = gv(ev[i].normal);
		wv[i] = gv(ev[i].vel);
	}
	Dictionary out;
	out["ids"] = ids;
	out["kinds"] = kinds;
	out["targets"] = targets;
	out["tags"] = tags;
	out["damage"] = damage;
	out["points"] = points;
	out["normals"] = normals;
	out["velocities"] = vels;
	out["stopped"] = stopped;
	return out;
}

PackedInt64Array ProjectileSim::get_ids() const {
	PackedInt64Array out;
	out.resize(int64_t(p_.size()));
	int64_t *w = out.ptrw();
	for (size_t i = 0; i < p_.size(); i++) w[i] = int64_t(p_.id_at(i));
	return out;
}

PackedVector3Array ProjectileSim::get_positions() const {
	PackedVector3Array out;
	out.resize(int64_t(p_.size()));
	Vector3 *w = out.ptrw();
	for (size_t i = 0; i < p_.size(); i++) w[i] = gv(p_.pos_at(i));
	return out;
}

PackedVector3Array ProjectileSim::get_velocities() const {
	PackedVector3Array out;
	out.resize(int64_t(p_.size()));
	Vector3 *w = out.ptrw();
	for (size_t i = 0; i < p_.size(); i++) w[i] = gv(p_.vel_at(i));
	return out;
}

Vector3 ProjectileSim::get_position(int64_t id) const {
	Vec3 p, v;
	ERR_FAIL_COND_V_MSG(!p_.get(uint64_t(id), p, v), Vector3(), vformat("ProjectileSim.get_position: no live projectile %d", id));
	return gv(p);
}

Vector3 ProjectileSim::get_velocity(int64_t id) const {
	Vec3 p, v;
	ERR_FAIL_COND_V_MSG(!p_.get(uint64_t(id), p, v), Vector3(), vformat("ProjectileSim.get_velocity: no live projectile %d", id));
	return gv(v);
}

// One instance per projectile, facing along its velocity (-Z forward, as Godot looks), and
// `stretch` seconds of travel long on Z (0 keeps the mesh's own length): tracers and streaks.
void ProjectileSim::update_multimesh(const Ref<MultiMesh> &mm, float stretch) const {
	ERR_FAIL_COND_MSG(mm.is_null(), "ProjectileSim.update_multimesh: no MultiMesh");
	ERR_FAIL_COND_MSG(mm->get_transform_format() != MultiMesh::TRANSFORM_3D, "ProjectileSim.update_multimesh: the MultiMesh must use TRANSFORM_3D");
	ERR_FAIL_COND_MSG(!std::isfinite(stretch) || stretch < 0.0f, "ProjectileSim.update_multimesh: stretch must be 0 or more");
	const int n = int(p_.size());
	if (mm->get_instance_count() < n) {
		int cap = 64;
		while (cap < n) cap *= 2;
		mm->set_instance_count(cap);
	}
	const int stride = 12 + (mm->is_using_colors() ? 4 : 0) + (mm->is_using_custom_data() ? 4 : 0);
	PackedFloat32Array buf;
	buf.resize(int64_t(mm->get_instance_count()) * stride);
	float *w = buf.ptrw();
	std::memset(w, 0, size_t(buf.size()) * sizeof(float));
	for (int i = 0; i < n; i++) {
		const Vector3 o = gv(p_.pos_at(i));
		const Vector3 v = gv(p_.vel_at(i));
		const float speed = float(v.length());
		Basis b;
		if (speed > 1e-6f) {
			const Vector3 fwd = v / speed;
			const Vector3 up = std::fabs(fwd.y) > 0.99f ? Vector3(1, 0, 0) : Vector3(0, 1, 0);
			b = Basis::looking_at(fwd, up);
			if (stretch > 0.0f) b.scale_local(Vector3(1, 1, speed * stretch));
		}
		float *r = w + size_t(i) * stride;
		// Godot's 3D multimesh layout: a 3x4 row-major matrix, basis rows then origin per row.
		r[0] = b.rows[0].x; r[1] = b.rows[0].y; r[2] = b.rows[0].z; r[3] = o.x;
		r[4] = b.rows[1].x; r[5] = b.rows[1].y; r[6] = b.rows[1].z; r[7] = o.y;
		r[8] = b.rows[2].x; r[9] = b.rows[2].y; r[10] = b.rows[2].z; r[11] = o.z;
		if (mm->is_using_colors()) { r[12] = 1; r[13] = 1; r[14] = 1; r[15] = 1; }
	}
	mm->set_buffer(buf);
	mm->set_visible_instance_count(n);
}

void ProjectileSim::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_gravity", "gravity"), &ProjectileSim::set_gravity);
	ClassDB::bind_method(D_METHOD("get_gravity"), &ProjectileSim::get_gravity);
	ADD_PROPERTY(PropertyInfo(Variant::VECTOR3, "gravity"), "set_gravity", "get_gravity");
	ClassDB::bind_method(D_METHOD("set_targets", "targets"), &ProjectileSim::set_targets);
	ClassDB::bind_method(D_METHOD("get_targets"), &ProjectileSim::get_targets);
	ADD_PROPERTY(PropertyInfo(Variant::OBJECT, "targets", PROPERTY_HINT_RESOURCE_TYPE, "SpatialQuery"), "set_targets", "get_targets");
	ClassDB::bind_method(D_METHOD("set_world", "world"), &ProjectileSim::set_world);
	ClassDB::bind_method(D_METHOD("get_world"), &ProjectileSim::get_world);
	ADD_PROPERTY(PropertyInfo(Variant::OBJECT, "world", PROPERTY_HINT_RESOURCE_TYPE, "World3D"), "set_world", "get_world");
	ClassDB::bind_method(D_METHOD("set_world_collision_mask", "mask"), &ProjectileSim::set_world_collision_mask);
	ClassDB::bind_method(D_METHOD("get_world_collision_mask"), &ProjectileSim::get_world_collision_mask);
	ADD_PROPERTY(PropertyInfo(Variant::INT, "world_collision_mask", PROPERTY_HINT_LAYERS_3D_PHYSICS), "set_world_collision_mask", "get_world_collision_mask");
	ClassDB::bind_method(D_METHOD("set_world_exclude", "rids"), &ProjectileSim::set_world_exclude);
	ClassDB::bind_method(D_METHOD("get_world_exclude"), &ProjectileSim::get_world_exclude);
	ADD_PROPERTY(PropertyInfo(Variant::ARRAY, "world_exclude", PROPERTY_HINT_ARRAY_TYPE, "RID"), "set_world_exclude", "get_world_exclude");

	const int64_t all = 0xffffffffll;
	ClassDB::bind_method(D_METHOD("spawn", "position", "velocity", "damage", "radius", "life", "layers", "owner", "pierce", "tag", "gravity_scale", "drag"),
			&ProjectileSim::spawn, DEFVAL(0.0f), DEFVAL(0.05f), DEFVAL(3.0f), DEFVAL(all), DEFVAL(0), DEFVAL(0), DEFVAL(0), DEFVAL(0.0f), DEFVAL(0.0f));
	ClassDB::bind_method(D_METHOD("remove", "id"), &ProjectileSim::remove);
	ClassDB::bind_method(D_METHOD("is_alive", "id"), &ProjectileSim::is_alive);
	ClassDB::bind_method(D_METHOD("clear"), &ProjectileSim::clear);
	ClassDB::bind_method(D_METHOD("get_count"), &ProjectileSim::get_count);
	ClassDB::bind_method(D_METHOD("step", "delta"), &ProjectileSim::step);
	ClassDB::bind_method(D_METHOD("get_events"), &ProjectileSim::get_events);
	ClassDB::bind_method(D_METHOD("get_ids"), &ProjectileSim::get_ids);
	ClassDB::bind_method(D_METHOD("get_positions"), &ProjectileSim::get_positions);
	ClassDB::bind_method(D_METHOD("get_velocities"), &ProjectileSim::get_velocities);
	ClassDB::bind_method(D_METHOD("get_position", "id"), &ProjectileSim::get_position);
	ClassDB::bind_method(D_METHOD("get_velocity", "id"), &ProjectileSim::get_velocity);
	ClassDB::bind_method(D_METHOD("update_multimesh", "multimesh", "stretch"), &ProjectileSim::update_multimesh, DEFVAL(0.0f));

	BIND_ENUM_CONSTANT(EVENT_HIT);
	BIND_ENUM_CONSTANT(EVENT_WORLD);
	BIND_ENUM_CONSTANT(EVENT_EXPIRED);
}

} // namespace current
