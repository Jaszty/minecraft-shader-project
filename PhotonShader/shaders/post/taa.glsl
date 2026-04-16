// Photon Shaderpack - TAA (Temporal Anti-Aliasing) Pass
// Temporal anti-aliasing with Halton sequence jitter and variance clipping
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#version 460 compatibility

#define PHASE_TAA

#include "lib/math.glsl"
#include "lib/taa_jitter.glsl"

// ============================================================================
// UNIFORMS
// ============================================================================

uniform int frameCounter;
uniform float viewWidth;
uniform float viewHeight;

uniform sampler2D colortex0;      // Current frame
uniform sampler2D colortex1;      // Previous frame (history)
uniform sampler2D depthtex0;      // Depth buffer
uniform sampler2D motionVectors;  // Motion vectors

// ============================================================================
// OUTPUT
// ============================================================================

out vec4 fragColor;

// ============================================================================
// VARYINGS
// ============================================================================

in vec2 fTexCoord;

// ============================================================================
// NEIGHBORHOOD CLAMPING
// ============================================================================

vec3 neighborhood_clamp(vec3 center, sampler2D tex, vec2 uv) {
    vec2 texelSize = 1.0 / vec2(textureSize(tex, 0));
    
    vec3 minColor = center;
    vec3 maxColor = center;
    
    // Check 8 neighbors in 3x3 grid
    for (int x = -1; x <= 1; x++) {
        for (int y = -1; y <= 1; y++) {
            if (x == 0 && y == 0) continue;
            
            vec2 offset = vec2(float(x), float(y)) * texelSize;
            vec3 neighbor = texture(tex, uv + offset).rgb;
            
            minColor = min(minColor, neighbor);
            maxColor = max(maxColor, neighbor);
        }
    }
    
    return clamp(center, minColor, maxColor);
}

// ============================================================================
// MOTION VECTOR REPROJECTION
// ============================================================================

vec2 reproject_with_motion(vec2 uv, sampler2D motionTex) {
    vec2 motion = texture(motionTex, uv).rg;
    return uv - motion;
}

// ============================================================================
// TEMPORAL BLENDING
// ============================================================================

float calculate_blend_weight(vec2 motionMagnitude) {
    // Reduce blend weight for high motion to prevent ghosting
    float motionFactor = exp(-length(motionMagnitude) * 5.0);
    return 0.9 * motionFactor;
}

// ============================================================================
// MAIN TAA PASS
// ============================================================================

void main() {
    vec2 uv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    
    // Sample current frame
    vec3 currentColor = texture(colortex0, uv).rgb;
    float currentDepth = texture(depthtex0, uv).r;
    
    // Skip TAA for sky
    if (currentDepth >= 1.0) {
        fragColor = vec4(currentColor, 1.0);
        return;
    }
    
    // ========================================================================
    // REPROJECT TO PREVIOUS FRAME
    // ========================================================================
    
    vec2 previousUv = reproject_with_motion(uv, motionVectors);
    
    // Clamp to screen bounds
    if (previousUv.x < 0.0 || previousUv.x > 1.0 ||
        previousUv.y < 0.0 || previousUv.y > 1.0) {
        fragColor = vec4(currentColor, 1.0);
        return;
    }
    
    // Sample previous frame
    vec3 previousColor = texture(colortex1, previousUv).rgb;
    float previousDepth = texture(depthtex0, previousUv).r;
    
    // ========================================================================
    // DEPTH CHECK
    // ========================================================================
    
    // Discard history if depth changed significantly (occlusion)
    float depthDiff = abs(currentDepth - previousDepth);
    if (depthDiff > 0.01) {
        fragColor = vec4(currentColor, 1.0);
        return;
    }
    
    // ========================================================================
    // VARIANCE CLIPPING
    // ========================================================================
    
    // Clip previous color to current frame's neighborhood
    vec3 clippedPrevious = neighborhood_clamp(previousColor, colortex0, uv);
    
    // Also clip current color
    vec3 clippedCurrent = neighborhood_clamp(currentColor, colortex0, uv);
    
    // ========================================================================
    // TEMPORAL BLEND
    // ========================================================================
    
    // Calculate motion magnitude for adaptive blending
    vec2 motionMagnitude = uv - previousUv;
    float blendWeight = calculate_blend_weight(motionMagnitude);
    
    // Blend current and previous frames
    vec3 blendedColor = mix(clippedPrevious, clippedCurrent, blendWeight);
    
    // ========================================================================
    // FEEDBACK LOOP CORRECTION
    // ========================================================================
    
    // Reduce accumulation to prevent excessive blurring
    #ifdef TAA_SHARPENING
    float sharpenAmount = 0.1;
    vec3 sharpenedColor = blendedColor + (clippedCurrent - blendedColor) * sharpenAmount;
    blendedColor = sharpenedColor;
    #endif
    
    // ========================================================================
    // OUTPUT
    // ========================================================================
    
    fragColor = vec4(blendedColor, 1.0);
}
