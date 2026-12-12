#import <UIKit/UIKit.h>
#import <version.h>
#import <objc/runtime.h>

@interface UITextSelectionView : UIView
@end

#if __IPHONE_OS_VERSION_MAX_ALLOWED < 170000
@interface UITextSelectionDisplayInteraction : NSObject
@property (nonatomic, strong) UIView *cursorView;
@end
#endif

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability-new"

static BOOL smoothCursorInsideUpdate;
static const void *kSmoothCursorGhostKey = &kSmoothCursorGhostKey;

static UIColor *SmoothCursorColor(UIView *cursor) {
    UIColor *color = cursor.backgroundColor;
    CGFloat alpha = 0;
    if (!color || ([color getWhite:NULL alpha:&alpha] && alpha == 0) || CGColorGetAlpha(color.CGColor) == 0)
        color = cursor.tintColor ?: [UIColor systemBlueColor];
    return color;
}

// Comet-like trail: a translucent copy that spans the path and collapses into the cursor.
static void SmoothCursorTrail(UIView *cursor, CGRect oldFrame, CGRect newFrame, CGFloat dy, NSTimeInterval duration) {
    UIView *container = cursor.superview;
    if (!container || cursor.hidden || cursor.alpha < 0.01)
        return;
    UIView *previous = objc_getAssociatedObject(cursor, kSmoothCursorGhostKey);
    [previous.layer removeAllAnimations];
    [previous removeFromSuperview];

    BOOL sameLine = fabs(dy) < MAX(CGRectGetHeight(newFrame), 1.0) * 0.5;
    UIView *ghost = [[UIView alloc] initWithFrame:(sameLine ? CGRectUnion(oldFrame, newFrame) : oldFrame)];
    ghost.userInteractionEnabled = NO;
    ghost.backgroundColor = SmoothCursorColor(cursor);
    ghost.alpha = sameLine ? 0.35 : 0.45;
    ghost.layer.cornerRadius = MIN(CGRectGetWidth(newFrame), CGRectGetHeight(newFrame)) * 0.5;
    [container insertSubview:ghost belowSubview:cursor];
    objc_setAssociatedObject(cursor, kSmoothCursorGhostKey, ghost, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    [UIView animateWithDuration:duration * 1.15
                          delay:0
                        options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        if (sameLine) {
            ghost.frame = newFrame;
        } else {
            ghost.transform = CGAffineTransformMakeScale(0.6, 0.3);
        }
        ghost.alpha = 0;
    } completion:^(BOOL finished) {
        [ghost removeFromSuperview];
        if (objc_getAssociatedObject(cursor, kSmoothCursorGhostKey) == ghost)
            objc_setAssociatedObject(cursor, kSmoothCursorGhostKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }];
}

static void SmoothCursorSlide(UIView *cursor, CGRect oldBounds, CGPoint oldCenter) {
    if (!cursor || CGRectIsEmpty(oldBounds))
        return;
    CGRect newBounds = cursor.bounds;
    CGPoint newCenter = cursor.center;
    if (CGRectEqualToRect(oldBounds, newBounds) && CGPointEqualToPoint(oldCenter, newCenter))
        return;

    CGFloat dx = newCenter.x - oldCenter.x;
    CGFloat dy = newCenter.y - oldCenter.y;
    CGFloat distance = hypot(dx, dy);

    // Short hops (typing) are near-instant; long jumps take longer and get a slight spring.
    NSTimeInterval duration = MIN(MAX(0.07 + distance / 1600.0, 0.07), 0.32);
    CGFloat damping = distance < 40 ? 1.0 : 0.78;

    CGRect oldFrame = CGRectMake(oldCenter.x - oldBounds.size.width * 0.5, oldCenter.y - oldBounds.size.height * 0.5, oldBounds.size.width, oldBounds.size.height);
    CGRect newFrame = CGRectMake(newCenter.x - newBounds.size.width * 0.5, newCenter.y - newBounds.size.height * 0.5, newBounds.size.width, newBounds.size.height);

    [UIView performWithoutAnimation:^{
        cursor.bounds = oldBounds;
        cursor.center = oldCenter;
    }];
    [UIView animateWithDuration:duration
                          delay:0
         usingSpringWithDamping:damping
          initialSpringVelocity:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        cursor.bounds = newBounds;
        cursor.center = newCenter;
    } completion:nil];

    if (distance > 24 && CGAffineTransformIsIdentity(cursor.transform))
        SmoothCursorTrail(cursor, oldFrame, newFrame, dy, duration);
}

%group iOS17

%hook UITextSelectionDisplayInteraction

- (void)_updateSelectionIfNeeded {
    if (smoothCursorInsideUpdate) {
        %orig;
        return;
    }
    smoothCursorInsideUpdate = YES;
    UIView *cursor = self.cursorView;
    CGRect oldBounds = cursor.bounds;
    CGPoint oldCenter = cursor.center;
    %orig;
    smoothCursorInsideUpdate = NO;
    SmoothCursorSlide(cursor, oldBounds, oldCenter);
}

- (void)_updateSelectionIfNeededResettingBlinkingAnimation:(id)reset {
    if (smoothCursorInsideUpdate) {
        %orig;
        return;
    }
    smoothCursorInsideUpdate = YES;
    UIView *cursor = self.cursorView;
    CGRect oldBounds = cursor.bounds;
    CGPoint oldCenter = cursor.center;
    %orig;
    smoothCursorInsideUpdate = NO;
    SmoothCursorSlide(cursor, oldBounds, oldCenter);
}

%end

%end

#pragma clang diagnostic pop

%group iOS13

%hook UITextSelectionView

- (id)dynamicCaret {
    return [self valueForKey:@"m_caretView"];
}

%end

%end

%group iOS12

%hook UITextSelectionView

- (void)updateSelectionRects {
    [UIView animateWithDuration:0.2 animations:^{
        %orig;
    }];
}

%end

%end

%ctor {
    if (IS_IOS_OR_NEWER(iOS_17_0)) {
        %init(iOS17);
    }
    if (IS_IOS_OR_NEWER(iOS_13_0)) {
        %init(iOS13);
    } else {
        %init(iOS12);
    }
}
