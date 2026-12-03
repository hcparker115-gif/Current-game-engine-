#include "golden_trace.h"

#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/packed_vector4_array.hpp>

using namespace godot;

namespace current {

namespace {
std::string utf8(const String &s) {
	const CharString c = s.utf8();
	return std::string(c.get_data(), size_t(c.length()));
}
constexpr int MAX_DEPTH = 64;
}  // namespace

// Every value is prefixed with its type, so 1 (int) and 1.0 (float) hash differently.
void GoldenTrace::hash_into(golden::Hash &h, const Variant &v, int depth) {
	ERR_FAIL_COND_MSG(depth > MAX_DEPTH, "GoldenTrace: values nested deeper than 64 levels (a cycle?)");
	const Variant::Type t = v.get_type();
	h.i64(int64_t(t));
	switch (t) {
		case Variant::NIL: break;
		case Variant::BOOL: h.i64(bool(v) ? 1 : 0); break;
		case Variant::INT: h.i64(int64_t(v)); break;
		case Variant::FLOAT: h.f64(double(v)); break;
		case Variant::STRING: case Variant::STRING_NAME: case Variant::NODE_PATH: h.str(utf8(String(v))); break;
		case Variant::VECTOR2: { const Vector2 a = v; h.f64(a.x).f64(a.y); } break;
		case Variant::VECTOR2I: { const Vector2i a = v; h.i64(a.x).i64(a.y); } break;
		case Variant::VECTOR3: { const Vector3 a = v; h.f64(a.x).f64(a.y).f64(a.z); } break;
		case Variant::VECTOR3I: { const Vector3i a = v; h.i64(a.x).i64(a.y).i64(a.z); } break;
		case Variant::VECTOR4: { const Vector4 a = v; h.f64(a.x).f64(a.y).f64(a.z).f64(a.w); } break;
		case Variant::VECTOR4I: { const Vector4i a = v; h.i64(a.x).i64(a.y).i64(a.z).i64(a.w); } break;
		case Variant::RECT2: { const Rect2 a = v; h.f64(a.position.x).f64(a.position.y).f64(a.size.x).f64(a.size.y); } break;
		case Variant::RECT2I: { const Rect2i a = v; h.i64(a.position.x).i64(a.position.y).i64(a.size.x).i64(a.size.y); } break;
		case Variant::COLOR: { const Color a = v; h.f64(a.r).f64(a.g).f64(a.b).f64(a.a); } break;
		case Variant::QUATERNION: { const Quaternion a = v; h.f64(a.x).f64(a.y).f64(a.z).f64(a.w); } break;
		case Variant::PLANE: { const Plane a = v; h.f64(a.normal.x).f64(a.normal.y).f64(a.normal.z).f64(a.d); } break;
		case Variant::AABB: { const AABB a = v; h.f64(a.position.x).f64(a.position.y).f64(a.position.z).f64(a.size.x).f64(a.size.y).f64(a.size.z); } break;
		case Variant::TRANSFORM2D: { const Transform2D a = v; for (int i = 0; i < 3; i++) h.f64(a.columns[i].x).f64(a.columns[i].y); } break;
		case Variant::BASIS: { const Basis a = v; for (int i = 0; i < 3; i++) h.f64(a.rows[i].x).f64(a.rows[i].y).f64(a.rows[i].z); } break;
		case Variant::TRANSFORM3D: {
			const Transform3D a = v;
			for (int i = 0; i < 3; i++) h.f64(a.basis.rows[i].x).f64(a.basis.rows[i].y).f64(a.basis.rows[i].z);
			h.f64(a.origin.x).f64(a.origin.y).f64(a.origin.z);
		} break;
		case Variant::PROJECTION: { const Projection a = v; for (int i = 0; i < 4; i++) h.f64(a.columns[i].x).f64(a.columns[i].y).f64(a.columns[i].z).f64(a.columns[i].w); } break;
		case Variant::ARRAY: {
			const Array a = v;
			h.i64(a.size());
			for (int64_t i = 0; i < a.size(); i++) hash_into(h, a[i], depth + 1);
		} break;
		case Variant::DICTIONARY: {  // in insertion order, which GDScript dictionaries keep
			const Dictionary d = v;
			const Array keys = d.keys();
			h.i64(keys.size());
			for (int64_t i = 0; i < keys.size(); i++) {
				hash_into(h, keys[i], depth + 1);
				hash_into(h, d[keys[i]], depth + 1);
			}
		} break;
		case Variant::PACKED_BYTE_ARRAY: { const PackedByteArray a = v; h.i64(a.size()).bytes(a.ptr(), size_t(a.size())); } break;
		case Variant::PACKED_INT32_ARRAY: { const PackedInt32Array a = v; h.i64(a.size()); for (int64_t i = 0; i < a.size(); i++) h.i64(a[i]); } break;
		case Variant::PACKED_INT64_ARRAY: { const PackedInt64Array a = v; h.i64(a.size()); for (int64_t i = 0; i < a.size(); i++) h.i64(a[i]); } break;
		case Variant::PACKED_FLOAT32_ARRAY: { const PackedFloat32Array a = v; h.i64(a.size()); for (int64_t i = 0; i < a.size(); i++) h.f32(a[i]); } break;
		case Variant::PACKED_FLOAT64_ARRAY: { const PackedFloat64Array a = v; h.i64(a.size()); for (int64_t i = 0; i < a.size(); i++) h.f64(a[i]); } break;
		case Variant::PACKED_STRING_ARRAY: { const PackedStringArray a = v; h.i64(a.size()); for (int64_t i = 0; i < a.size(); i++) h.str(utf8(a[i])); } break;
		case Variant::PACKED_VECTOR2_ARRAY: { const PackedVector2Array a = v; h.i64(a.size()); for (int64_t i = 0; i < a.size(); i++) h.f64(a[i].x).f64(a[i].y); } break;
		case Variant::PACKED_VECTOR3_ARRAY: { const PackedVector3Array a = v; h.i64(a.size()); for (int64_t i = 0; i < a.size(); i++) h.f64(a[i].x).f64(a[i].y).f64(a[i].z); } break;
		case Variant::PACKED_VECTOR4_ARRAY: { const PackedVector4Array a = v; h.i64(a.size()); for (int64_t i = 0; i < a.size(); i++) h.f64(a[i].x).f64(a[i].y).f64(a[i].z).f64(a[i].w); } break;
		case Variant::PACKED_COLOR_ARRAY: { const PackedColorArray a = v; h.i64(a.size()); for (int64_t i = 0; i < a.size(); i++) h.f64(a[i].r).f64(a[i].g).f64(a[i].b).f64(a[i].a); } break;
		default:
			ERR_FAIL_MSG(vformat("GoldenTrace: a %s can't be hashed: object ids and resource ids differ between runs. Hash the values you care about instead.",
					Variant::get_type_name(t)));
	}
}

Ref<GoldenTrace> GoldenTrace::put(const Variant &value) {
	hash_into(running_, value, 0);
	return Ref<GoldenTrace>(this);
}

String GoldenTrace::checkpoint(int64_t step, const String &label, const String &note) {
	ERR_FAIL_COND_V_MSG(label.is_empty(), String(), "GoldenTrace.checkpoint: label must not be empty");
	const uint64_t h = running_.value();
	trace_.checkpoint(step, utf8(label), h, utf8(note));
	running_ = golden::Hash();
	return String(golden::hex(h).c_str());
}

String GoldenTrace::get_text() const { return String::utf8(trace_.text().c_str()); }

void GoldenTrace::clear() {
	trace_.entries.clear();
	running_ = golden::Hash();
}

Error GoldenTrace::save(const String &path) const {
	Ref<FileAccess> f = FileAccess::open(path, FileAccess::WRITE);
	ERR_FAIL_COND_V_MSG(f.is_null(), FileAccess::get_open_error(), vformat("GoldenTrace.save: cannot write %s", path));
	f->store_string(get_text());
	return OK;
}

Dictionary GoldenTrace::compare_text(const String &golden_text) const {
	Dictionary r;
	golden::Trace want;
	std::string err;
	if (!golden::Trace::parse(utf8(golden_text), want, &err)) {
		r["ok"] = false;
		r["matched"] = 0;
		r["expected"] = 0;
		r["got"] = get_checkpoint_count();
		r["message"] = String::utf8(("golden trace is malformed: " + err).c_str());
		return r;
	}
	const golden::Diff d = golden::compare(want, trace_);
	r["ok"] = d.ok;
	r["matched"] = int64_t(d.matched);
	r["expected"] = int64_t(d.expected);
	r["got"] = int64_t(d.got);
	r["message"] = String::utf8(d.message.c_str());
	return r;
}

Dictionary GoldenTrace::compare_file(const String &path) const {
	if (!FileAccess::file_exists(path)) {
		Dictionary r;
		r["ok"] = false;
		r["matched"] = 0;
		r["expected"] = 0;
		r["got"] = get_checkpoint_count();
		r["message"] = vformat("no golden file at %s: record one with save()", path);
		return r;
	}
	return compare_text(FileAccess::get_file_as_string(path));
}

String GoldenTrace::hash(const Variant &value) {
	golden::Hash h;
	hash_into(h, value, 0);
	return String(golden::hex(h.value()).c_str());
}

void GoldenTrace::_bind_methods() {
	ClassDB::bind_method(D_METHOD("put", "value"), &GoldenTrace::put);
	ClassDB::bind_method(D_METHOD("checkpoint", "step", "label", "note"), &GoldenTrace::checkpoint, DEFVAL(String()));
	ClassDB::bind_method(D_METHOD("get_checkpoint_count"), &GoldenTrace::get_checkpoint_count);
	ClassDB::bind_method(D_METHOD("get_text"), &GoldenTrace::get_text);
	ClassDB::bind_method(D_METHOD("clear"), &GoldenTrace::clear);
	ClassDB::bind_method(D_METHOD("save", "path"), &GoldenTrace::save);
	ClassDB::bind_method(D_METHOD("compare_text", "golden_text"), &GoldenTrace::compare_text);
	ClassDB::bind_method(D_METHOD("compare_file", "path"), &GoldenTrace::compare_file);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("hash", "value"), &GoldenTrace::hash);
}

} // namespace current
