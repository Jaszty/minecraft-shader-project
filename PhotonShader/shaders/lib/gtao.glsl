// Photon Shaderpack - GTAO (Ground Truth Ambient Occlusion) Library
// Screen-space ambient occlusion with horizon-based calculations
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#ifndef PHOTON_GTAO_GLSL
#define PHOTON_GTAO_GLSL

#include "lib/math.glsl"
#include "lib/noise.glsl"

// ============================================================================
// GTAO CONSTANTS
// ============================================================================

const int GTAO_SAMPLES_DEFAULT = 16;
const float GTAO_RADIUS_DEFAULT = 0.5;
const float GTAO_BIAS_DEFAULT = 0.02;

// ============================================================================
// RECONSTRUCT POSITION FROM DEPTH
// ============================================================================

/**
 * Reconstruct view-space position from depth buffer
 */
vec3 reconstruct_view_position(vec2 uv, float depth, mat4 invProjection) {
    vec4 clipPos = vec4(uv * 2.0 - 1.0, depth, 1.0);
    vec4 viewPos = invProjection * clipPos;
    return viewPos.xyz / viewPos.w;
}

/**
 * Reconstruct world-space position from depth
 */
vec3 reconstruct_world_position(vec2 uv, float depth, 
                                 mat4 invProjection, mat4 invView) {
    vec3 viewPos = reconstruct_view_position(uv, depth, invProjection);
    vec4 worldPos = invView * vec4(viewPos, 1.0);
    return worldPos.xyz;
}

// ============================================================================
// HORIZON ANGLE CALCULATION
// Core of GTAO algorithm
// ============================================================================

/**
 * Calculate the maximum horizon angle in a given direction
 * This determines how much sky is visible from this point
 */
float calculate_maximum_horizon_angle(vec3 position, vec3 normal, 
                                       vec3 direction, float radius,
                                       sampler2D depthTexture, vec2 uv,
                                       mat4 projection, mat4 view,
                                       vec2 texelSize) {
    // Tangent and bitangent for sampling directions
    vec3 tangent = normalize(cross(normal, vec3(0.0, 1.0, 0.0)));
    if (length(tangent) < 0.001) {
        tangent = normalize(cross(normal, vec3(1.0, 0.0, 0.0)));
    }
    vec3 bitangent = cross(normal, tangent);
    
    // Sample along the direction arc
    float maxAngle = 0.0;
    const int numSamples = 8;
    
    for (int i = 0; i < numSamples; i++) {
        float t = float(i) / float(numSamples);
        
        // Point on the hemisphere arc
        float angle = t * PI;
        vec3 sampleDir = tangent * cos(angle) + bitangent * sin(angle);
        sampleDir = normalize(sampleDir);
        
        // Project sample direction to screen space
        vec3 samplePos = position + sampleDir * radius;
        
        // Convert to clip space
        vec4 sampleClip = projection * view * vec4(samplePos, 1.0);
        vec2 sampleUv = sampleClip.xy / sampleClip.w * 0.5 + 0.5;
        
        // Check if within bounds
        if (sampleUv.x >= 0.0 && sampleUv.x <= 1.0 &&
            sampleUv.y >= 0.0 && sampleUv.y <= 1.0) {
            
            float sampleDepth = texture(depthTexture, sampleUv).r;
            vec3 sampledPos = reconstruct_view_position(sampleUv, sampleDepth, 
                                                         inverse(projection));
            
            // Calculate angle to sampled point
            vec3 toSample = normalize(sampledPos - position);
            float cosAngle = dot(toSample, normal);
            float angleToSample = acos(clamp(cosAngle, -1.0, 1.0));
            
            // Track maximum horizon angle
            if (dot(toSample, direction) > 0.0) {
                maxAngle = max(maxAngle, angleToSample);
            }
        }
    }
    
    return maxAngle;
}

/**
 * Simplified horizon angle using depth comparison
 * Faster approximation for real-time use
 */
float calculate_horizon_angle_fast(vec3 position, vec3 normal,
                                    vec3 direction, float radius,
                                    sampler2D depthTexture, vec2 uv,
                                    vec2 texelSize) {
    float maxAngle = 0.0;
    
    // Sample in direction
    const int samples = 4;
    for (int i = 1; i <= samples; i++) {
        float t = float(i) / float(samples);
        vec2 offset = direction.xy * t * radius * texelSize;
        vec2 sampleUv = uv + offset;
        
        if (sampleUv.x >= 0.0 && sampleUv.x <= 1.0 &&
            sampleUv.y >= 0.0 && sampleUv.y <= 1.0) {
            
            float sampleDepth = texture(depthTexture, sampleUv).r;
            float depthDiff = sampleDepth - position.z;
            
            if (depthDiff > 0.0) {
                float distance = length(offset);
                float angle = atan(depthDiff, distance);
                maxAngle = max(maxAngle, angle);
            }
        }
    }
    
    return maxAngle;
}

// ============================================================================
// AMBIENT OCCLUSION CALCULATION
// ============================================================================

/**
 * Full GTAO calculation using horizon angles
 * Based on "Ground Truth Ambient Occlusion" by Intel
 */
float ambient_occlusion_gtao(vec3 position, vec3 normal, vec2 uv,
                              sampler2D depthTexture,
                              mat4 projection, mat4 view,
                              int numSamples, float radius, float bias) {
    vec2 texelSize = 1.0 / vec2(textureSize(depthTexture, 0));
    
    // Generate sample directions using spiral pattern
    float goldenAngle = PI * (3.0 - sqrt(5.0));
    
    float totalOcclusion = 0.0;
    
    for (int i = 0; i < numSamples; i++) {
        float theta = float(i) * goldenAngle;
        vec2 dir = vec2(cos(theta), sin(theta));
        
        // Calculate horizon angles in both directions along the arc
        vec3 tangentDir = normalize(cross(normal, vec3(dir, 0.0)));
        
        float horizonAngle1 = calculate_horizon_angle_fast(
            position, normal, tangentDir, radius, 
            depthTexture, uv, texelSize);
        
        float horizonAngle2 = calculate_horizon_angle_fast(
            position, normal, -tangentDir, radius,
            depthTexture, uv, texelSize);
        
        // AO contribution from this sample
        float sampleAO = max(0.0, sin(horizonAngle1) + sin(horizonAngle2));
        totalOcclusion += sampleAO;
    }
    
    // Average and apply bias
    float ao = 1.0 - (totalOcclusion / float(numSamples));
    ao = pow(ao, 1.0 + bias);
    
    return clamp(ao, 0.0, 1.0);
}

/**
 * Optimized GTAO with fewer samples
 * Good for medium quality settings
 */
float ambient_occlusion_gtao_medium(vec3 position, vec3 normal, vec2 uv,
                                     sampler2D depthTexture,
                                     float radius, float bias) {
    return ambient_occlusion_gtao(position, normal, uv, depthTexture,
                                   mat4(1.0), mat4(1.0), 8, radius, bias);
}

/**
 * Fast GTAO approximation
 * Uses simplified horizon calculation
 */
float ambient_occlusion_gtao_fast(vec3 position, vec3 normal, vec2 uv,
                                   sampler2D depthTexture,
                                   float radius, float bias) {
    vec2 texelSize = 1.0 / vec2(textureSize(depthTexture, 0));
    
    float occlusion = 0.0;
    const int samples = 4;
    
    // Cardinal directions
    const vec2 directions[4] = vec2[](
        vec2(1.0, 0.0),
        vec2(-1.0, 0.0),
        vec2(0.0, 1.0),
        vec2(0.0, -1.0)
    );
    
    for (int i = 0; i < samples; i++) {
        vec2 dir = directions[i];
        vec2 offset = dir * radius * texelSize;
        vec2 sampleUv = uv + offset;
        
        if (sampleUv.x >= 0.0 && sampleUv.x <= 1.0 &&
            sampleUv.y >= 0.0 && sampleUv.y <= 1.0) {
            
            float sampleDepth = texture(depthTexture, sampleUv).r;
            float depthDiff = sampleDepth - position.z;
            
            if (depthDiff > 0.0) {
                float distance = length(offset);
                float angle = atan(depthDiff, max(distance, 0.001));
                occlusion += sin(angle);
            }
        }
    }
    
    float ao = 1.0 - (occlusion / float(samples));
    ao = pow(ao, 1.0 + bias);
    
    return clamp(ao, 0.0, 1.0);
}

// ============================================================================
// SSAO (Traditional Screen-Space Ambient Occlusion)
// Alternative to GTAO for lower-end hardware
// ============================================================================

/**
 * Traditional SSAO with random sampling
 */
float ambient_occlusion_ssao(vec3 position, vec3 normal, vec2 uv,
                              sampler2D depthTexture, sampler2D noiseTexture,
                              float radius, float bias) {
    vec2 texelSize = 1.0 / vec2(textureSize(depthTexture, 0));
    
    // Get random rotation from noise texture
    vec2 noiseCoord = uv * vec2(textureSize(noiseTexture, 0));
    vec3 randomVec = texture(noiseTexture, noiseCoord).xyz * 2.0 - 1.0;
    
    // Create coordinate system
    vec3 tangent = normalize(randomVec - normal * dot(randomVec, normal));
    vec3 bitangent = cross(normal, tangent);
    mat3 TBN = mat3(tangent, bitangent, normal);
    
    float occlusion = 0.0;
    const int samples = 16;
    
    for (int i = 0; i < samples; i++) {
        // Hemispherical sample pattern
        vec3 samplePos = TBN * vec3(
            cos(float(i) * 2.4) * sqrt(1.0 - sqr(float(i) / float(samples))),
            sin(float(i) * 2.4) * sqrt(1.0 - sqr(float(i) / float(samples))),
            float(i) / float(samples)
        );
        
        samplePos = position + samplePos * radius;
        
        // Project to screen space
        vec4 sampleClip = vec4(samplePos.xy, samplePos.z, 1.0);
        vec2 sampleUv = sampleClip.xy * 0.5 + 0.5;
        
        if (sampleUv.x >= 0.0 && sampleUv.x <= 1.0 &&
            sampleUv.y >= 0.0 && sampleUv.y <= 1.0) {
            
            float sampleDepth = texture(depthTexture, sampleUv).r;
            float rangeCheck = smoothstep(0.0, 1.0, radius / abs(position.z - sampleDepth));
            
            occlusion += (sampleDepth <= samplePos.z ? 1.0 : 0.0) * rangeCheck;
        }
    }
    
    return 1.0 - (occlusion / float(samples));
}

// ============================================================================
// AO POST-PROCESSING
// ============================================================================

/**
 * Blur AO map to reduce noise
 */
float bilateral_blur_ao(sampler2D aoTexture, vec2 uv, 
                         sampler2D depthTexture, float depthUv) {
    vec2 texelSize = 1.0 / vec2(textureSize(aoTexture, 0));
    
    float centerDepth = texture(depthTexture, uv).r;
    float centerAO = texture(aoTexture, uv).r;
    
    float totalWeight = 0.0;
    float blurredAO = 0.0;
    
    const int kernelSize = 2;
    
    for (int x = -kernelSize; x <= kernelSize; x++) {
        for (int y = -kernelSize; y <= kernelSize; y++) {
            vec2 offset = vec2(float(x), float(y)) * texelSize;
            vec2 sampleUv = uv + offset;
            
            float sampleDepth = texture(depthTexture, sampleUv).r;
            float sampleAO = texture(aoTexture, sampleUv).r;
            
            // Spatial weight
            float spatialWeight = exp(-length(offset) / (texelSize * 2.0));
            
            // Range weight (depth-based)
            float depthDiff = abs(sampleDepth - centerDepth);
            float rangeWeight = exp(-depthDiff / 0.01);
            
            float weight = spatialWeight * rangeWeight;
            
            blurredAO += sampleAO * weight;
            totalWeight += weight;
        }
    }
    
    return blurredAO / totalWeight;
}

/**
 * Sharpen AO for more defined occlusion
 */
float sharpen_ao(float centerAO, sampler2D aoTexture, vec2 uv, float strength) {
    vec2 texelSize = 1.0 / vec2(textureSize(aoTexture, 0));
    
    float neighborSum = 0.0;
    const int neighbors = 4;
    
    vec2 offsets[4] = vec2[](
        vec2(texelSize.x, 0.0),
        vec2(-texelSize.x, 0.0),
        vec2(0.0, texelSize.y),
        vec2(0.0, -texelSize.y)
    );
    
    for (int i = 0; i < neighbors; i++) {
        neighborSum += texture(aoTexture, uv + offsets[i]).r;
    }
    
    float avgNeighbor = neighborSum / float(neighbors);
    float sharpened = centerAO + strength * (centerAO - avgNeighbor);
    
    return clamp(sharpened, 0.0, 1.0);
}

#endif // PHOTON_GTAO_GLSL
