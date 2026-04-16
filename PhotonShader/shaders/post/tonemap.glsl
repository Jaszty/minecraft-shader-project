// Photon Shaderpack - Tonemapping Pass
// HDR tonemapping with ACES, Reinhard, and Filmic curves
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#version 460 compatibility

#define PHASE_TONEMAP

#include "lib/math.glsl"

// ============================================================================
// UNIFORMS
// ============================================================================

uniform float viewWidth;
uniform float viewHeight;
uniform float exposure;
uniform float contrast;
uniform float saturation;
uniform int tonemapType;      // 0=None, 1=ACES, 2=Reinhard, 3=Filmic
uniform float gamma;

uniform sampler2D colortex0;  // Input from previous pass

// ============================================================================
// OUTPUT
// ============================================================================

out vec4 fragColor;

// ============================================================================
// VARYINGS
// ============================================================================

in vec2 fTexCoord;

// ============================================================================
// TONEMAPPING CURVES
// ============================================================================

/**
 * ACES Filmic Tonemapping (Academy Color Encoding System)
 * Industry standard for cinematic look
 */
vec3 tonemap_aces(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

/**
 * ACES Approximation (simpler version)
 */
vec3 tonemap_aces_approx(vec3 x) {
    const float A = 0.15;
    const float B = 0.50;
    const float C = 0.10;
    const float D = 0.20;
    const float E = 0.02;
    const float F = 0.30;
    
    return ((x * (A * x + C * B) + D * E) / (x * (A * x + B) + D * F)) - E / F;
}

/**
 * Simple Reinhard Tonemapping
 * Good for real-time applications
 */
vec3 tonemap_reinhard(vec3 x) {
    return x / (1.0 + x);
}

/**
 * Reinhard with white point
 */
vec3 tonemap_reinhard_white(vec3 x, float white) {
    return x * (1.0 + x / (white * white)) / (1.0 + x);
}

/**
 * Uncharted 2 Filmic Tonemapping
 */
vec3 tonemap_filmic(vec3 x) {
    const float A = 0.15;
    const float B = 0.50;
    const float C = 0.10;
    const float D = 0.20;
    const float E = 0.02;
    const float F = 0.30;
    const float W = 11.2;  // White point
    
    vec3 color = ((x * (A * x + C * B) + D * E) / (x * (A * x + B) + D * F)) - E / F;
    vec3 whiteScale = 1.0 / (((W * (A * W + C * B) + D * E) / (W * (A * W + B) + D * F)) - E / F);
    
    return color * whiteScale;
}

/**
 * Hable's Filmic Tonemapping (Better than Uncharted 2)
 */
vec3 tonemap_hable(vec3 x) {
    const float A = 0.22;
    const float B = 0.30;
    const float C = 0.24;
    const float D = 0.27;
    const float E = 0.02;
    const float F = 0.30;
    const float W = 11.2;
    
    auto ToneCurve = [](vec3 v, float A, float B, float C, float D, float E, float F) {
        return ((v * (A * v + C * B) + D * E) / (v * (A * v + B) + D * F)) - E / F;
    };
    
    vec3 color = ToneCurve(x, A, B, C, D, E, F);
    vec3 whiteScale = 1.0 / ToneCurve(vec3(W), A, B, C, D, E, F);
    
    return color * whiteScale;
}

/**
 * Hejre's Filmic Tonemapping
 */
vec3 tonemap_hejre(vec3 x) {
    const float a = 1.0;
    const float b = 0.0;
    const float c = 1.0;
    const float d = 0.0;
    const float e = 1.0;
    const float f = 0.0;
    
    return (x * (a * x + b)) / (x * (c * x + d) + e);
}

// ============================================================================
// COLOR ADJUSTMENT
// ============================================================================

/**
 * Adjust saturation
 */
vec3 adjust_saturation(vec3 color, float saturation) {
    float luminance = dot(color, vec3(0.2126, 0.7152, 0.0722));
    return mix(vec3(luminance), color, saturation);
}

/**
 * Adjust contrast
 */
vec3 adjust_contrast(vec3 color, float contrast) {
    return (color - 0.5) * contrast + 0.5;
}

/**
 * Apply vignette effect
 */
vec3 apply_vignette(vec3 color, vec2 uv, float strength) {
    vec2 center = vec2(0.5, 0.5);
    float dist = distance(uv, center);
    float vignette = 1.0 - dist * strength;
    vignette = smooth_step(0.0, 1.0, vignette);
    return color * vignette;
}

// ============================================================================
// GAMMA CORRECTION
// ============================================================================

vec3 apply_gamma(vec3 color, float gamma) {
    return pow(color, vec3(1.0 / gamma));
}

// ============================================================================
// MAIN TONEMAPPING PASS
// ============================================================================

void main() {
    vec2 uv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    
    // Sample input
    vec3 color = texture(colortex0, uv).rgb;
    
    // ========================================================================
    // APPLY EXPOSURE
    // ========================================================================
    
    color *= exposure;
    
    // ========================================================================
    // APPLY TONEMAPPING
    // ========================================================================
    
    switch (tonemapType) {
        case 1:
            color = tonemap_aces(color);
            break;
        case 2:
            color = tonemap_reinhard(color);
            break;
        case 3:
            color = tonemap_filmic(color);
            break;
        case 4:
            color = tonemap_hable(color);
            break;
        default:
            color = clamp(color, 0.0, 1.0);
            break;
    }
    
    // ========================================================================
    // COLOR ADJUSTMENTS
    // ========================================================================
    
    // Contrast
    color = adjust_contrast(color, contrast);
    
    // Saturation
    color = adjust_saturation(color, saturation);
    
    // Vignette (optional)
    #ifdef ENABLE_VIGNETTE
    color = apply_vignette(color, uv, 0.3);
    #endif
    
    // ========================================================================
    // GAMMA CORRECTION
    // ========================================================================
    
    color = apply_gamma(color, gamma);
    
    // ========================================================================
    // FINAL CLAMP
    // ========================================================================
    
    color = clamp(color, 0.0, 1.0);
    
    // ========================================================================
    // OUTPUT
    // ========================================================================
    
    fragColor = vec4(color, 1.0);
}
