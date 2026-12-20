#include "godot_local_notification_module.h"
#include "godot_local_notification.h"

#include "core/config/engine.h"
#include "core/object/class_db.h"

GodotLocalNotification *godot_local_notification = nullptr;

void initialize_godot_local_notification_module() {
    godot_local_notification = memnew(GodotLocalNotification);
    Engine::get_singleton()->add_singleton(Engine::Singleton("GodotLocalNotification", godot_local_notification));
}

void uninitialize_godot_local_notification_module() {
    if (godot_local_notification) {
        memdelete(godot_local_notification);
        godot_local_notification = nullptr;
    }
}
