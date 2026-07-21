#ifndef GODOT_APP_REVIEW_H
#define GODOT_APP_REVIEW_H

#include "core/object/class_db.h"
#include "core/variant/variant.h"

class GodotAppReview : public Object {
    GDCLASS(GodotAppReview, Object);

protected:
    static void _bind_methods();

public:
    static GodotAppReview *instance;
    static GodotAppReview *get_singleton();

    // Mirrors the Android plugin's surface so the GDScript facade is uniform.
    // prepare_review() is a no-op here: StoreKit has nothing to pre-warm.
    void prepare_review();
    void request_review();

    GodotAppReview();
    ~GodotAppReview();
};

#endif // GODOT_APP_REVIEW_H
