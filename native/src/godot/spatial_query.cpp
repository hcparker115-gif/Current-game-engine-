#include "spatial_query.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>

#include <algorithm>
#include <cmath>
#include <cstring>

using namespace godot;

namespace current {

static bool fin(const Vector3 &v) { return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z); }
static Vec3 v3(const Vector3 &v) { return Vec3(float(v.x), float(v.y), float(v.z)); }
static Vector3 gv(const Vec3 &v) { return Vector3(v.x, v.y, v.z); }
static uint32_t mask(int64_t layers) { return uint32_t(layers & 0xffffffffll); }

static PackedInt64Array to_packed(const std::vector<int64_t> &v) {
	PackedInt64Array out;
	out.resize(int64_t(v.size()));
	if (!v.empty()) std::memcpy(out.ptrw(), v.data(), v.size() * sizeof(int64_t));
	return out;
}

void SpatialQuery::set_cell_size(float s) {
	ERR_FAIL_COND_MSG(!idx_.set_cell_size(s), "SpatialQuery.cell_size must be a positive number");
}

bool SpatialQuery::set_item(int64_t handle, const Vector3 &position, float radius, int64_t layers) {
	ERR_FAIL_COND_V_MSG(handle == 0, false, "SpatialQuery.set_item: handle 0 is reserved (it means none)");
	ERR_FAIL_COND_V_MSG(!fin(position), false, "SpatialQuery.set_item: position must be finite");
	ERR_FAIL_COND_V_MSG(!std::isfinite(radius) || radius < 0.0f, false, "SpatialQuery.set_item: radius must be a finite number, 0 or more");
	ERR_FAIL_COND_V_MSG(!idx_.set(handle, v3(position), radius, mask(layers)), false,
			vformat("SpatialQuery.set_item: the index is full (%d items)", int64_t(SpatialIndex::MAX_ITEMS)));
	return true;
}

bool SpatialQuery::move_item(int64_t handle, const Vector3 &position) {
	ERR_FAIL_COND_V_MSG(!fin(position), false, "SpatialQuery.move_item: position must be finite");
	return idx_.move(handle, v3(position));
}

int SpatialQuery::move_items(const PackedInt64Array &handles, const PackedVector3Array &positions) {
	ERR_FAIL_COND_V_MSG(handles.size() != positions.size(), 0,
			vformat("SpatialQuery.move_items: %d handles but %d positions", handles.size(), positions.size()));
	const int64_t *h = handles.ptr();
	const Vector3 *p = positions.ptr();
	int moved = 0;
	for (int64_t i = 0; i < handles.size(); i++)
		if (fin(p[i]) && idx_.move(h[i], v3(p[i]))) moved++;
	return moved;
}

bool SpatialQuery::remove_item(int64_t handle) { return idx_.remove(handle); }

Vector3 SpatialQuery::get_item_position(int64_t handle) const {
	Vec3 p;
	float r;
	uint32_t l;
	ERR_FAIL_COND_V_MSG(!idx_.get(handle, p, r, l), Vector3(), vformat("SpatialQuery.get_item_position: no item %d", handle));
	return gv(p);
}

float SpatialQuery::get_item_radius(int64_t handle) const {
	Vec3 p;
	float r;
	uint32_t l;
	ERR_FAIL_COND_V_MSG(!idx_.get(handle, p, r, l), 0.0f, vformat("SpatialQuery.get_item_radius: no item %d", handle));
	return r;
}

PackedInt64Array SpatialQuery::get_handles() const {
	std::vector<int64_t> h = idx_.handles();
	std::sort(h.begin(), h.end());
	return to_packed(h);
}

PackedInt64Array SpatialQuery::query_sphere(const Vector3 &center, float radius, int64_t layers, int max_results) const {
	ERR_FAIL_COND_V_MSG(!fin(center) || !std::isfinite(radius) || radius < 0.0f, PackedInt64Array(),
			"SpatialQuery.query_sphere: center must be finite and radius a finite number, 0 or more");
	ERR_FAIL_COND_V_MSG(max_results < 0, PackedInt64Array(), "SpatialQuery.query_sphere: max_results must be 0 (all) or more");
	idx_.query_sphere(v3(center), radius, mask(layers), size_t(max_results), ids_);
	return to_packed(ids_);
}

PackedInt64Array SpatialQuery::query_box(const AABB &box, int64_t layers) const {
	ERR_FAIL_COND_V_MSG(!fin(box.position) || !fin(box.size), PackedInt64Array(), "SpatialQuery.query_box: the box must be finite");
	const AABB b = box.abs();
	idx_.query_box(v3(b.position), v3(b.position + b.size), mask(layers), ids_);
	return to_packed(ids_);
}

int64_t SpatialQuery::nearest(const Vector3 &center, float max_distance, int64_t layers, int64_t ignore) const {
	ERR_FAIL_COND_V_MSG(!fin(center) || std::isnan(max_distance) || max_distance < 0.0f, 0,
			"SpatialQuery.nearest: center must be finite and max_distance 0 or more (INF for no limit)");
	idx_.nearest(v3(center), 1, max_distance, mask(layers), ignore, ids_);
	return ids_.empty() ? 0 : ids_[0];
}

PackedInt64Array SpatialQuery::nearest_k(const Vector3 &center, int count, float max_distance, int64_t layers, int64_t ignore) const {
	ERR_FAIL_COND_V_MSG(!fin(center) || std::isnan(max_distance) || max_distance < 0.0f || count < 0, PackedInt64Array(),
			"SpatialQuery.nearest_k: center must be finite, count 0 or more and max_distance 0 or more (INF for no limit)");
	idx_.nearest(v3(center), size_t(count), max_distance, mask(layers), ignore, ids_);
	return to_packed(ids_);
}

Dictionary SpatialQuery::sweep(const Vector3 &from, const Vector3 &to, float radius, int64_t layers, const PackedInt64Array &ignore, int max_hits) const {
	Dictionary out;
	PackedInt64Array handles;
	PackedVector3Array points, normals;
	PackedFloat32Array fractions;
	out["handles"] = handles;
	out["points"] = points;
	out["normals"] = normals;
	out["fractions"] = fractions;
	ERR_FAIL_COND_V_MSG(!fin(from) || !fin(to) || !std::isfinite(radius) || radius < 0.0f || max_hits < 0, out,
			"SpatialQuery.sweep: points must be finite, radius 0 or more, max_hits 0 (all) or more");
	idx_.sweep(v3(from), v3(to), radius, mask(layers), ignore.ptr(), size_t(ignore.size()), size_t(max_hits), hits_);
	const int64_t n = int64_t(hits_.size());
	handles.resize(n);
	points.resize(n);
	normals.resize(n);
	fractions.resize(n);
	for (int64_t i = 0; i < n; i++) {
		handles.set(i, hits_[i].handle);
		points.set(i, gv(hits_[i].point));
		normals.set(i, gv(hits_[i].normal));
		fractions.set(i, hits_[i].t);
	}
	out["handles"] = handles;
	out["points"] = points;
	out["normals"] = normals;
	out["fractions"] = fractions;
	return out;
}

Dictionary SpatialQuery::raycast(const Vector3 &from, const Vector3 &to, float radius, int64_t layers, const PackedInt64Array &ignore) const {
	Dictionary out;
	ERR_FAIL_COND_V_MSG(!fin(from) || !fin(to) || !std::isfinite(radius) || radius < 0.0f, out,
			"SpatialQuery.raycast: points must be finite and radius 0 or more");
	idx_.sweep(v3(from), v3(to), radius, mask(layers), ignore.ptr(), size_t(ignore.size()), 1, hits_);
	if (hits_.empty()) return out;
	out["handle"] = hits_[0].handle;
	out["position"] = gv(hits_[0].point);
	out["normal"] = gv(hits_[0].normal);
	out["fraction"] = hits_[0].t;
	return out;
}

PackedInt64Array SpatialQuery::get_pairs(float margin, int64_t layers) const {
	ERR_FAIL_COND_V_MSG(!std::isfinite(margin), PackedInt64Array(), "SpatialQuery.get_pairs: margin must be finite");
	idx_.pairs(margin, mask(layers), ids_);
	return to_packed(ids_);
}

PackedVector3Array SpatialQuery::get_separation(const PackedInt64Array &handles, int64_t layers, bool planar) const {
	idx_.separation(handles.ptr(), size_t(handles.size()), mask(layers), planar, vecs_);
	PackedVector3Array out;
	out.resize(int64_t(vecs_.size()));
	Vector3 *w = out.ptrw();
	for (size_t i = 0; i < vecs_.size(); i++) w[i] = gv(vecs_[i]);
	return out;
}

void SpatialQuery::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_cell_size", "size"), &SpatialQuery::set_cell_size);
	ClassDB::bind_method(D_METHOD("get_cell_size"), &SpatialQuery::get_cell_size);
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "cell_size"), "set_cell_size", "get_cell_size");

	ClassDB::bind_method(D_METHOD("set_item", "handle", "position", "radius", "layers"), &SpatialQuery::set_item, DEFVAL(0.5f), DEFVAL(1));
	ClassDB::bind_method(D_METHOD("move_item", "handle", "position"), &SpatialQuery::move_item);
	ClassDB::bind_method(D_METHOD("move_items", "handles", "positions"), &SpatialQuery::move_items);
	ClassDB::bind_method(D_METHOD("remove_item", "handle"), &SpatialQuery::remove_item);
	ClassDB::bind_method(D_METHOD("has_item", "handle"), &SpatialQuery::has_item);
	ClassDB::bind_method(D_METHOD("clear"), &SpatialQuery::clear);
	ClassDB::bind_method(D_METHOD("get_item_count"), &SpatialQuery::get_item_count);
	ClassDB::bind_method(D_METHOD("get_item_position", "handle"), &SpatialQuery::get_item_position);
	ClassDB::bind_method(D_METHOD("get_item_radius", "handle"), &SpatialQuery::get_item_radius);
	ClassDB::bind_method(D_METHOD("get_handles"), &SpatialQuery::get_handles);

	const int64_t all = 0xffffffffll;
	ClassDB::bind_method(D_METHOD("query_sphere", "center", "radius", "layers", "max_results"), &SpatialQuery::query_sphere, DEFVAL(all), DEFVAL(0));
	ClassDB::bind_method(D_METHOD("query_box", "box", "layers"), &SpatialQuery::query_box, DEFVAL(all));
	ClassDB::bind_method(D_METHOD("nearest", "center", "max_distance", "layers", "ignore"), &SpatialQuery::nearest, DEFVAL(INFINITY), DEFVAL(all), DEFVAL(0));
	ClassDB::bind_method(D_METHOD("nearest_k", "center", "count", "max_distance", "layers", "ignore"), &SpatialQuery::nearest_k, DEFVAL(INFINITY), DEFVAL(all), DEFVAL(0));
	ClassDB::bind_method(D_METHOD("sweep", "from", "to", "radius", "layers", "ignore", "max_hits"), &SpatialQuery::sweep,
			DEFVAL(0.0f), DEFVAL(all), DEFVAL(PackedInt64Array()), DEFVAL(0));
	ClassDB::bind_method(D_METHOD("raycast", "from", "to", "radius", "layers", "ignore"), &SpatialQuery::raycast,
			DEFVAL(0.0f), DEFVAL(all), DEFVAL(PackedInt64Array()));
	ClassDB::bind_method(D_METHOD("get_pairs", "margin", "layers"), &SpatialQuery::get_pairs, DEFVAL(0.0f), DEFVAL(all));
	ClassDB::bind_method(D_METHOD("get_separation", "handles", "layers", "planar"), &SpatialQuery::get_separation, DEFVAL(all), DEFVAL(true));
}

} // namespace current
