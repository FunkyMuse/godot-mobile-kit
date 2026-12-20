#ifndef GODOT_FIREBASE_H
#define GODOT_FIREBASE_H

#include "core/object/class_db.h"
#include "core/variant/variant.h"

// Firebase Analytics + Crashlytics. Mirrors the Android plugin's surface so the GDScript
// facade is uniform.
class GodotFirebase : public Object {
    GDCLASS(GodotFirebase, Object);

    static GodotFirebase *instance;
    bool configured = false; // false when GoogleService-Info.plist is missing: every call no-ops
    bool crash_reporting = false; // the current answer; Crashlytics itself applies a change at the next launch

protected:
    static void _bind_methods();

public:
    static GodotFirebase *get_singleton();

    bool is_configured() const;
    void set_analytics_enabled(bool p_enabled);
    void set_crash_reporting_enabled(bool p_enabled);
    int get_tcf_purpose_consent(int p_purpose) const;
    void log_event(const String &p_name, const Dictionary &p_params);
    void set_user_property(const String &p_name, const String &p_value);
    void record_error(const String &p_where, const String &p_message, const PackedStringArray &p_stack);
    void log(const String &p_message);
    void set_custom_key(const String &p_key, const String &p_value);

    GodotFirebase();
    ~GodotFirebase();
};

#endif // GODOT_FIREBASE_H
