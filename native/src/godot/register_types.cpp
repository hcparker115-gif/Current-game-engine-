#include "crowd_sim.h"
#include "deterministic_math.h"
#include "flow_field.h"
#include "golden_trace.h"
#include "projectile_sim.h"
#include "spatial_query.h"

#include <gdextension_interface.h>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

static void initialize_current_native(ModuleInitializationLevel level) {
	if (level != MODULE_INITIALIZATION_LEVEL_SCENE) return;
	GDREGISTER_CLASS(current::CrowdSim);
	GDREGISTER_CLASS(current::DeterministicMath);
	GDREGISTER_CLASS(current::GoldenTrace);
	GDREGISTER_CLASS(current::FlowField);
	GDREGISTER_CLASS(current::SpatialQuery);
	GDREGISTER_CLASS(current::ProjectileSim);
}

static void uninitialize_current_native(ModuleInitializationLevel level) {
	(void)level;
}

extern "C" {
GDExtensionBool GDE_EXPORT current_native_library_init(GDExtensionInterfaceGetProcAddress get_proc_address,
		const GDExtensionClassLibraryPtr library, GDExtensionInitialization *init) {
	GDExtensionBinding::InitObject init_obj(get_proc_address, library, init);
	init_obj.register_initializer(initialize_current_native);
	init_obj.register_terminator(uninitialize_current_native);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init_obj.init();
}
}
