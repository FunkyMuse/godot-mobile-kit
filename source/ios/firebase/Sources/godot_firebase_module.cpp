#include "godot_firebase_module.h"
#include "godot_firebase.h"

#include "core/config/engine.h"
#include "core/object/class_db.h"

GodotFirebase *godot_firebase = nullptr;

void initialize_godot_firebase_module() {
    godot_firebase = memnew(GodotFirebase);
    Engine::get_singleton()->add_singleton(Engine::Singleton("GodotFirebase", godot_firebase));
}

void uninitialize_godot_firebase_module() {
    if (godot_firebase) {
        memdelete(godot_firebase);
        godot_firebase = nullptr;
    }
}
