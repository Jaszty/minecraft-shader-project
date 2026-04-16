// Photon Shaderpack - TAA Jitter Library
// Temporal Anti-Aliasing with Halton sequence jitter patterns
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#ifndef PHOTON_TAA_JITTER_GLSL
#define PHOTON_TAA_JITTER_GLSL

#include "lib/math.glsl"

// ============================================================================
// HALTON SEQUENCE GENERATION
// Low-discrepancy sequence for sample distribution
// ============================================================================

/**
 * Generate van der Corput sequence (1D Halton)
 */
float van_der_corput(int n, int base) {
    float result = 0.0;
    float f = 1.0;
    int i = n;
    
    while (i > 0) {
        f /= float(base);
        result += f * float(i % base);
        i /= base;
    }
    
    return result;
}

/**
 * Generate Halton sequence value (2D)
 */
vec2 halton_sequence_2d(int index) {
    return vec2(
        van_der_corput(index, 2),
        van_der_corput(index, 3)
    );
}

/**
 * Generate Halton sequence value (3D)
 */
vec3 halton_sequence_3d(int index) {
    return vec3(
        van_der_corput(index, 2),
        van_der_corput(index, 3),
        van_der_corput(index, 5)
    );
}

// ============================================================================
// JITTER OFFSET GENERATION
// ============================================================================

/**
 * Generate TAA jitter offset using Halton sequence
 * Returns offset in UV space (-0.5 to 0.5 range)
 */
vec2 generate_taa_jitter_halton(int frameIndex, vec2 viewportSize) {
    // Get Halton sequence values
    vec2 halton = halton_sequence_2d(frameIndex);
    
    // Center the jitter
    vec2 jitter = halton - 0.5;
    
    // Scale by pixel size
    vec2 pixelOffset = jitter / viewportSize;
    
    return pixelOffset;
}

/**
 * Generate TAA jitter with rotated grid pattern
 * Better distribution than pure Halton
 */
vec2 generate_taa_jitter_rotated(int frameIndex, vec2 viewportSize) {
    // 8x8 rotated grid pattern
    const vec2 jitterPattern[8] = vec2[](
        vec2(-0.125, -0.125),
        vec2(0.125, 0.125),
        vec2(-0.375, 0.375),
        vec2(0.375, -0.375),
        vec2(0.625, 0.625),
        vec2(-0.625, -0.625),
        vec2(0.875, -0.875),
        vec2(-0.875, 0.875)
    );
    
    int patternIndex = frameIndex % 8;
    vec2 jitter = jitterPattern[patternIndex];
    
    // Add Halton-based sub-pixel variation
    vec2 halton = halton_sequence_2d(frameIndex / 8);
    jitter += (halton - 0.5) * 0.25;
    
    return jitter / viewportSize;
}

/**
 * Uniform random jitter (fallback)
 */
vec2 generate_taa_jitter_random(int frameIndex, vec2 viewportSize) {
    float randomValue = hash(float(frameIndex));
    vec2 jitter = vec2(randomValue, hash(randomValue * 17.0)) - 0.5;
    return jitter / viewportSize;
}

// ============================================================================
// TAA SAMPLE PATTERNS
// ============================================================================

/**
 * 4x4 Bayer matrix for dithering
 */
const float bayer4x4[16] = float[](
    0.0/16.0,  8.0/16.0,  2.0/16.0, 10.0/16.0,
    12.0/16.0, 4.0/16.0, 14.0/16.0,  6.0/16.0,
    3.0/16.0, 11.0/16.0,  1.0/16.0,  9.0/16.0,
    15.0/16.0, 7.0/16.0, 13.0/16.0,  5.0/16.0
);

/**
 * Get Bayer dither value for position
 */
float get_bayer_dither(vec2 fragCoord, int frameIndex) {
    ivec2 bayerCoord = ivec2(fragCoord) % 4;
    int index = bayerCoord.x + bayerCoord.y * 4;
    return bayer4x4[index];
}

/**
 * 8-sample TAA pattern (optimized)
 */
const vec2 taa_pattern_8[8] = vec2[](
    vec2(0.125, 0.125),
    vec2(-0.125, -0.125),
    vec2(0.375, -0.375),
    vec2(-0.375, 0.375),
    vec2(0.625, 0.625),
    vec2(-0.625, -0.625),
    vec2(0.875, -0.875),
    vec2(-0.875, 0.875)
);

/**
 * Get TAA sample offset from pattern
 */
vec2 get_taa_sample_offset(int sampleIndex, vec2 viewportSize) {
    return taa_pattern_8[sampleIndex % 8] / viewportSize;
}

// ============================================================================
// TEMPORAL REPROJECTION
// ============================================================================

/**
 * Reproject previous frame's UV to current frame
 * Uses motion vectors for accurate temporal alignment
 */
vec2 reproject_uv(vec2 currentUv, vec2 motionVector) {
    return currentUv - motionVector;
}

/**
 * Reproject using view/projection matrices
 * More accurate but requires more data
 */
vec2 reproject_position(vec3 worldPos, 
                        mat4 currentViewProj, mat4 previousViewProj,
                        vec2 viewportSize) {
    // Project to previous frame's clip space
    vec4 previousClip = previousViewProj * vec4(worldPos, 1.0);
    vec2 previousNdc = previousClip.xy / previousClip.w;
    vec2 previousUv = previousNdc * 0.5 + 0.5;
    
    return previousUv;
}

// ============================================================================
// TEMPORAL FILTERING
// ============================================================================

/**
 * Simple exponential moving average for TAA
 */
vec3 taa_blend_simple(vec3 currentColor, vec3 previousColor, float blendWeight) {
    return mix(previousColor, currentColor, blendWeight);
}

/**
 * TAA blend with color clipping (Variance Clip)
 * Prevents ghosting by clamping to neighborhood range
 */
vec3 taa_blend_variance_clip(vec3 currentColor, vec3 previousColor,
                              sampler2D colorTexture, vec2 uv,
                              float blendWeight) {
    // Get neighborhood bounds
    vec2 texelSize = 1.0 / vec2(textureSize(colorTexture, 0));
    
    vec3 minColor = currentColor;
    vec3 maxColor = currentColor;
    
    // Check 4 neighbors
    vec2 offsets[4] = vec2[](
        vec2(texelSize.x, 0.0),
        vec2(-texelSize.x, 0.0),
        vec2(0.0, texelSize.y),
        vec2(0.0, -texelSize.y)
    );
    
    for (int i = 0; i < 4; i++) {
        vec3 neighborColor = texture(colorTexture, uv + offsets[i]).rgb;
        minColor = min(minColor, neighborColor);
        maxColor = max(maxColor, neighborColor);
    }
    
    // Blend with previous frame
    vec3 blended = taa_blend_simple(currentColor, previousColor, blendWeight);
    
    // Clamp to neighborhood range
    return clamp(blended, minColor, maxColor);
}

/**
 * TAA with adaptive blend weight based on motion
 */
vec3 taa_blend_adaptive(vec3 currentColor, vec3 previousColor,
                        float motionMagnitude, float baseBlendWeight) {
    // Reduce blend weight for high motion to reduce ghosting
    float motionFactor = exp(-motionMagnitude * 10.0);
    float adaptiveWeight = baseBlendWeight * motionFactor;
    
    return taa_blend_simple(currentColor, previousColor, adaptiveWeight);
}

/**
 * Neighborhood clamping with RGB max/min
 */
vec3 neighborhood_clamp(vec3 color, sampler2D colorTexture, vec2 uv) {
    vec2 texelSize = 1.0 / vec2(textureSize(colorTexture, 0));
    
    vec3 minColor = color;
    vec3 maxColor = color;
    
    // 3x3 neighborhood
    for (int x = -1; x <= 1; x++) {
        for (int y = -1; y <= 1; y++) {
            vec2 offset = vec2(float(x), float(y)) * texelSize;
            vec3 neighborColor = texture(colorTexture, uv + offset).rgb;
            minColor = min(minColor, neighborColor);
            maxColor = max(maxColor, neighborColor);
        }
    }
    
    return clamp(color, minColor, maxColor);
}

// ============================================================================
// MOTION VECTOR UTILITIES
// ============================================================================

/**
 * Calculate motion vector from positions
 */
vec2 calculate_motion_vector(vec3 currentPos, vec3 previousPos,
                              mat4 currentViewProj, mat4 previousViewProj,
                              vec2 viewportSize) {
    // Project to clip space
    vec4 currentClip = currentViewProj * vec4(currentPos, 1.0);
    vec4 previousClip = previousViewProj * vec4(previousPos, 1.0);
    
    // Convert to NDC
    vec2 currentNdc = currentClip.xy / currentClip.w;
    vec2 previousNdc = previousClip.xy / previousClip.w;
    
    // Convert to UV
    vec2 currentUv = currentNdc * 0.5 + 0.5;
    vec2 previousUv = previousNdc * 0.5 + 0.5;
    
    // Motion vector
    return currentUv - previousUv;
}

/**
 * Calculate motion vector magnitude for adaptive blending
 */
float motion_magnitude(vec2 motionVector, vec2 viewportSize) {
    return length(motionVector * viewportSize);
}

// ============================================================================
// TAA QUALITY PRESETS
// ============================================================================

/**
 * Low quality TAA settings
 */
struct TAASettingsLow {
    int samples;          // 4 samples
    float blendWeight;    // 0.5
    bool useVarianceClip; // false
};

/**
 * Medium quality TAA settings
 */
struct TAASettingsMedium {
    int samples;          // 8 samples
    float blendWeight;    // 0.7
    bool useVarianceClip; // true
};

/**
 * High quality TAA settings
 */
struct TAASettingsHigh {
    int samples;          // 16 samples
    float blendWeight;    // 0.9
    bool useVarianceClip; // true
};

/**
 * Get default TAA settings for quality level
 */
TAASettingsMedium get_taa_settings_medium() {
    TAASettingsMedium settings;
    settings.samples = 8;
    settings.blendWeight = 0.7;
    settings.useVarianceClip = true;
    return settings;
}

#endif // PHOTON_TAA_JITTER_GLSL
