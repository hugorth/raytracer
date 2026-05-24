#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#import <QuartzCore/CAMetalLayer.h>

#include "Renderer.h"
#include "Scene.h"

#include <algorithm>
#include <cmath>
#include <memory>
#include <string>
#include <unordered_set>

namespace {

constexpr CGFloat kSidebarWidth = 320.0;
constexpr NSInteger kPrimitiveSliderBaseTag = 1000;
constexpr NSInteger kLightSliderBaseTag = 2000;
constexpr NSInteger kRendererSliderBaseTag = 3000;

enum PrimitiveSliderTag : NSInteger {
    PrimitiveSliderPosX = kPrimitiveSliderBaseTag,
    PrimitiveSliderPosY,
    PrimitiveSliderPosZ,
    PrimitiveSliderRadius,
    PrimitiveSliderSizeX,
    PrimitiveSliderSizeY,
    PrimitiveSliderSizeZ,
    PrimitiveSliderNormalX,
    PrimitiveSliderNormalY,
    PrimitiveSliderNormalZ,
    PrimitiveSliderReflectivity,
    PrimitiveSliderSmoothness,
};

enum LightSliderTag : NSInteger {
    LightSliderPosX = kLightSliderBaseTag,
    LightSliderPosY,
    LightSliderPosZ,
    LightSliderDirX,
    LightSliderDirY,
    LightSliderDirZ,
    LightSliderIntensity,
};

enum RendererSliderTag : NSInteger {
    RendererSliderBounces = kRendererSliderBaseTag,
    RendererSliderExposure,
};

simd_float3 safeNormalize(simd_float3 value, simd_float3 fallback) {
    const float length = simd_length(value);
    if (length < 1.0e-4f) {
        return fallback;
    }
    return value / length;
}

NSColor* SceneColorToNSColor(simd_float3 color) {
    return [NSColor colorWithSRGBRed:color.x green:color.y blue:color.z alpha:1.0];
}

simd_float3 NSColorToSceneColor(NSColor* color) {
    NSColor* rgbColor = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    return simd_make_float3(static_cast<float>(rgbColor.redComponent),
                            static_cast<float>(rgbColor.greenComponent),
                            static_cast<float>(rgbColor.blueComponent));
}

simd_float3 cameraPosition(const rt::Camera& camera) {
    const float cosPitch = std::cos(camera.pitch);
    const float sinPitch = std::sin(camera.pitch);
    const float sinYaw = std::sin(camera.yaw);
    const float cosYaw = std::cos(camera.yaw);

    return camera.target + simd_make_float3(
        camera.distance * cosPitch * sinYaw,
        camera.distance * sinPitch,
        camera.distance * cosPitch * cosYaw
    );
}

simd_float3 cameraForwardFlat(const rt::Camera& camera) {
    const simd_float3 forward = safeNormalize(
        camera.target - cameraPosition(camera),
        simd_make_float3(0.0f, 0.0f, -1.0f)
    );
    const simd_float3 flattened = {forward.x, 0.0f, forward.z};
    return safeNormalize(flattened, simd_make_float3(0.0f, 0.0f, -1.0f));
}

simd_float3 cameraRightFlat(const rt::Camera& camera) {
    const simd_float3 forward = cameraForwardFlat(camera);
    return safeNormalize(
        simd_cross(forward, simd_make_float3(0.0f, 1.0f, 0.0f)),
        simd_make_float3(1.0f, 0.0f, 0.0f)
    );
}

NSString* AxisLabel(NSString* prefix, char axis, double value) {
    return [NSString stringWithFormat:@"%@ %c  %.2f", prefix, axis, value];
}

}  // namespace

@class AppController;

@interface RenderView : MTKView
@property(nonatomic, weak) AppController* controller;
@end

@interface AppController : NSObject <NSApplicationDelegate, MTKViewDelegate>
- (void)orbitCameraWithDeltaX:(CGFloat)deltaX deltaY:(CGFloat)deltaY;
- (void)zoomCameraWithDelta:(CGFloat)delta;
- (void)setMovementKey:(char)character pressed:(BOOL)pressed;
@end

@implementation RenderView {
    NSPoint _lastDragPoint;
}

- (BOOL)acceptsFirstResponder {
    return YES;
}

- (void)mouseDown:(NSEvent*)event {
    [[self window] makeFirstResponder:self];
    _lastDragPoint = [self convertPoint:event.locationInWindow fromView:nil];
}

- (void)mouseDragged:(NSEvent*)event {
    const NSPoint currentPoint = [self convertPoint:event.locationInWindow fromView:nil];
    [self.controller orbitCameraWithDeltaX:(currentPoint.x - _lastDragPoint.x)
                                    deltaY:(currentPoint.y - _lastDragPoint.y)];
    _lastDragPoint = currentPoint;
}

- (void)scrollWheel:(NSEvent*)event {
    [self.controller zoomCameraWithDelta:event.scrollingDeltaY];
}

- (void)keyDown:(NSEvent*)event {
    NSString* characters = event.charactersIgnoringModifiers.lowercaseString;
    if (characters.length == 0) {
        return;
    }
    for (NSUInteger index = 0; index < characters.length; ++index) {
        [self.controller setMovementKey:[characters characterAtIndex:index] pressed:YES];
    }
}

- (void)keyUp:(NSEvent*)event {
    NSString* characters = event.charactersIgnoringModifiers.lowercaseString;
    if (characters.length == 0) {
        return;
    }
    for (NSUInteger index = 0; index < characters.length; ++index) {
        [self.controller setMovementKey:[characters characterAtIndex:index] pressed:NO];
    }
}

@end

@interface AppController () {
    NSWindow* _window;
    RenderView* _renderView;
    NSScrollView* _sidebarScrollView;
    NSPopUpButton* _primitivePopup;
    NSPopUpButton* _primitiveTypePopup;
    NSColorWell* _primitiveColorWell;
    NSColorWell* _lightColorWell;
    NSPopUpButton* _lightTypePopup;
    NSTextField* _statusLabel;
    NSTextField* _primitivePositionLabels[3];
    NSSlider* _primitivePositionSliders[3];
    NSTextField* _primitiveSizeLabels[3];
    NSSlider* _primitiveSizeSliders[3];
    NSTextField* _primitiveNormalLabels[3];
    NSSlider* _primitiveNormalSliders[3];
    NSTextField* _lightPositionLabels[3];
    NSSlider* _lightPositionSliders[3];
    NSTextField* _lightDirectionLabels[3];
    NSSlider* _lightDirectionSliders[3];
    NSTextField* _radiusLabel;
    NSSlider* _radiusSlider;
    NSTextField* _reflectivityLabel;
    NSSlider* _reflectivitySlider;
    NSTextField* _smoothnessLabel;
    NSSlider* _smoothnessSlider;
    NSTextField* _lightIntensityLabel;
    NSSlider* _lightIntensitySlider;
    NSTextField* _bouncesLabel;
    NSSlider* _bouncesSlider;
    NSTextField* _exposureLabel;
    NSSlider* _exposureSlider;
    NSView* _radiusRow;
    NSView* _sizeRows[3];
    NSView* _normalRows[3];
    NSView* _lightPositionRows[3];
    NSView* _lightDirectionRows[3];
    std::unique_ptr<rt::Renderer> _renderer;
    rt::SceneState _scene;
    std::unordered_set<char> _pressedKeys;
    CFTimeInterval _lastFrameTime;
}
@end

@implementation AppController

- (void)applicationDidFinishLaunching:(NSNotification*)notification {
    (void)notification;
    _scene = rt::makeDefaultScene();
    _lastFrameTime = CACurrentMediaTime();

    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (device == nil) {
        NSAlert* alert = [[NSAlert alloc] init];
        alert.messageText = @"Metal n'est pas disponible sur cette machine.";
        [alert runModal];
        [NSApp terminate:nil];
        return;
    }

    [self buildWindowWithDevice:device];
    _renderer = std::make_unique<rt::Renderer>(_renderView);
    if (!_renderer->isReady()) {
        NSAlert* alert = [[NSAlert alloc] init];
        alert.messageText = @"Le pipeline Metal n'a pas pu etre initialise.";
        alert.informativeText = _renderer->lastError() != nil ? _renderer->lastError()
                                                              : @"Erreur inconnue.";
        [alert runModal];
        [NSApp terminate:nil];
        return;
    }

    [_window makeKeyAndOrderFront:nil];
    [_renderView becomeFirstResponder];
    [self refreshUI];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication*)sender {
    (void)sender;
    return YES;
}

- (void)buildWindowWithDevice:(id<MTLDevice>)device {
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(120.0, 80.0, 1460.0, 920.0)
                                          styleMask:(NSWindowStyleMaskTitled |
                                                     NSWindowStyleMaskClosable |
                                                     NSWindowStyleMaskMiniaturizable |
                                                     NSWindowStyleMaskResizable)
                                            backing:NSBackingStoreBuffered
                                              defer:NO];
    _window.title = @"RayTracing Atelier";
    _window.minSize = NSMakeSize(1120.0, 760.0);

    NSView* contentView = _window.contentView;

    NSView* sidebar = [[NSView alloc] initWithFrame:NSZeroRect];
    sidebar.translatesAutoresizingMaskIntoConstraints = NO;

    _renderView = [[RenderView alloc] initWithFrame:NSZeroRect device:device];
    _renderView.translatesAutoresizingMaskIntoConstraints = NO;
    _renderView.controller = self;
    _renderView.delegate = self;
    _renderView.preferredFramesPerSecond = 60;
    _renderView.clearColor = MTLClearColorMake(0.05, 0.06, 0.08, 1.0);
    _renderView.enableSetNeedsDisplay = NO;
    _renderView.paused = NO;
    _renderView.framebufferOnly = NO;
    _renderView.colorPixelFormat = MTLPixelFormatBGRA8Unorm;

    [contentView addSubview:sidebar];
    [contentView addSubview:_renderView];

    [NSLayoutConstraint activateConstraints:@[
        [sidebar.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor],
        [sidebar.topAnchor constraintEqualToAnchor:contentView.topAnchor],
        [sidebar.bottomAnchor constraintEqualToAnchor:contentView.bottomAnchor],
        [sidebar.widthAnchor constraintEqualToConstant:kSidebarWidth],

        [_renderView.leadingAnchor constraintEqualToAnchor:sidebar.trailingAnchor],
        [_renderView.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor],
        [_renderView.topAnchor constraintEqualToAnchor:contentView.topAnchor],
        [_renderView.bottomAnchor constraintEqualToAnchor:contentView.bottomAnchor],
    ]];

    [self buildSidebarInsideView:sidebar];
}

- (void)buildSidebarInsideView:(NSView*)sidebar {
    _sidebarScrollView = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _sidebarScrollView.translatesAutoresizingMaskIntoConstraints = NO;
    _sidebarScrollView.drawsBackground = NO;
    _sidebarScrollView.hasVerticalScroller = YES;
    _sidebarScrollView.borderType = NSNoBorder;

    NSView* documentView = [[NSView alloc] initWithFrame:NSZeroRect];
    documentView.translatesAutoresizingMaskIntoConstraints = NO;
    _sidebarScrollView.documentView = documentView;

    NSStackView* stack = [[NSStackView alloc] initWithFrame:NSZeroRect];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.detachesHiddenViews = YES;
    stack.spacing = 16.0;

    [documentView addSubview:stack];
    [sidebar addSubview:_sidebarScrollView];

    [NSLayoutConstraint activateConstraints:@[
        [_sidebarScrollView.leadingAnchor constraintEqualToAnchor:sidebar.leadingAnchor constant:12.0],
        [_sidebarScrollView.trailingAnchor constraintEqualToAnchor:sidebar.trailingAnchor constant:-12.0],
        [_sidebarScrollView.topAnchor constraintEqualToAnchor:sidebar.topAnchor constant:12.0],
        [_sidebarScrollView.bottomAnchor constraintEqualToAnchor:sidebar.bottomAnchor constant:-12.0],

        [stack.leadingAnchor constraintEqualToAnchor:documentView.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:documentView.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:documentView.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:documentView.bottomAnchor],
        [stack.widthAnchor constraintEqualToAnchor:_sidebarScrollView.contentView.widthAnchor],
    ]];

    [stack addArrangedSubview:[self heroHeader]];
    [stack addArrangedSubview:[self sceneSection]];
    [stack addArrangedSubview:[self lightSection]];
    [stack addArrangedSubview:[self rendererSection]];

    _statusLabel = [NSTextField wrappingLabelWithString:
        @"Deplacement fluide: clique dans la vue puis utilise ZQSD ou WASD, E pour monter, X pour descendre. Glisse la souris pour orbiter autour de la scene."];
    _statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _statusLabel.textColor = NSColor.secondaryLabelColor;
    _statusLabel.font = [NSFont systemFontOfSize:12.0];
    [stack addArrangedSubview:_statusLabel];
}

- (NSView*)heroHeader {
    NSView* card = [self cardView];
    NSStackView* stack = [self verticalStackInsideCard:card spacing:8.0];

    NSTextField* eyebrow = [NSTextField labelWithString:@"Metal ray tracing"];
    eyebrow.textColor = NSColor.tertiaryLabelColor;
    eyebrow.font = [NSFont systemFontOfSize:11.0];

    NSTextField* title = [NSTextField labelWithString:@"RayTracing Atelier"];
    title.textColor = NSColor.labelColor;
    title.font = [NSFont systemFontOfSize:24.0 weight:NSFontWeightBold];

    NSTextField* subtitle = [NSTextField wrappingLabelWithString:
        @"Studio temps reel avec reflexions, lumiere editable et objets manipulables en direct."];
    subtitle.textColor = NSColor.secondaryLabelColor;
    subtitle.font = [NSFont systemFontOfSize:13.0];

    [stack addArrangedSubview:eyebrow];
    [stack addArrangedSubview:title];
    [stack addArrangedSubview:subtitle];
    return card;
}

- (NSView*)sceneSection {
    NSView* card = [self cardView];
    NSStackView* stack = [self verticalStackInsideCard:card spacing:12.0];

    [stack addArrangedSubview:[self sectionTitle:@"Scene"]];

    _primitivePopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _primitivePopup.translatesAutoresizingMaskIntoConstraints = NO;
    _primitivePopup.target = self;
    _primitivePopup.action = @selector(primitiveSelectionChanged:);
    [stack addArrangedSubview:_primitivePopup];

    NSStackView* buttonRow = [[NSStackView alloc] initWithFrame:NSZeroRect];
    buttonRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    buttonRow.spacing = 8.0;
    buttonRow.distribution = NSStackViewDistributionFillEqually;

    [buttonRow addArrangedSubview:[self actionButton:@"Sphere" action:@selector(addSphere:)]];
    [buttonRow addArrangedSubview:[self actionButton:@"Box" action:@selector(addBox:)]];
    [buttonRow addArrangedSubview:[self actionButton:@"Plane" action:@selector(addPlane:)]];
    [stack addArrangedSubview:buttonRow];

    _primitiveTypePopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _primitiveTypePopup.translatesAutoresizingMaskIntoConstraints = NO;
    [_primitiveTypePopup addItemsWithTitles:@[@"Sphere", @"Plane", @"Box"]];
    _primitiveTypePopup.target = self;
    _primitiveTypePopup.action = @selector(primitiveTypeChanged:);
    [stack addArrangedSubview:[self labeledControlWithTitle:@"Type" control:_primitiveTypePopup]];

    for (NSInteger index = 0; index < 3; ++index) {
        _primitivePositionSliders[index] = [self sliderWithMin:-10.0 max:10.0 tag:PrimitiveSliderPosX + index action:@selector(primitiveSliderChanged:)];
        _primitivePositionLabels[index] = [self smallLabel:@""];
        NSView* row = [self sliderRowWithLabel:_primitivePositionLabels[index] slider:_primitivePositionSliders[index]];
        [stack addArrangedSubview:row];
    }

    _radiusSlider = [self sliderWithMin:0.15 max:4.0 tag:PrimitiveSliderRadius action:@selector(primitiveSliderChanged:)];
    _radiusLabel = [self smallLabel:@""];
    _radiusRow = [self sliderRowWithLabel:_radiusLabel slider:_radiusSlider];
    [stack addArrangedSubview:_radiusRow];

    for (NSInteger index = 0; index < 3; ++index) {
        _primitiveSizeSliders[index] = [self sliderWithMin:0.15 max:4.0 tag:PrimitiveSliderSizeX + index action:@selector(primitiveSliderChanged:)];
        _primitiveSizeLabels[index] = [self smallLabel:@""];
        _sizeRows[index] = [self sliderRowWithLabel:_primitiveSizeLabels[index] slider:_primitiveSizeSliders[index]];
        [stack addArrangedSubview:_sizeRows[index]];
    }

    for (NSInteger index = 0; index < 3; ++index) {
        _primitiveNormalSliders[index] = [self sliderWithMin:-1.0 max:1.0 tag:PrimitiveSliderNormalX + index action:@selector(primitiveSliderChanged:)];
        _primitiveNormalLabels[index] = [self smallLabel:@""];
        _normalRows[index] = [self sliderRowWithLabel:_primitiveNormalLabels[index] slider:_primitiveNormalSliders[index]];
        [stack addArrangedSubview:_normalRows[index]];
    }

    _primitiveColorWell = [[NSColorWell alloc] initWithFrame:NSMakeRect(0.0, 0.0, 80.0, 28.0)];
    _primitiveColorWell.target = self;
    _primitiveColorWell.action = @selector(primitiveColorChanged:);
    [stack addArrangedSubview:[self labeledControlWithTitle:@"Couleur" control:_primitiveColorWell]];

    _reflectivitySlider = [self sliderWithMin:0.0 max:1.0 tag:PrimitiveSliderReflectivity action:@selector(primitiveSliderChanged:)];
    _reflectivityLabel = [self smallLabel:@""];
    [stack addArrangedSubview:[self sliderRowWithLabel:_reflectivityLabel slider:_reflectivitySlider]];

    _smoothnessSlider = [self sliderWithMin:0.02 max:1.0 tag:PrimitiveSliderSmoothness action:@selector(primitiveSliderChanged:)];
    _smoothnessLabel = [self smallLabel:@""];
    [stack addArrangedSubview:[self sliderRowWithLabel:_smoothnessLabel slider:_smoothnessSlider]];

    [stack addArrangedSubview:[self actionButton:@"Supprimer l'objet selectionne" action:@selector(removeSelectedPrimitive:)]];
    return card;
}

- (NSView*)lightSection {
    NSView* card = [self cardView];
    NSStackView* stack = [self verticalStackInsideCard:card spacing:12.0];
    [stack addArrangedSubview:[self sectionTitle:@"Lumiere"]];

    _lightTypePopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [_lightTypePopup addItemsWithTitles:@[@"Point", @"Directionnelle"]];
    _lightTypePopup.target = self;
    _lightTypePopup.action = @selector(lightTypeChanged:);
    [stack addArrangedSubview:[self labeledControlWithTitle:@"Source" control:_lightTypePopup]];

    for (NSInteger index = 0; index < 3; ++index) {
        _lightPositionSliders[index] = [self sliderWithMin:-10.0 max:10.0 tag:LightSliderPosX + index action:@selector(lightSliderChanged:)];
        _lightPositionLabels[index] = [self smallLabel:@""];
        _lightPositionRows[index] = [self sliderRowWithLabel:_lightPositionLabels[index] slider:_lightPositionSliders[index]];
        [stack addArrangedSubview:_lightPositionRows[index]];
    }

    for (NSInteger index = 0; index < 3; ++index) {
        _lightDirectionSliders[index] = [self sliderWithMin:-1.0 max:1.0 tag:LightSliderDirX + index action:@selector(lightSliderChanged:)];
        _lightDirectionLabels[index] = [self smallLabel:@""];
        _lightDirectionRows[index] = [self sliderRowWithLabel:_lightDirectionLabels[index] slider:_lightDirectionSliders[index]];
        [stack addArrangedSubview:_lightDirectionRows[index]];
    }

    _lightIntensitySlider = [self sliderWithMin:0.0 max:40.0 tag:LightSliderIntensity action:@selector(lightSliderChanged:)];
    _lightIntensityLabel = [self smallLabel:@""];
    [stack addArrangedSubview:[self sliderRowWithLabel:_lightIntensityLabel slider:_lightIntensitySlider]];

    _lightColorWell = [[NSColorWell alloc] initWithFrame:NSMakeRect(0.0, 0.0, 80.0, 28.0)];
    _lightColorWell.target = self;
    _lightColorWell.action = @selector(lightColorChanged:);
    [stack addArrangedSubview:[self labeledControlWithTitle:@"Couleur" control:_lightColorWell]];
    return card;
}

- (NSView*)rendererSection {
    NSView* card = [self cardView];
    NSStackView* stack = [self verticalStackInsideCard:card spacing:12.0];
    [stack addArrangedSubview:[self sectionTitle:@"Rendu"]];

    _bouncesSlider = [self sliderWithMin:1.0 max:4.0 tag:RendererSliderBounces action:@selector(rendererSliderChanged:)];
    _bouncesLabel = [self smallLabel:@""];
    [stack addArrangedSubview:[self sliderRowWithLabel:_bouncesLabel slider:_bouncesSlider]];

    _exposureSlider = [self sliderWithMin:0.35 max:2.4 tag:RendererSliderExposure action:@selector(rendererSliderChanged:)];
    _exposureLabel = [self smallLabel:@""];
    [stack addArrangedSubview:[self sliderRowWithLabel:_exposureLabel slider:_exposureSlider]];

    [stack addArrangedSubview:[self actionButton:@"Recentrer la camera" action:@selector(resetCamera:)]];
    return card;
}

- (NSView*)cardView {
    NSView* card = [[NSView alloc] initWithFrame:NSZeroRect];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    return card;
}

- (NSStackView*)verticalStackInsideCard:(NSView*)card spacing:(CGFloat)spacing {
    NSStackView* stack = [[NSStackView alloc] initWithFrame:NSZeroRect];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.detachesHiddenViews = YES;
    stack.spacing = spacing;
    stack.edgeInsets = NSEdgeInsetsMake(16.0, 16.0, 16.0, 16.0);
    [card addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
    ]];
    return stack;
}

- (NSTextField*)sectionTitle:(NSString*)title {
    NSTextField* label = [NSTextField labelWithString:title];
    label.textColor = NSColor.labelColor;
    label.font = [NSFont systemFontOfSize:15.0 weight:NSFontWeightSemibold];
    return label;
}

- (NSTextField*)smallLabel:(NSString*)title {
    NSTextField* label = [NSTextField labelWithString:title];
    label.textColor = NSColor.secondaryLabelColor;
    label.font = [NSFont systemFontOfSize:12.0];
    return label;
}

- (NSSlider*)sliderWithMin:(double)minimum max:(double)maximum tag:(NSInteger)tag action:(SEL)action {
    NSSlider* slider = [NSSlider sliderWithValue:minimum minValue:minimum maxValue:maximum target:self action:action];
    slider.tag = tag;
    return slider;
}

- (NSView*)sliderRowWithLabel:(NSTextField*)label slider:(NSSlider*)slider {
    NSStackView* stack = [[NSStackView alloc] initWithFrame:NSZeroRect];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.spacing = 6.0;
    [stack addArrangedSubview:label];
    [stack addArrangedSubview:slider];
    return stack;
}

- (NSView*)labeledControlWithTitle:(NSString*)title control:(NSView*)control {
    NSStackView* stack = [[NSStackView alloc] initWithFrame:NSZeroRect];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.spacing = 6.0;
    [stack addArrangedSubview:[self smallLabel:title]];
    [stack addArrangedSubview:control];
    return stack;
}

- (NSButton*)actionButton:(NSString*)title action:(SEL)action {
    NSButton* button = [NSButton buttonWithTitle:title target:self action:action];
    button.bezelStyle = NSBezelStyleRounded;
    return button;
}

- (void)primitiveSelectionChanged:(id)sender {
    (void)sender;
    _scene.selectedIndex = static_cast<std::size_t>(_primitivePopup.indexOfSelectedItem);
    [self refreshUI];
}

- (void)addSphere:(id)sender {
    (void)sender;
    rt::addPrimitive(_scene, rt::PrimitiveType::Sphere);
    [self refreshUI];
}

- (void)addBox:(id)sender {
    (void)sender;
    rt::addPrimitive(_scene, rt::PrimitiveType::Box);
    [self refreshUI];
}

- (void)addPlane:(id)sender {
    (void)sender;
    rt::addPrimitive(_scene, rt::PrimitiveType::Plane);
    [self refreshUI];
}

- (void)removeSelectedPrimitive:(id)sender {
    (void)sender;
    rt::removeSelectedPrimitive(_scene);
    [self refreshUI];
}

- (void)primitiveTypeChanged:(id)sender {
    (void)sender;
    if (rt::Primitive* primitive = rt::selectedPrimitive(_scene)) {
        const NSInteger index = _primitiveTypePopup.indexOfSelectedItem;
        rt::PrimitiveType type = rt::PrimitiveType::Sphere;
        if (index == 1) {
            type = rt::PrimitiveType::Plane;
        } else if (index == 2) {
            type = rt::PrimitiveType::Box;
        }
        rt::convertPrimitive(*primitive, type);
        rt::renamePrimitives(_scene);
        [self refreshUI];
    }
}

- (void)primitiveSliderChanged:(NSSlider*)sender {
    rt::Primitive* primitive = rt::selectedPrimitive(_scene);
    if (primitive == nullptr) {
        return;
    }

    switch (sender.tag) {
        case PrimitiveSliderPosX:
            primitive->position.x = static_cast<float>(sender.doubleValue);
            break;
        case PrimitiveSliderPosY:
            primitive->position.y = static_cast<float>(sender.doubleValue);
            break;
        case PrimitiveSliderPosZ:
            primitive->position.z = static_cast<float>(sender.doubleValue);
            break;
        case PrimitiveSliderRadius:
            primitive->radius = static_cast<float>(sender.doubleValue);
            break;
        case PrimitiveSliderSizeX:
            primitive->size.x = static_cast<float>(sender.doubleValue);
            break;
        case PrimitiveSliderSizeY:
            primitive->size.y = static_cast<float>(sender.doubleValue);
            break;
        case PrimitiveSliderSizeZ:
            primitive->size.z = static_cast<float>(sender.doubleValue);
            break;
        case PrimitiveSliderNormalX:
            primitive->planeNormal.x = static_cast<float>(sender.doubleValue);
            break;
        case PrimitiveSliderNormalY:
            primitive->planeNormal.y = static_cast<float>(sender.doubleValue);
            break;
        case PrimitiveSliderNormalZ:
            primitive->planeNormal.z = static_cast<float>(sender.doubleValue);
            break;
        case PrimitiveSliderReflectivity:
            primitive->material.reflectivity = static_cast<float>(sender.doubleValue);
            break;
        case PrimitiveSliderSmoothness:
            primitive->material.smoothness = static_cast<float>(sender.doubleValue);
            break;
        default:
            break;
    }

    rt::normalizePrimitive(*primitive);
    [self refreshUI];
}

- (void)primitiveColorChanged:(id)sender {
    (void)sender;
    if (rt::Primitive* primitive = rt::selectedPrimitive(_scene)) {
        primitive->material.color = NSColorToSceneColor(_primitiveColorWell.color);
        rt::normalizePrimitive(*primitive);
        [self refreshUI];
    }
}

- (void)lightTypeChanged:(id)sender {
    (void)sender;
    _scene.light.type = _lightTypePopup.indexOfSelectedItem == 0 ? rt::LightType::Point
                                                                 : rt::LightType::Directional;
    [self refreshUI];
}

- (void)lightSliderChanged:(NSSlider*)sender {
    switch (sender.tag) {
        case LightSliderPosX:
            _scene.light.position.x = static_cast<float>(sender.doubleValue);
            break;
        case LightSliderPosY:
            _scene.light.position.y = static_cast<float>(sender.doubleValue);
            break;
        case LightSliderPosZ:
            _scene.light.position.z = static_cast<float>(sender.doubleValue);
            break;
        case LightSliderDirX:
            _scene.light.direction.x = static_cast<float>(sender.doubleValue);
            break;
        case LightSliderDirY:
            _scene.light.direction.y = static_cast<float>(sender.doubleValue);
            break;
        case LightSliderDirZ:
            _scene.light.direction.z = static_cast<float>(sender.doubleValue);
            break;
        case LightSliderIntensity:
            _scene.light.intensity = static_cast<float>(sender.doubleValue);
            break;
        default:
            break;
    }

    _scene.light.direction = safeNormalize(
        _scene.light.direction,
        simd_make_float3(0.0f, -1.0f, 0.0f)
    );
    [self refreshUI];
}

- (void)lightColorChanged:(id)sender {
    (void)sender;
    _scene.light.color = NSColorToSceneColor(_lightColorWell.color);
    [self refreshUI];
}

- (void)rendererSliderChanged:(NSSlider*)sender {
    switch (sender.tag) {
        case RendererSliderBounces:
            _scene.maxBounces = static_cast<std::uint32_t>(std::lround(sender.doubleValue));
            break;
        case RendererSliderExposure:
            _scene.exposure = static_cast<float>(sender.doubleValue);
            break;
        default:
            break;
    }
    [self refreshUI];
}

- (void)resetCamera:(id)sender {
    (void)sender;
    _scene.camera = rt::makeDefaultScene().camera;
    [self refreshUI];
}

- (void)refreshUI {
    [self refreshPrimitivePopup];
    [self refreshPrimitiveControls];
    [self refreshLightControls];
    [self refreshRendererControls];
}

- (void)refreshPrimitivePopup {
    [_primitivePopup removeAllItems];
    for (const rt::Primitive& primitive : _scene.primitives) {
        [_primitivePopup addItemWithTitle:[NSString stringWithUTF8String:primitive.name.c_str()]];
    }
    if (!_scene.primitives.empty() && _scene.selectedIndex < _scene.primitives.size()) {
        [_primitivePopup selectItemAtIndex:static_cast<NSInteger>(_scene.selectedIndex)];
    }
}

- (void)refreshPrimitiveControls {
    const rt::Primitive* primitive = rt::selectedPrimitive(_scene);
    const BOOL enabled = primitive != nullptr;

    _primitivePopup.enabled = enabled || !_scene.primitives.empty();
    _primitiveTypePopup.enabled = enabled;
    _primitiveColorWell.enabled = enabled;
    _radiusSlider.enabled = enabled;
    _reflectivitySlider.enabled = enabled;
    _smoothnessSlider.enabled = enabled;

    for (NSInteger index = 0; index < 3; ++index) {
        _primitivePositionSliders[index].enabled = enabled;
        _primitiveSizeSliders[index].enabled = enabled;
        _primitiveNormalSliders[index].enabled = enabled;
    }

    if (primitive == nullptr) {
        _radiusRow.hidden = YES;
        for (NSInteger index = 0; index < 3; ++index) {
            _sizeRows[index].hidden = YES;
            _normalRows[index].hidden = YES;
        }
        return;
    }

    switch (primitive->type) {
        case rt::PrimitiveType::Sphere:
            [_primitiveTypePopup selectItemAtIndex:0];
            break;
        case rt::PrimitiveType::Plane:
            [_primitiveTypePopup selectItemAtIndex:1];
            break;
        case rt::PrimitiveType::Box:
            [_primitiveTypePopup selectItemAtIndex:2];
            break;
    }

    const char axes[3] = {'X', 'Y', 'Z'};
    const float positions[3] = {primitive->position.x, primitive->position.y, primitive->position.z};
    const float sizes[3] = {primitive->size.x, primitive->size.y, primitive->size.z};
    const float normals[3] = {primitive->planeNormal.x, primitive->planeNormal.y, primitive->planeNormal.z};

    for (NSInteger index = 0; index < 3; ++index) {
        _primitivePositionSliders[index].doubleValue = positions[index];
        _primitivePositionLabels[index].stringValue = AxisLabel(@"Position", axes[index], positions[index]);

        _primitiveSizeSliders[index].doubleValue = sizes[index];
        _primitiveSizeLabels[index].stringValue = AxisLabel(@"Taille", axes[index], sizes[index]);

        _primitiveNormalSliders[index].doubleValue = normals[index];
        _primitiveNormalLabels[index].stringValue = AxisLabel(@"Normale", axes[index], normals[index]);
    }

    _radiusSlider.doubleValue = primitive->radius;
    _radiusLabel.stringValue = [NSString stringWithFormat:@"Rayon  %.2f", primitive->radius];
    _primitiveColorWell.color = SceneColorToNSColor(primitive->material.color);
    _reflectivitySlider.doubleValue = primitive->material.reflectivity;
    _reflectivityLabel.stringValue = [NSString stringWithFormat:@"Reflexion  %.2f", primitive->material.reflectivity];
    _smoothnessSlider.doubleValue = primitive->material.smoothness;
    _smoothnessLabel.stringValue = [NSString stringWithFormat:@"Lissage  %.2f", primitive->material.smoothness];

    const BOOL showRadius = primitive->type == rt::PrimitiveType::Sphere;
    const BOOL showSize = primitive->type == rt::PrimitiveType::Box;
    const BOOL showNormal = primitive->type == rt::PrimitiveType::Plane;

    _radiusRow.hidden = !showRadius;
    for (NSInteger index = 0; index < 3; ++index) {
        _sizeRows[index].hidden = !showSize;
        _normalRows[index].hidden = !showNormal;
    }
}

- (void)refreshLightControls {
    [_lightTypePopup selectItemAtIndex:_scene.light.type == rt::LightType::Point ? 0 : 1];

    const char axes[3] = {'X', 'Y', 'Z'};
    const float positions[3] = {_scene.light.position.x, _scene.light.position.y, _scene.light.position.z};
    const float directions[3] = {_scene.light.direction.x, _scene.light.direction.y, _scene.light.direction.z};

    for (NSInteger index = 0; index < 3; ++index) {
        _lightPositionSliders[index].doubleValue = positions[index];
        _lightPositionLabels[index].stringValue = AxisLabel(@"Position", axes[index], positions[index]);

        _lightDirectionSliders[index].doubleValue = directions[index];
        _lightDirectionLabels[index].stringValue = AxisLabel(@"Direction", axes[index], directions[index]);
        _lightPositionRows[index].hidden = _scene.light.type != rt::LightType::Point;
        _lightDirectionRows[index].hidden = _scene.light.type != rt::LightType::Directional;
    }

    _lightIntensitySlider.doubleValue = _scene.light.intensity;
    _lightIntensityLabel.stringValue = [NSString stringWithFormat:@"Intensite  %.2f", _scene.light.intensity];
    _lightColorWell.color = SceneColorToNSColor(_scene.light.color);
}

- (void)refreshRendererControls {
    _bouncesSlider.doubleValue = _scene.maxBounces;
    _bouncesLabel.stringValue = [NSString stringWithFormat:@"Rebonds  %u", _scene.maxBounces];
    _exposureSlider.doubleValue = _scene.exposure;
    _exposureLabel.stringValue = [NSString stringWithFormat:@"Exposure  %.2f", _scene.exposure];
}

- (void)orbitCameraWithDeltaX:(CGFloat)deltaX deltaY:(CGFloat)deltaY {
    _scene.camera.yaw -= static_cast<float>(deltaX) * 0.0085f;
    _scene.camera.pitch = std::clamp(_scene.camera.pitch + static_cast<float>(deltaY) * 0.0065f, -1.15f, 0.85f);
}

- (void)zoomCameraWithDelta:(CGFloat)delta {
    _scene.camera.distance = std::clamp(_scene.camera.distance + static_cast<float>(delta) * 0.06f, 3.0f, 22.0f);
}

- (void)setMovementKey:(char)character pressed:(BOOL)pressed {
    if (pressed) {
        _pressedKeys.insert(character);
    } else {
        _pressedKeys.erase(character);
    }
}

- (void)applyContinuousMovementWithDeltaTime:(float)deltaTime {
    if (_pressedKeys.empty()) {
        return;
    }

    const simd_float3 right = cameraRightFlat(_scene.camera);
    const simd_float3 forward = cameraForwardFlat(_scene.camera);
    simd_float3 delta = {0.0f, 0.0f, 0.0f};
    const float speed = 2.8f * deltaTime;

    if (_pressedKeys.contains('z') || _pressedKeys.contains('w')) {
        delta += forward * speed;
    }
    if (_pressedKeys.contains('s')) {
        delta -= forward * speed;
    }
    if (_pressedKeys.contains('q') || _pressedKeys.contains('a')) {
        delta -= right * speed;
    }
    if (_pressedKeys.contains('d')) {
        delta += right * speed;
    }
    if (_pressedKeys.contains('e')) {
        delta += simd_make_float3(0.0f, speed, 0.0f);
    }
    if (_pressedKeys.contains('x')) {
        delta -= simd_make_float3(0.0f, speed, 0.0f);
    }

    if (simd_length(delta) > 0.0f) {
        rt::moveSelectedPrimitive(_scene, delta);
        [self refreshPrimitiveControls];
    }
}

- (void)mtkView:(MTKView*)view drawableSizeWillChange:(CGSize)size {
    (void)view;
    _renderer->drawableSizeWillChange(size);
}

- (void)drawInMTKView:(MTKView*)view {
    const CFTimeInterval now = CACurrentMediaTime();
    const float deltaTime = static_cast<float>(std::clamp(now - _lastFrameTime, 1.0 / 240.0, 1.0 / 20.0));
    _lastFrameTime = now;

    [self applyContinuousMovementWithDeltaTime:deltaTime];
    _renderer->draw(view, _scene, static_cast<float>(now));
}

@end

int main(int, const char*[]) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        AppController* controller = [[AppController alloc] init];
        NSApp.delegate = controller;
        [NSApp run];
    }
    return 0;
}
