#import "godot_app_review.h"

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <StoreKit/StoreKit.h>

GodotAppReview *GodotAppReview::instance = nullptr;

/**
 * The scene StoreKit should anchor the review sheet to.
 *
 * Prefers a foreground-active window scene; falls back to any window scene so a
 * request made a frame before activation still lands instead of being dropped.
 */
static UIWindowScene *_active_window_scene() {
    UIWindowScene *fallback = nil;

    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }

        UIWindowScene *window_scene = (UIWindowScene *)scene;
        if (window_scene.activationState == UISceneActivationStateForegroundActive) {
            return window_scene;
        }

        if (fallback == nil) {
            fallback = window_scene;
        }
    }

    return fallback;
}

GodotAppReview *GodotAppReview::get_singleton() {
    return instance;
}

GodotAppReview::GodotAppReview() {
    if (instance != nullptr) {
        ERR_FAIL_MSG("Instance already exists");
    }
    instance = this;
}

GodotAppReview::~GodotAppReview() {
    if (instance == this) {
        instance = nullptr;
    }
}

void GodotAppReview::_bind_methods() {
    ADD_SIGNAL(MethodInfo("review_flow_completed"));
    ADD_SIGNAL(MethodInfo("review_flow_failed", PropertyInfo(Variant::STRING, "reason")));

    ClassDB::bind_method(D_METHOD("prepare_review"), &GodotAppReview::prepare_review);
    ClassDB::bind_method(D_METHOD("request_review"), &GodotAppReview::request_review);
}

void GodotAppReview::prepare_review() {
    // Nothing to warm up on iOS — kept so both platforms expose the same API.
}

void GodotAppReview::request_review() {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindowScene *scene = _active_window_scene();

        if (scene == nil) {
            emit_signal("review_flow_failed", String("no_active_scene"));
            return;
        }

        // StoreKit's replacement, AppStore.requestReview(in:), is Swift-only and
        // unreachable from Objective-C++. requestReviewInScene: is deprecated as
        // of iOS 18 but still functional; moving off it means adding a Swift
        // target to this static library and bridging via the generated -Swift.h.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        [SKStoreReviewController requestReviewInScene:scene];
#pragma clang diagnostic pop

        // iOS never reports whether the sheet actually appeared (it is rate
        // limited to ~3 prompts per year), so "completed" means "asked the OS".
        emit_signal("review_flow_completed");
    });
}
