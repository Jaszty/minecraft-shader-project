// Photon Shaderpack - Final Post-Processing Pass
// Applies TAA, Bloom, Tonemapping, and final color grading
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#version 460 compatibility

#define PHASE_FINAL

#include "lib/math.glsl"
#include "lib/taa_jitter.glsl"
#include "lib/ssbo.glsl"

// ============================================================================
// UNIFORMS FROM MINECRAFT/IRIS
// ============================================================================

uniform int frameCounter;
uniform float viewWidth;
uniform float viewHeight;
uniform int worldTime;
uniform float rainStrength;
uniform int isEyeInWater;

uniform sampler2D colortex0; // Input from composite
uniform sampler2D colortex1; // Previous frame (for TAA)
uniform sampler2D depthtex0;

// ============================================================================
// OUTPUT
// ============================================================================

out vec4 fragColor;

// ============================================================================
// VARYINGS
// ============================================================================

in vec2 fTexCoord;

// ============================================================================
// BLOOM FUNCTIONS
// ============================================================================

/**
 * Extract bright areas for bloom
 */
vec3 extract_bright(vec3 color, float threshold, float knee) {
    float luminance = dot(color, vec3(0.2126, 0.7152, 0.0722));
    
    // Soft threshold with knee
    float brightness = max(luminance - threshold, 0.0);
    float softness = brightness / (brightness + knee);
    
    return color * softness;
}

/**
 * Simple Gaussian blur for bloom
 */
vec3 gaussian_blur(sampler2D tex, vec2 uv, vec2 direction, float radius) {
    vec2 texelSize = 1.0 / vec2(textureSize(tex, 0));
    
    vec3 result = vec3(0.0);
    float totalWeight = 0.0;
    
    int samples = int(radius);
    
    for (int i = -samples; i <= samples; i++) {
        vec2 offset = direction * texelSize * float(i);
        vec3 sampleColor = texture(tex, uv + offset).rgb;
        
        // Gaussian weight
        float weight = exp(-float(i * i) / (2.0 * radius * radius));
        
        result += sampleColor * weight;
        totalWeight += weight;
    }
    
    return result / totalWeight;
}

/**
 * Multi-pass bloom
 */
vec3 apply_bloom(sampler2D tex, vec2 uv, float threshold, float intensity) {
    // Extract bright areas
    vec3 bright = extract_bright(texture(tex, uv).rgb, threshold, 0.5);
    
    // Blur passes (simplified - would use ping-pong in full implementation)
    vec3 blur1 = gaussian_blur(tex, uv, vec2(1.0, 0.0), 4.0);
    vec3 blur2 = gaussian_blur(tex, uv, vec2(0.0, 1.0), 4.0);
    
    vec3 bloom = (blur1 + blur2) * 0.5 * intensity;
    
    return bloom;
}

// ============================================================================
// TONEMAPPING FUNCTIONS
// ============================================================================

/**
 * ACES Filmic Tonemapping
 * Industry standard for HDR rendering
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
 * Reinhard Tonemapping
 * Simple and effective
 */
vec3 tonemap_reinhard(vec3 x) {
    return x / (1.0 + x);
}

/**
 * Filmic Tonemapping (Uncharted 2 style)
 */
vec3 tonemap_filmic(vec3 x) {
    const float A = 0.15;
    const float B = 0.50;
    const float C = 0.10;
    const float D = 0.20;
    const float E = 0.02;
    const float F = 0.30;
    
    return ((x * (A * x + C * B) + D * E) / (x * (A * x + B) + D * F)) - E / F;
}

/**
 * Apply tonemapping based on type
 */
vec3 apply_tonemapping(vec3 color, int type, float exposure) {
    color *= exposure;
    
    switch (type) {
        case 1: return tonemap_aces(color);
        case 2: return tonemap_reinhard(color);
        case 3: return tonemap_filmic(color);
        default: return clamp(color, 0.0, 1.0);
    }
}

// ============================================================================
// COLOR GRADING
// ============================================================================

/**
 * Adjust saturation
 */
vec3 adjust_saturation(vec3 color, float saturation) {
    float luminance = dot(color, vec3(0.2126, 0.7152, 0.0722));
    return mix(vec3(luminance), color, saturation);
}

/**
 * Apply vibrance (smart saturation)
 */
vec3 adjust_vibrance(vec3 color, float vibrance) {
    float luminance = dot(color, vec3(0.2126, 0.7152, 0.0722));
    float maxChannel = max(max(color.r, color.g), color.b);
    
    float lumCoeff = 1.0 - (luminance / maxChannel);
    float satAmount = vibrance * lumCoeff;
    
    return mix(vec3(luminance), color, 1.0 + satAmount);
}

// ============================================================================
// UNDERWATER EFFECT
// ============================================================================

vec3 apply_underwater_effect(vec3 color, float strength) {
    vec3 underwaterColor = vec3(0.1, 0.5, 0.6);
    
    // Color tint
    color = mix(color, underwaterColor, strength * 0.5);
    
    // Reduced visibility
    color *= (1.0 - strength * 0.3);
    
    // Caustics simulation (simplified)
    float caustic = noise_2d(gl_FragCoord.xy * 0.01 + float(worldTime) * 0.001);
    color += underwaterColor * caustic * strength * 0.2;
    
    return color;
}

// ============================================================================
// GAMMA CORRECTION
// ============================================================================

vec3 apply_gamma(vec3 color, float gamma) {
    return pow(color, vec3(1.0 / gamma));
}

// ============================================================================
// MAIN POST-PROCESSING
// ============================================================================

void main() {
    vec2 uv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    
    // ========================================================================
    // SAMPLE INPUT
    // ========================================================================
    
    vec3 inputColor = texture(colortex0, uv).rgb;
    vec3 previousColor = texture(colortex1, uv).rgb;
    float depth = texture(depthtex0, uv).r;
    
    // ========================================================================
    // TEMPORAL ANTI-ALIASING
    // ========================================================================
    
    vec3 taaColor = inputColor;
    
    #ifdef ENABLE_TAA
    if (depth < 1.0) {
        // Calculate motion vector (simplified)
        vec2 motionVector = generate_taa_jitter_halton(frameCounter % 64, 
                                                        vec2(viewWidth, viewHeight));
        
        // Reproject to previous frame
        vec2 previousUv = uv - motionVector * 10.0;
        
        if (previousUv.x >= 0.0 && previousUv.x <= 1.0 &&
            previousUv.y >= 0.0 && previousUv.y <= 1.0) {
            
            vec3 reprojectedColor = texture(colortex1, previousUv).rgb;
            
            // Blend with variance clipping
            taaColor = taa_blend_variance_clip(inputColor, reprojectedColor,
                                                colortex0, uv, 0.7);
        }
    }
    #endif
    
    // ========================================================================
    // BLOOM
    // ========================================================================
    
    vec3 bloomColor = vec3(0.0);
    
    #ifdef ENABLE_BLOOM
    bloomColor = apply_bloom(colortex0, uv, 0.8, 0.5);
    #endif
    
    // Combine bloom with base color
    vec3 colorWithBloom = taaColor + bloomColor;
    
    // ========================================================================
    // TONEMAPPING
    // ========================================================================
    
    vec3 tonemappedColor = apply_tonemapping(colorWithBloom, 1, 1.0); // ACES
    
    // ========================================================================
    // COLOR GRADING
    // ========================================================================
    
    vec3 gradedColor = adjust_saturation(tonemappedColor, 1.1);
    gradedColor = adjust_vibrance(gradedColor, 0.2);
    
    // ========================================================================
    // SPECIAL EFFECTS
    // ========================================================================
    
    // Underwater effect
    if (isEyeInWater == 1) {
        gradedColor = apply_underwater_effect(gradedColor, 0.8);
    }
    
    // Rain desaturation
    if (rainStrength > 0.0) {
        gradedColor = desaturate(gradedColor, rainStrength * 0.3);
        gradedColor *= (1.0 - rainStrength * 0.2);
    }
    
    // ========================================================================
    // GAMMA CORRECTION
    // ========================================================================
    
    vec3 finalColor = apply_gamma(gradedColor, 2.2);
    
    // ========================================================================
    // DEBUG VISUALIZATION
    // ========================================================================
    
    #ifdef DEBUG_AO
    finalColor = vec3(texture(colortex2, uv).a);
    #endif
    
    #ifdef DEBUG_SHADOWS
    finalColor = vec3(texture(shadowtex0, vec3(uv, 0.5)).r);
    #endif
    
    #ifdef DEBUG_NORMALS
    finalColor = texture(colortex1, uv).rgb;
    #endif
    
    // ========================================================================
    // OUTPUT
    // ========================================================================
    
    fragColor = vec4(finalColor, 1.0);
}
