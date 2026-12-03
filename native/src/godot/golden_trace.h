// Godot binding for golden tests (src/core/golden.h): hash game state from
// GDScript, record checkpoints, save them, and compare a later run against them.
#pragma once

#include "../core/golden.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/variant.hpp>

namespace current {

class GoldenTrace : public godot::RefCounted {
	GDCLASS(GoldenTrace, godot::RefCounted)

public:
	godot::Ref<GoldenTrace> put(const godot::Variant &value);
	godot::String checkpoint(int64_t step, const godot::String &label, const godot::String &note);
	int get_checkpoint_count() const { return int(trace_.entries.size()); }
	godot::String get_text() const;
	void clear();
	godot::Error save(const godot::String &path) const;
	godot::Dictionary compare_text(const godot::String &golden_text) const;
	godot::Dictionary compare_file(const godot::String &path) const;
	static godot::String hash(const godot::Variant &value);

protected:
	static void _bind_methods();

private:
	static void hash_into(golden::Hash &h, const godot::Variant &v, int depth);
	golden::Trace trace_;
	golden::Hash running_;
};

} // namespace current
