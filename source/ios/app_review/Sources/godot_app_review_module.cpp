#include "godot_app_review_module.h"
#include "godot_app_review.h"

#include "core/config/engine.h"
#include "core/object/class_db.h"

GodotAppReview *godot_app_review = nullptr;

void initialize_godot_app_review_module() {
    godot_app_review = memnew(GodotAppReview);
    Engine::get_singleton()->add_singleton(Engine::Singleton("GodotAppReview", godot_app_review));
}

void uninitialize_godot_app_review_module() {
    if (godot_app_review) {
        memdelete(godot_app_review);
        godot_app_review = nullptr;
    }
}
