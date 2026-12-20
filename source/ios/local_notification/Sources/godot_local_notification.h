#ifndef GODOT_LOCAL_NOTIFICATION_H
#define GODOT_LOCAL_NOTIFICATION_H

#include "core/object/class_db.h"
#include "core/variant/variant.h"

class GodotLocalNotification : public Object {
    GDCLASS(GodotLocalNotification, Object);

protected:
    static void _bind_methods();

public:
    static GodotLocalNotification *instance;
    static GodotLocalNotification *get_singleton();

    // Mirrors the Android plugin's surface so the GDScript facade is uniform.
    // configure_channel() is a no-op here: iOS has no notification channels.
    void configure_channel(const String &p_name, const String &p_description);
    void check_permission();
    void request_permission();
    void schedule(int p_id, const String &p_title, const String &p_body, int p_delay_seconds);
    void schedule_at_local(int p_id, const String &p_title, const String &p_body,
            int p_year, int p_month, int p_day, int p_hour, int p_minute);
    void cancel(int p_id);
    void cancel_all();
    void open_settings();

    GodotLocalNotification();
    ~GodotLocalNotification();
};

#endif // GODOT_LOCAL_NOTIFICATION_H
