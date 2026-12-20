#import "godot_firebase.h"

#import <Foundation/Foundation.h>
#import <FirebaseCore/FirebaseCore.h>
#import <FirebaseAnalytics/FirebaseAnalytics.h>
#import <FirebaseCrashlytics/FirebaseCrashlytics.h>

GodotFirebase *GodotFirebase::instance = nullptr;

// Firebase's own limits: longer values are cut, not rejected.
static const int PARAM_VALUE_MAX = 100;
static const int USER_PROPERTY_MAX = 36;

// IAB TCF v2: what a consent platform (e.g. Google's UMP form) stores on the device.
static NSString *const TCF_GDPR_APPLIES = @"IABTCF_gdprApplies";
static NSString *const TCF_PURPOSE_CONSENTS = @"IABTCF_PurposeConsents";

static NSString *_ns(const String &p_string) {
    return [NSString stringWithUTF8String:p_string.utf8().get_data()];
}

static NSString *_cut(NSString *p_value, NSUInteger p_max) {
    return p_value.length > p_max ? [p_value substringToIndex:p_max] : p_value;
}

// "player.gd:42 in _die" → a frame Crashlytics can group on.
static FIRStackFrame *_frame(const String &p_frame) {
    NSString *frame = _ns(p_frame);
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"^(.*?):(\\d+) in (.*)$" options:0 error:nil];
    NSTextCheckingResult *m = [re firstMatchInString:frame options:0 range:NSMakeRange(0, frame.length)];
    if (m == nil) {
        return [FIRStackFrame stackFrameWithSymbol:frame file:@"GDScript" line:0];
    }
    return [FIRStackFrame stackFrameWithSymbol:[frame substringWithRange:[m rangeAtIndex:3]]
                                          file:[frame substringWithRange:[m rangeAtIndex:1]]
                                          line:[[frame substringWithRange:[m rangeAtIndex:2]] integerValue]];
}

void GodotFirebase::_bind_methods() {
    ClassDB::bind_method(D_METHOD("is_configured"), &GodotFirebase::is_configured);
    ClassDB::bind_method(D_METHOD("set_analytics_enabled", "enabled"), &GodotFirebase::set_analytics_enabled);
    ClassDB::bind_method(D_METHOD("set_crash_reporting_enabled", "enabled"), &GodotFirebase::set_crash_reporting_enabled);
    ClassDB::bind_method(D_METHOD("get_tcf_purpose_consent", "purpose"), &GodotFirebase::get_tcf_purpose_consent);
    ClassDB::bind_method(D_METHOD("log_event", "name", "params"), &GodotFirebase::log_event);
    ClassDB::bind_method(D_METHOD("set_user_property", "name", "value"), &GodotFirebase::set_user_property);
    ClassDB::bind_method(D_METHOD("record_error", "where", "message", "stack"), &GodotFirebase::record_error);
    ClassDB::bind_method(D_METHOD("log", "message"), &GodotFirebase::log);
    ClassDB::bind_method(D_METHOD("set_custom_key", "key", "value"), &GodotFirebase::set_custom_key);
}

GodotFirebase *GodotFirebase::get_singleton() {
    return instance;
}

bool GodotFirebase::is_configured() const {
    return configured;
}

void GodotFirebase::set_analytics_enabled(bool p_enabled) {
    if (!configured) {
        return;
    }
    // Off also resets this install's Analytics id and data, so turning it back on starts a
    // stranger. The SDK remembers the setting across launches.
    [FIRAnalytics setAnalyticsCollectionEnabled:p_enabled];
    [FIRAnalytics setConsent:@{ FIRConsentTypeAnalyticsStorage : p_enabled ? FIRConsentStatusGranted : FIRConsentStatusDenied }];
    if (!p_enabled) {
        [FIRAnalytics resetAnalyticsData];
    }
}

void GodotFirebase::set_crash_reporting_enabled(bool p_enabled) {
    if (!configured) {
        return;
    }
    // Crashlytics takes the change only at the next launch, so the bridge also stops the game's
    // own reports at once. On sends what was kept while it was off; off drops it.
    crash_reporting = p_enabled;
    [[FIRCrashlytics crashlytics] setCrashlyticsCollectionEnabled:p_enabled];
    if (p_enabled) {
        [[FIRCrashlytics crashlytics] sendUnsentReports];
    } else {
        [[FIRCrashlytics crashlytics] deleteUnsentReports];
    }
}

int GodotFirebase::get_tcf_purpose_consent(int p_purpose) const {
    // 1 granted, 0 refused, -1 when the device holds no GDPR answer (GDPR does not apply, or no
    // consent form has run).
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    id applies = [defaults objectForKey:TCF_GDPR_APPLIES];
    if (![applies respondsToSelector:@selector(integerValue)] || [applies integerValue] != 1) {
        return -1;
    }
    NSString *consents = [defaults stringForKey:TCF_PURPOSE_CONSENTS];
    if (consents == nil || p_purpose < 1 || (NSUInteger)p_purpose > consents.length) {
        return 0;
    }
    return [consents characterAtIndex:p_purpose - 1] == '1' ? 1 : 0;
}

void GodotFirebase::log_event(const String &p_name, const Dictionary &p_params) {
    if (!configured) {
        return;
    }
    NSMutableDictionary<NSString *, id> *params = [NSMutableDictionary dictionary];
    Array keys = p_params.keys();
    for (int i = 0; i < keys.size(); i++) {
        NSString *key = _ns(String(keys[i]));
        Variant value = p_params[keys[i]];
        switch (value.get_type()) {
            case Variant::BOOL:
                params[key] = @((bool)value ? 1 : 0);
                break;
            case Variant::INT:
                params[key] = @((long long)(int64_t)value);
                break;
            case Variant::FLOAT:
                params[key] = @((double)value);
                break;
            case Variant::NIL:
                break;
            default:
                params[key] = _cut(_ns(String(value)), PARAM_VALUE_MAX);
                break;
        }
    }
    [FIRAnalytics logEventWithName:_ns(p_name) parameters:params];
}

void GodotFirebase::set_user_property(const String &p_name, const String &p_value) {
    if (!configured) {
        return;
    }
    [FIRAnalytics setUserPropertyString:_cut(_ns(p_value), USER_PROPERTY_MAX) forName:_ns(p_name)];
}

void GodotFirebase::record_error(const String &p_where, const String &p_message, const PackedStringArray &p_stack) {
    if (!configured || !crash_reporting) {
        return;
    }
    // A game error as a non-fatal. The script frames become its stack, so the console groups the
    // same error from every player into one issue.
    NSString *reason = [NSString stringWithFormat:@"%@ (%@)", _ns(p_message), _ns(p_where)];
    FIRExceptionModel *model = [FIRExceptionModel exceptionModelWithName:@"GodotScriptError" reason:reason];
    NSMutableArray<FIRStackFrame *> *frames = [NSMutableArray array];
    for (int i = 0; i < p_stack.size(); i++) {
        [frames addObject:_frame(p_stack[i])];
    }
    if (frames.count == 0) {
        [frames addObject:_frame(p_where)];
    }
    model.stackTrace = frames;
    [[FIRCrashlytics crashlytics] recordExceptionModel:model];
}

void GodotFirebase::log(const String &p_message) {
    if (!configured || !crash_reporting) {
        return;
    }
    [[FIRCrashlytics crashlytics] log:_ns(p_message)];
}

void GodotFirebase::set_custom_key(const String &p_key, const String &p_value) {
    if (!configured || !crash_reporting) {
        return;
    }
    [[FIRCrashlytics crashlytics] setCustomValue:_ns(p_value) forKey:_ns(p_key)];
}

GodotFirebase::GodotFirebase() {
    ERR_FAIL_COND(instance != nullptr);
    instance = this;
    // Configure as early as the engine lets a plugin run, so Crashlytics is watching before the
    // game's own code starts. [FIRApp configure] throws without GoogleService-Info.plist in the
    // bundle; a missing file disables the plugin instead of crashing the game at launch.
    if ([[NSBundle mainBundle] pathForResource:@"GoogleService-Info" ofType:@"plist"] == nil) {
        NSLog(@"[GodotFirebase] GoogleService-Info.plist is not in the app bundle; Firebase stays off");
        return;
    }
    // A malformed plist (no GOOGLE_APP_ID, say) makes configure throw: also off, not a crash.
    @try {
        if ([FIRApp defaultApp] == nil) {
            [FIRApp configure];
        }
    } @catch (NSException *e) {
        NSLog(@"[GodotFirebase] Firebase could not start (%@); it stays off", e.reason);
        return;
    }
    configured = true;
    // Both services ship off (the .gdip's plist keys) until the game turns one on. Off at launch:
    // whatever Crashlytics kept while off (an opted-out session's leftovers) is dropped, never sent.
    crash_reporting = [[FIRCrashlytics crashlytics] isCrashlyticsCollectionEnabled];
    if (!crash_reporting) {
        [[FIRCrashlytics crashlytics] deleteUnsentReports];
    }
}

GodotFirebase::~GodotFirebase() {
    if (instance == this) {
        instance = nullptr;
    }
}
