#import "godot_share.h"

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

GodotShare *GodotShare::instance = nullptr;

/// The shared text, plus a subject for the apps that use one (Mail's subject line).
/// A plain NSString item cannot carry a subject: UIActivityItemSource can.
@interface GodotShareItem : NSObject <UIActivityItemSource>
@property(nonatomic, copy) NSString *text;
@property(nonatomic, copy) NSString *subject;
@end

@implementation GodotShareItem
- (id)activityViewControllerPlaceholderItem:(UIActivityViewController *)controller {
    return self.text;
}

- (id)activityViewController:(UIActivityViewController *)controller itemForActivityType:(UIActivityType)type {
    return self.text;
}

- (NSString *)activityViewController:(UIActivityViewController *)controller subjectForActivityType:(UIActivityType)type {
    return self.subject;
}
@end

/// Keeps an iPad share popover centred on the game view when the device rotates (the game
/// turns with it). A popover holds its delegate weakly, so one instance lives for the app.
@interface GodotSharePopoverAnchor : NSObject <UIPopoverPresentationControllerDelegate>
@end

@implementation GodotSharePopoverAnchor
- (void)popoverPresentationController:(UIPopoverPresentationController *)popover
          willRepositionPopoverToRect:(inout CGRect *)rect
                               inView:(inout UIView *__autoreleasing _Nonnull *_Nonnull)view {
    *rect = CGRectMake(CGRectGetMidX((*view).bounds), CGRectGetMidY((*view).bounds), 0, 0);
}
@end

static GodotSharePopoverAnchor *_popover_anchor() {
    static GodotSharePopoverAnchor *anchor = nil;
    if (anchor == nil) {
        anchor = [[GodotSharePopoverAnchor alloc] init];
    }
    return anchor;
}

/// The view controller to present the sheet from: the key window of the foreground scene
/// (any window scene as a fallback), walked up to whatever it is already presenting, since
/// UIKit refuses a presentation from a controller that is covered by another.
static UIViewController *_top_view_controller() {
    UIWindowScene *fallback = nil;
    UIWindowScene *active = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        UIWindowScene *window_scene = (UIWindowScene *)scene;
        if (window_scene.activationState == UISceneActivationStateForegroundActive) {
            active = window_scene;
            break;
        }
        if (fallback == nil) {
            fallback = window_scene;
        }
    }
    UIWindowScene *scene = active != nil ? active : fallback;
    if (scene == nil) {
        return nil;
    }

    UIWindow *window = nil;
    for (UIWindow *candidate in scene.windows) {
        if (candidate.isKeyWindow) {
            window = candidate;
            break;
        }
    }
    if (window == nil) {
        window = scene.windows.firstObject;
    }

    UIViewController *controller = window.rootViewController;
    while (controller.presentedViewController != nil && !controller.presentedViewController.isBeingDismissed) {
        controller = controller.presentedViewController;
    }
    return controller;
}

GodotShare *GodotShare::get_singleton() {
    return instance;
}

GodotShare::GodotShare() {
    if (instance != nullptr) {
        ERR_FAIL_MSG("Instance already exists");
    }
    instance = this;
}

GodotShare::~GodotShare() {
    if (instance == this) {
        instance = nullptr;
    }
}

void GodotShare::_bind_methods() {
    ADD_SIGNAL(MethodInfo("share_failed", PropertyInfo(Variant::STRING, "reason")));

    ClassDB::bind_method(D_METHOD("share_text", "text", "subject"), &GodotShare::share_text);
    ClassDB::bind_method(D_METHOD("share_image", "path", "text", "subject"), &GodotShare::share_image);
}

/// Presents a share sheet for `items` (main thread only). Returns nil when it is shown, or
/// already showing; otherwise the reason it could not be.
static NSString *_present_sheet(NSArray *items) {
    UIViewController *presenter = _top_view_controller();
    if (presenter == nil) {
        return @"no_view_controller";
    }
    // A sheet is already up, or still sliding in: a second tap must not stack another on it.
    if ([presenter isKindOfClass:[UIActivityViewController class]]) {
        return nil;
    }
    // What was on top is still being dismissed: UIKit would drop this presentation with only a
    // console warning, and the player would see nothing at all. Say so instead.
    if (presenter.presentedViewController != nil || presenter.isBeingDismissed) {
        return @"busy";
    }

    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:items
                                                                        applicationActivities:nil];

    // On iPad the sheet is a popover and UIKit throws if it has no anchor. Anchor it to the
    // middle of the game view with no arrow; on iPhone this controller is nil and skipped.
    UIPopoverPresentationController *popover = sheet.popoverPresentationController;
    if (popover != nil) {
        UIView *view = presenter.view;
        popover.sourceView = view;
        popover.sourceRect = CGRectMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds), 0, 0);
        popover.permittedArrowDirections = 0;
        popover.delegate = _popover_anchor();
    }

    [presenter presentViewController:sheet animated:YES completion:nil];
    return nil;
}

static GodotShareItem *_text_item(NSString *text, NSString *subject) {
    GodotShareItem *item = [[GodotShareItem alloc] init];
    item.text = text;
    item.subject = subject;
    return item;
}

void GodotShare::share_text(String text, String subject) {
    NSString *ns_text = [NSString stringWithUTF8String:text.utf8().get_data()];
    NSString *ns_subject = [NSString stringWithUTF8String:subject.utf8().get_data()];

    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *failure = _present_sheet(@[ _text_item(ns_text, ns_subject) ]);
        if (failure != nil) {
            emit_signal("share_failed", String(failure.UTF8String));
        }
    });
}

void GodotShare::share_image(String path, String text, String subject) {
    NSString *ns_path = [NSString stringWithUTF8String:path.utf8().get_data()];
    NSString *ns_text = [NSString stringWithUTF8String:text.utf8().get_data()];
    NSString *ns_subject = [NSString stringWithUTF8String:subject.utf8().get_data()];

    dispatch_async(dispatch_get_main_queue(), ^{
        UIImage *image = [UIImage imageWithContentsOfFile:ns_path];
        if (image == nil) {
            emit_signal("share_failed", String("no_file"));
            return;
        }
        // The image first: apps that take one item (Instagram, Save Image) take the picture.
        NSMutableArray *items = [NSMutableArray arrayWithObject:image];
        if (ns_text.length > 0) {
            [items addObject:_text_item(ns_text, ns_subject)];
        }
        NSString *failure = _present_sheet(items);
        if (failure != nil) {
            emit_signal("share_failed", String(failure.UTF8String));
        }
    });
}
