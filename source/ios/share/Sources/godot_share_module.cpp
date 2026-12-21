#include "godot_share_module.h"
#include "godot_share.h"

#include "core/config/engine.h"
#include "core/object/class_db.h"

GodotShare *godot_share = nullptr;

void initialize_godot_share_module() {
    godot_share = memnew(GodotShare);
    Engine::get_singleton()->add_singleton(Engine::Singleton("GodotShare", godot_share));
}

void uninitialize_godot_share_module() {
    if (godot_share) {
        memdelete(godot_share);
        godot_share = nullptr;
    }
}
