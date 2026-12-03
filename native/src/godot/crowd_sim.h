// Godot binding for current::Crowd: a Node2D that simulates and renders a crowd.
#pragma once

#include "../core/crowd.h"

#include <godot_cpp/classes/array_mesh.hpp>
#include <godot_cpp/classes/node2d.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>

namespace current {

class CrowdSim : public godot::Node2D {
	GDCLASS(CrowdSim, godot::Node2D)

public:
	CrowdSim();
	~CrowdSim() override;

	// --- setup ---
	void configure(int width, int height, float tile, int64_t seed);
	void set_terrain(const godot::PackedByteArray &blocked);
	void set_walls(const godot::PackedInt64Array &handles);
	void set_goal(const godot::PackedInt32Array &cells, const godot::Rect2 &rect);
	void rebuild_field();
	void set_shelters(const godot::PackedInt32Array &cells);
	void rebuild_field_later(int delay_steps);
	bool is_field_pending() const { return crowd_.fields_pending(); }
	godot::PackedInt32Array get_shelter_field() const;
	godot::PackedInt32Array get_field() const;
	int add_kind(const godot::Dictionary &def);

	// --- per frame ---
	void set_targets(const godot::PackedInt64Array &handles, const godot::PackedByteArray &kinds,
			const godot::PackedFloat32Array &rects, const godot::PackedFloat32Array &radii);
	void set_push_zones(const godot::PackedFloat32Array &xyr);
	int advance(double delta);
	godot::Dictionary take_attacks();
	godot::Dictionary take_deaths();
	godot::Dictionary take_saved();
	int get_agent_kind(int64_t id) const;
	void set_queries_include_civilians(bool on) { crowd_.set_queries_include_civilians(on); }
	bool get_queries_include_civilians() const { return crowd_.queries_include_civilians(); }

	// --- agents ---
	int64_t spawn(int kind, const godot::Vector2 &pos, float hp, float damage, float rate, bool frenzied);
	void clear();
	int count() const;
	bool is_alive(int64_t id) const;
	godot::Vector2 get_agent_position(int64_t id) const;
	float get_agent_radius(int64_t id) const;
	int64_t nearest(const godot::Vector2 &p, float r);
	godot::PackedInt64Array query_radius(const godot::Vector2 &p, float r);
	godot::Dictionary query_segment(const godot::Vector2 &a, const godot::Vector2 &b, float extra, int max_hits);
	godot::PackedVector2Array get_positions() const;

	// --- effects ---
	void damage(int64_t id, float amount);
	int damage_radius(const godot::Vector2 &p, float r, float amount);
	void push_radius(const godot::Vector2 &p, float r, float dist);
	void slow_radius(const godot::Vector2 &p, float r, float seconds);

	// --- properties ---
	void set_frozen(bool f);
	bool is_frozen() const { return frozen_; }
	void set_recycle_rect(const godot::Rect2 &r);
	godot::Rect2 get_recycle_rect() const { return recycle_rect_; }
	float get_sim_ms() const { return sim_ms_; }
	float get_render_ms() const { return render_ms_; }
	void set_max_steps(int n);
	int get_max_steps() const { return crowd_.max_steps(); }
	double get_dropped_seconds() const { return crowd_.dropped_seconds(); }
	int64_t get_checksum() const { return int64_t(crowd_.checksum()); }

	void update_render();
	void set_threaded(bool on);
	bool is_threaded() const { return threaded_; }
	void add_to_canvas_item(const godot::RID &canvas_item);
	void set_self_draw(bool on);
	bool get_self_draw() const { return self_draw_; }

protected:
	static void _bind_methods();
	void _notification(int what);

private:
	struct Layer {
		godot::RID multimesh;
		int capacity = 0;
		godot::PackedFloat32Array buffer;
	};
	void ensure_layer(Layer &layer, const godot::RID &mesh, int needed);
	void free_layer(Layer &layer);
	void ensure_meshes();

	Crowd crowd_;
	std::vector<godot::Color> body_color_, outline_color_;
	std::vector<float> bar_min_hp_;
	godot::Ref<godot::ArrayMesh> body_mesh_, quad_mesh_;
	Layer outline_, body_, bars_;
	bool frozen_ = false;
	bool self_draw_ = true;
	bool threaded_ = false;
	godot::Rect2 recycle_rect_;
	float sim_ms_ = 0.0f, render_ms_ = 0.0f;
	std::vector<uint32_t> ids_scratch_;
	std::vector<SegmentHit> hits_scratch_;
};

} // namespace current
