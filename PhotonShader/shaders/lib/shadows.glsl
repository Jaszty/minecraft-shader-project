// Photon Shaderpack - Shadow Utilities Library
// Shadow mapping with PCF, PCSS, and cascaded shadow maps
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#ifndef PHOTON_SHADOWS_GLSL
#define PHOTON_SHADOWS_GLSL

#include "lib/math.glsl"

// ============================================================================
// SHADOW CONSTANTS
// ============================================================================

const float SHADOW_BIAS_BASE = 0.0001;
const float SHADOW_EPSILON = 1e-5;

// ============================================================================
// DECODE SHADOW MAP DEPTH
// ============================================================================

/**
 * Decode depth from shadow map (R format)
 */
float decode_shadow_depth(vec4 shadowColor) {
    return shadowColor.r;
}

// ============================================================================
// PERSPECTIVE DIVISION HELPERS
// ============================================================================

/**
 * Convert from clip space to UV coordinates for shadow sampling
 */
vec3 shadow_uv_from_clip(vec4 clipPos) {
    vec3 ndc = clipPos.xyz / clipPos.w;
    return ndc * 0.5 + 0.5;
}

// ============================================================================
// BASIC SHADOW TESTING
// ============================================================================

/**
 * Simple point-in-shadow test
 * Returns 1.0 if lit, 0.0 if in shadow
 */
float shadow_test_point(sampler2DShadow shadowMap, vec3 shadowCoord) {
    // Check bounds
    if (shadowCoord.x < 0.0 || shadowCoord.x > 1.0 ||
        shadowCoord.y < 0.0 || shadowCoord.y > 1.0 ||
        shadowCoord.z < 0.0 || shadowCoord.z > 1.0) {
        return 1.0; // Outside shadow map = lit
    }
    
    // Compare depth
    return texture(shadowMap, shadowCoord).r;
}

// ============================================================================
// PERCENTAGE CLOSER FILTERING (PCF)
// Soft shadows by filtering multiple samples
// ============================================================================

/**
 * PCF 3x3 filter
 * Good balance of quality and performance
 */
float shadow_pcf_3x3(sampler2DShadow shadowMap, vec3 shadowCoord, float bias) {
    vec2 texelSize = vec2(1.0) / textureSize(shadowMap, 0).xy;
    
    float visibility = 0.0;
    
    // 3x3 kernel
    for (int x = -1; x <= 1; x++) {
        for (int y = -1; y <= 1; y++) {
            vec2 offset = vec2(float(x), float(y)) * texelSize;
            vec3 sampleCoord = shadowCoord + vec3(offset, 0.0);
            
            // Apply bias to prevent shadow acne
            sampleCoord.z -= bias;
            
            visibility += texture(shadowMap, sampleCoord).r;
        }
    }
    
    return visibility / 9.0;
}

/**
 * PCF 5x5 filter
 * Higher quality soft shadows
 */
float shadow_pcf_5x5(sampler2DShadow shadowMap, vec3 shadowCoord, float bias) {
    vec2 texelSize = vec2(1.0) / textureSize(shadowMap, 0).xy;
    
    float visibility = 0.0;
    
    // 5x5 kernel with Gaussian-like weights
    const int range = 2;
    const float weights[5] = float[](0.0625, 0.125, 0.1875, 0.125, 0.0625);
    
    for (int x = -range; x <= range; x++) {
        for (int y = -range; y <= range; y++) {
            vec2 offset = vec2(float(x), float(y)) * texelSize;
            vec3 sampleCoord = shadowCoord + vec3(offset, 0.0);
            sampleCoord.z -= bias;
            
            float weight = weights[x + 2] * weights[y + 2];
            visibility += texture(shadowMap, sampleCoord).r * weight;
        }
    }
    
    return visibility;
}

/**
 * PCF with variable kernel size based on distance
 * Simulates penumbra growth
 */
float shadow_pcf_variable(sampler2DShadow shadowMap, vec3 shadowCoord, 
                          float bias, float receiverDistance) {
    vec2 texelSize = vec2(1.0) / textureSize(shadowMap, 0).xy;
    
    // Kernel size grows with distance
    float kernelSize = 1.0 + receiverDistance * 0.5;
    int range = int(clamp(kernelSize, 1.0, 3.0));
    
    float visibility = 0.0;
    float totalWeight = 0.0;
    
    for (int x = -range; x <= range; x++) {
        for (int y = -range; y <= range; y++) {
            vec2 offset = vec2(float(x), float(y)) * texelSize;
            vec3 sampleCoord = shadowCoord + vec3(offset, 0.0);
            sampleCoord.z -= bias;
            
            // Box filter weight
            float weight = 1.0;
            visibility += texture(shadowMap, sampleCoord).r * weight;
            totalWeight += weight;
        }
    }
    
    return visibility / totalWeight;
}

// ============================================================================
// PERCENTAGE CLOSER SOFT SHADOWS (PCSS)
// Physically-based soft shadows with realistic penumbra
// ============================================================================

/**
 * Find average blocker depth in the penumbra region
 */
float pcss_find_blocker_depth(sampler2DShadow shadowMap, vec3 shadowCoord, 
                               float lightWidth, float bias) {
    vec2 texelSize = vec2(1.0) / textureSize(shadowMap, 0).xy;
    
    // Search region size based on light width and depth
    float searchRegionSize = lightWidth * shadowCoord.z;
    int numSamples = 16;
    
    float blockersDepth = 0.0;
    float numBlockers = 0.0;
    
    // Poisson disk sampling pattern (simplified)
    const vec2 poissonDisk[16] = vec2[](
        vec2(-0.94201624, -0.39906216),
        vec2(0.94558609, -0.76890725),
        vec2(-0.09418410, -0.92938870),
        vec2(0.34495938, 0.29387760),
        vec2(-0.91588581, 0.45771432),
        vec2(-0.81544232, -0.87912464),
        vec2(-0.38277543, 0.27676845),
        vec2(0.97484396, 0.75648379),
        vec2(0.31382689, 0.02001392),
        vec2(-0.43960884, -0.15111187),
        vec2(0.27971344, -0.96279680),
        vec2(-0.48945434, -0.60422370),
        vec2(0.58319559, -0.00473105),
        vec2(0.84670220, 0.52135820),
        vec2(-0.74425505, 0.04588569),
        vec2(-0.85713880, -0.46765943)
    );
    
    for (int i = 0; i < numSamples; i++) {
        vec2 offset = poissonDisk[i] * searchRegionSize * texelSize;
        vec3 sampleCoord = shadowCoord + vec3(offset, 0.0);
        
        if (sampleCoord.x >= 0.0 && sampleCoord.x <= 1.0 &&
            sampleCoord.y >= 0.0 && sampleCoord.y <= 1.0) {
            
            float blockerDepth = texture(shadowMap, sampleCoord.xy).r;
            
            // If blocker is closer than current fragment
            if (blockerDepth < shadowCoord.z - bias) {
                blockersDepth += blockerDepth;
                numBlockers++;
            }
        }
    }
    
    if (numBlockers > 0.0) {
        return blockersDepth / numBlockers;
    }
    
    return -1.0; // No blockers found
}

/**
 * Calculate penumbra size based on blocker depth
 */
float pcss_calculate_penumbra_size(float blockerDepth, float receiverDepth, 
                                    float lightWidth) {
    if (blockerDepth < 0.0) return 0.0;
    
    // Penumbra grows linearly with distance between blocker and receiver
    float penumbraSize = (receiverDepth - blockerDepth) * lightWidth / blockerDepth;
    
    return penumbraSize;
}

/**
 * Full PCSS shadow calculation
 */
float shadow_pcss(sampler2DShadow shadowMap, vec3 shadowCoord, 
                  float lightWidth, float bias) {
    // Step 1: Find blocker depth
    float blockerDepth = pcss_find_blocker_depth(shadowMap, shadowCoord, 
                                                  lightWidth, bias);
    
    // If no blockers, fully lit
    if (blockerDepth < 0.0) return 1.0;
    
    // Step 2: Calculate penumbra size
    float penumbraSize = pcss_calculate_penumbra_size(blockerDepth, 
                                                       shadowCoord.z, lightWidth);
    
    // Step 3: Filter with variable kernel
    vec2 texelSize = vec2(1.0) / textureSize(shadowMap, 0).xy;
    float kernelSize = penumbraSize * 50.0; // Scale factor for screen space
    
    int range = int(clamp(kernelSize, 1.0, 5.0));
    
    float visibility = 0.0;
    float totalWeight = 0.0;
    
    for (int x = -range; x <= range; x++) {
        for (int y = -range; y <= range; y++) {
            vec2 offset = vec2(float(x), float(y)) * texelSize;
            vec3 sampleCoord = shadowCoord + vec3(offset, 0.0);
            sampleCoord.z -= bias;
            
            visibility += texture(shadowMap, sampleCoord).r;
            totalWeight += 1.0;
        }
    }
    
    return visibility / totalWeight;
}

// ============================================================================
// CASCADED SHADOW MAPS (CSM)
// Multiple shadow maps for different distance ranges
// ============================================================================

/**
 * Select appropriate cascade based on fragment depth
 */
int csm_select_cascade(float fragmentDepth, vec4 cascadeDistances) {
    if (fragmentDepth < cascadeDistances.x) return 0;
    if (fragmentDepth < cascadeDistances.y) return 1;
    if (fragmentDepth < cascadeDistances.z) return 2;
    return 3;
}

/**
 * Sample from cascaded shadow maps
 */
float shadow_csm(sampler2DShadow shadowMap0, sampler2DShadow shadowMap1,
                 sampler2DShadow shadowMap2, sampler2DShadow shadowMap3,
                 vec3 shadowCoord0, vec3 shadowCoord1,
                 vec3 shadowCoord2, vec3 shadowCoord3,
                 float fragmentDepth, vec4 cascadeDistances,
                 float bias, int pcfSamples) {
    
    int cascade = csm_select_cascade(fragmentDepth, cascadeDistances);
    
    float visibility;
    
    switch (cascade) {
        case 0:
            if (pcfSamples == 3) {
                visibility = shadow_pcf_3x3(shadowMap0, shadowCoord0, bias);
            } else if (pcfSamples == 5) {
                visibility = shadow_pcf_5x5(shadowMap0, shadowCoord0, bias);
            } else {
                visibility = shadow_test_point(shadowMap0, shadowCoord0);
            }
            break;
        case 1:
            if (pcfSamples == 3) {
                visibility = shadow_pcf_3x3(shadowMap1, shadowCoord1, bias);
            } else if (pcfSamples == 5) {
                visibility = shadow_pcf_5x5(shadowMap1, shadowCoord1, bias);
            } else {
                visibility = shadow_test_point(shadowMap1, shadowCoord1);
            }
            break;
        case 2:
            if (pcfSamples == 3) {
                visibility = shadow_pcf_3x3(shadowMap2, shadowCoord2, bias);
            } else if (pcfSamples == 5) {
                visibility = shadow_pcf_5x5(shadowMap2, shadowCoord2, bias);
            } else {
                visibility = shadow_test_point(shadowMap2, shadowCoord2);
            }
            break;
        default:
            if (pcfSamples == 3) {
                visibility = shadow_pcf_3x3(shadowMap3, shadowCoord3, bias);
            } else if (pcfSamples == 5) {
                visibility = shadow_pcf_5x5(shadowMap3, shadowCoord3, bias);
            } else {
                visibility = shadow_test_point(shadowMap3, shadowCoord3);
            }
            break;
    }
    
    return visibility;
}

// ============================================================================
// SHADOW BIAS AND ARTIFACT FIXES
// ============================================================================

/**
 * GriAndEmin-style peter-panning fix
 * Reduces shadow detachment from surfaces
 */
float shadow_bias_slope_dependent(float baseBias, vec3 N, vec3 L) {
    float NdotL = max(dot(N, L), 0.0);
    
    // Increase bias for shallow angles
    float slopeScale = 1.0 / max(NdotL, 0.01);
    
    return baseBias * slopeScale;
}

/**
 * Normal offset bias
 * More accurate than depth bias alone
 */
vec3 normal_offset_bias(vec3 position, vec3 N, float bias) {
    return position + N * bias;
}

/**
 * Combined bias with peter-panning reduction
 */
float combined_shadow_bias(vec3 position, vec3 N, vec3 L, 
                           float baseBias, float normalOffset) {
    float slopeBias = shadow_bias_slope_dependent(baseBias, N, L);
    return slopeBias + normalOffset;
}

// ============================================================================
// CONTACT HARDENING
// Shadows get sharper near contact points
// ============================================================================

/**
 * Contact hardening approximation
 * Makes shadows sharper where objects touch the ground
 */
float contact_hardening(float shadow, float depthDifference, float threshold) {
    if (depthDifference < threshold) {
        // Near contact - sharpen shadow
        float factor = depthDifference / threshold;
        return mix(shadow, step(0.5, shadow), 1.0 - factor);
    }
    return shadow;
}

#endif // PHOTON_SHADOWS_GLSL
