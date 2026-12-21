#ifndef GODOT_SHARE_H
#define GODOT_SHARE_H

#include "core/object/class_db.h"
#include "core/variant/variant.h"

class GodotShare : public Object {
    GDCLASS(GodotShare, Object);

protected:
    static void _bind_methods();

public:
    static GodotShare *instance;
    static GodotShare *get_singleton();

    // Mirrors the Android plugin's surface so the GDScript facade is uniform.
    void share_text(String text, String subject);
    void share_image(String path, String text, String subject);

    GodotShare();
    ~GodotShare();
};

#endif // GODOT_SHARE_H
