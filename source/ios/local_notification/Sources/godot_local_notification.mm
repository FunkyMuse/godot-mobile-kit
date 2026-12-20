#import "godot_local_notification.h"

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>

GodotLocalNotification *GodotLocalNotification::instance = nullptr;

// Every request this kit adds carries this prefix, so cancel_all() never touches
// notifications some other part of the app scheduled.
static NSString *const kIdentifierPrefix = @"godot_kit_notification_";

// Mirrored in the addon's local_notification.gd (Status enum) — keep them equal.
static const int STATUS_UNKNOWN = 0; // never decided: request_permission can still ask
static const int STATUS_GRANTED = 1;
static const int STATUS_DENIED = 2; // only the Settings app can turn it back on

// cancel_all() has to ask the center what is pending before it can remove it, and the answer comes
// back later. A schedule() made in between reuses an identifier from that answer, so removing the
// answer as-is deleted the request just added. Each identifier remembers the cancel_all()
// generation it was scheduled in; a cancel_all() only removes those scheduled before it began.
// Main thread only (schedule() is called from it, and the callbacks hop back to it).
static NSUInteger _cancel_generation = 0;
static NSMutableDictionary<NSString *, NSNumber *> *_scheduled_generation = nil;

static NSArray<NSString *> *_scheduled_before(NSArray<NSString *> *p_ids, NSUInteger p_generation) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSString *ident in p_ids) {
        NSNumber *at = _scheduled_generation[ident];
        if (at == nil || at.unsignedIntegerValue < p_generation) {
            [out addObject:ident];
        }
    }
    return out;
}

static NSString *_identifier(int p_id) {
    return [NSString stringWithFormat:@"%@%d", kIdentifierPrefix, p_id];
}

static NSString *_ns(const String &p_string) {
    return [NSString stringWithUTF8String:p_string.utf8().get_data()];
}

// UserNotifications calls back on a background queue; signals must reach Godot on the
// main thread, and only while the singleton is still alive (the callback can land after
// shutdown has deleted it).
static void _emit_on_main(void (^p_block)(GodotLocalNotification *)) {
    dispatch_async(dispatch_get_main_queue(), ^{
        GodotLocalNotification *plugin = GodotLocalNotification::get_singleton();
        if (plugin != nullptr) {
            p_block(plugin);
        }
    });
}

static int _status_from(UNAuthorizationStatus p_status) {
    switch (p_status) {
        case UNAuthorizationStatusNotDetermined:
            return STATUS_UNKNOWN;
        case UNAuthorizationStatusDenied:
            return STATUS_DENIED;
        default:
            // Authorized, provisional (quiet delivery) and ephemeral can all deliver.
            return STATUS_GRANTED;
    }
}

GodotLocalNotification *GodotLocalNotification::get_singleton() {
    return instance;
}

GodotLocalNotification::GodotLocalNotification() {
    if (instance != nullptr) {
        ERR_FAIL_MSG("Instance already exists");
    }
    instance = this;
}

GodotLocalNotification::~GodotLocalNotification() {
    if (instance == this) {
        instance = nullptr;
    }
}

void GodotLocalNotification::_bind_methods() {
    ADD_SIGNAL(MethodInfo("permission_result", PropertyInfo(Variant::BOOL, "granted")));
    ADD_SIGNAL(MethodInfo("permission_status", PropertyInfo(Variant::INT, "status")));

    ClassDB::bind_method(D_METHOD("configure_channel", "name", "description"), &GodotLocalNotification::configure_channel);
    ClassDB::bind_method(D_METHOD("check_permission"), &GodotLocalNotification::check_permission);
    ClassDB::bind_method(D_METHOD("request_permission"), &GodotLocalNotification::request_permission);
    ClassDB::bind_method(D_METHOD("schedule", "id", "title", "body", "delay_seconds"), &GodotLocalNotification::schedule);
    ClassDB::bind_method(D_METHOD("schedule_at_local", "id", "title", "body", "year", "month", "day", "hour", "minute"),
            &GodotLocalNotification::schedule_at_local);
    ClassDB::bind_method(D_METHOD("cancel", "id"), &GodotLocalNotification::cancel);
    ClassDB::bind_method(D_METHOD("cancel_all"), &GodotLocalNotification::cancel_all);
    ClassDB::bind_method(D_METHOD("open_settings"), &GodotLocalNotification::open_settings);
}

void GodotLocalNotification::configure_channel(const String &p_name, const String &p_description) {
    // Android only — kept so both platforms expose the same API.
}

void GodotLocalNotification::check_permission() {
    [[UNUserNotificationCenter currentNotificationCenter]
            getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
                int status = _status_from(settings.authorizationStatus);
                _emit_on_main(^(GodotLocalNotification *plugin) {
                    plugin->emit_signal("permission_status", status);
                });
            }];
}

void GodotLocalNotification::request_permission() {
    // iOS shows its prompt once per install; after that this returns the stored answer
    // straight away, which is exactly what the caller needs to hear.
    UNAuthorizationOptions options = UNAuthorizationOptionAlert | UNAuthorizationOptionSound;
    [[UNUserNotificationCenter currentNotificationCenter]
            requestAuthorizationWithOptions:options
                          completionHandler:^(BOOL granted, NSError *error) {
                              if (error != nil) {
                                  NSLog(@"[GodotLocalNotification] permission request failed: %@", error);
                              }
                              bool result = granted;
                              _emit_on_main(^(GodotLocalNotification *plugin) {
                                  plugin->emit_signal("permission_result", result);
                              });
                          }];
}

// Shared by both schedule calls: the content, the cancel_all() bookkeeping, and the add.
static void _add_request(int p_id, const String &p_title, const String &p_body, UNNotificationTrigger *p_trigger) {
    UNMutableNotificationContent *content = [[UNMutableNotificationContent alloc] init];
    content.title = _ns(p_title);
    content.body = _ns(p_body);
    content.sound = [UNNotificationSound defaultSound];

    // Adding a request under an identifier already pending replaces it.
    NSString *ident = _identifier(p_id);
    if (_scheduled_generation == nil) {
        _scheduled_generation = [NSMutableDictionary dictionary];
    }
    _scheduled_generation[ident] = @(_cancel_generation);
    UNNotificationRequest *request =
            [UNNotificationRequest requestWithIdentifier:ident content:content trigger:p_trigger];
    [[UNUserNotificationCenter currentNotificationCenter]
            addNotificationRequest:request
             withCompletionHandler:^(NSError *error) {
                 if (error != nil) {
                     NSLog(@"[GodotLocalNotification] schedule %d failed: %@", p_id, error);
                 }
             }];
}

void GodotLocalNotification::schedule(int p_id, const String &p_title, const String &p_body, int p_delay_seconds) {
    // A time-interval trigger must be at least one second, or adding it throws.
    NSTimeInterval interval = MAX(1, p_delay_seconds);
    _add_request(p_id, p_title, p_body,
            [UNTimeIntervalNotificationTrigger triggerWithTimeInterval:interval repeats:NO]);
}

void GodotLocalNotification::schedule_at_local(int p_id, const String &p_title, const String &p_body,
        int p_year, int p_month, int p_day, int p_hour, int p_minute) {
    // A wall-clock time in the phone's own calendar and time zone, so a daylight-saving change
    // between now and then still lands it at that hour (a seconds delay would drift by one).
    NSDateComponents *when = [[NSDateComponents alloc] init];
    when.year = p_year;
    when.month = p_month;
    when.day = p_day;
    when.hour = p_hour;
    when.minute = p_minute;
    when.second = 0;
    NSDate *at = [[NSCalendar currentCalendar] dateFromComponents:when];
    if (at == nil || [at timeIntervalSinceNow] <= 0) {
        return;   // already past: a calendar trigger for it would never fire
    }
    _add_request(p_id, p_title, p_body,
            [UNCalendarNotificationTrigger triggerWithDateMatchingComponents:when repeats:NO]);
}

void GodotLocalNotification::cancel(int p_id) {
    UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
    NSArray<NSString *> *ids = @[ _identifier(p_id) ];
    [center removePendingNotificationRequestsWithIdentifiers:ids];
    [center removeDeliveredNotificationsWithIdentifiers:ids];
}

void GodotLocalNotification::cancel_all() {
    UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
    NSUInteger generation = ++_cancel_generation;
    [center getPendingNotificationRequestsWithCompletionHandler:^(NSArray<UNNotificationRequest *> *requests) {
        NSMutableArray<NSString *> *ids = [NSMutableArray array];
        for (UNNotificationRequest *request in requests) {
            if ([request.identifier hasPrefix:kIdentifierPrefix]) {
                [ids addObject:request.identifier];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            NSArray<NSString *> *stale = _scheduled_before(ids, generation);
            if (stale.count > 0) {
                [center removePendingNotificationRequestsWithIdentifiers:stale];
            }
        });
    }];
    [center getDeliveredNotificationsWithCompletionHandler:^(NSArray<UNNotification *> *notifications) {
        NSMutableArray<NSString *> *ids = [NSMutableArray array];
        for (UNNotification *notification in notifications) {
            if ([notification.request.identifier hasPrefix:kIdentifierPrefix]) {
                [ids addObject:notification.request.identifier];
            }
        }
        if (ids.count > 0) {
            [center removeDeliveredNotificationsWithIdentifiers:ids];
        }
    }];
}

void GodotLocalNotification::open_settings() {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *target = UIApplicationOpenSettingsURLString;
        if (@available(iOS 16.0, *)) {
            // Lands on the notification page itself rather than the app's settings root.
            target = UIApplicationOpenNotificationSettingsURLString;
        }
        NSURL *url = [NSURL URLWithString:target];
        if (url != nil) {
            [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        }
    });
}
