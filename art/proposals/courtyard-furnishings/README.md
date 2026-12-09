# Ashen Court courtyard furnishings

Three proposed props for REQUEST-002, built in Blender. The packed studio file contains editable mesh components in three named collections. The GLBs have floor-centred origins, metre units and embedded colour textures. Use well.tscn beside well.glb for a closed collision volume across the opening.

![Studio view](studio.jpg)

The limestone well has staggered courses, an oak windlass and a bucket hanging below the coping. Place it away from spawn and gate routes. The brazier has an open forged basket and cold coals. The freestanding wool standard carries the warden’s eight-spoke emblem in raised braid. Its folds are static.

Regenerate with Blender in background mode using build_blender.py (GPL-3.0-or-later, because it imports bpy; kept apart from the MIT tools). The manifest records export hashes, material counts and LOD0 triangle counts. All three fit the proposed High geometry cap. Material consolidation, Medium LODs and in-engine GPU review remain open.
