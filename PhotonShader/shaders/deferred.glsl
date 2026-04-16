// Photon Shaderpack - Deferred Lighting Pass
// Additional deferred lighting calculations for point lights and advanced effects
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#version 460 compatibility

#define PHASE_DEFERRED

#include "lib/math.glsl"
#include "lib/lighting_utils.glsl"
#include "lib/ssbo.glsl"

// ============================================================================
// UNIFORMS FROM MINECRAFT/IRIS
// ============================================================================

uniform int frameCounter;
uniform vec3 cameraPosition;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;

uniform float viewWidth;
uniform float viewHeight;
uniform float farPlane;

uniform sampler2D colortex0; // Albedo
uniform sampler2D colortex1; // Normal + Material
uniform sampler2D colortex2; // Emission + AO
uniform sampler2D colortex3; // Depth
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
// RECONSTRUCT POSITION
// ============================================================================

vec3 reconstruct_view_position(vec2 uv, float depth) {
    vec4 clipPos = vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
    vec4 viewPos = gbufferProjectionInverse * clipPos;
    return viewPos.xyz / viewPos.w;
}

// ============================================================================
// POINT LIGHT CALCULATION
// ============================================================================

/**
 * Calculate contribution from a single point light
 */
vec3 calculate_point_light(vec3 worldPos, vec3 N, vec3 V, 
                           vec3 albedo, float roughness, float metallic,
                           vec3 lightPos, vec3 lightColor, float lightRadius) {
    vec3 L = normalize(lightPos - worldPos);
    float distanceToLight = length(lightPos - worldPos);
    
    // Light attenuation
    float attenuation = attenuation_physical(distanceToLight, lightRadius);
    
    if (attenuation < 0.01) return vec3(0.0);
    
    // PBR lighting
    vec3 halfVector = normalize(L + V);
    
    // Fresnel
    vec3 F0 = mix(F_DIELECTRIC, albedo, metallic);
    vec3 F = fresnel_schlick_roughness(max(dot(halfVector, V), 0.0), F0, roughness);
    
    // NDF
    float D = distribution_ggx(N, halfVector, roughness);
    
    // Geometry
    float G = geometry_smith(N, V, L, roughness);
    
    // Specular
    vec3 specular = (D * G * F) / (4.0 * max(dot(N, V), 0.0) * max(dot(N, L), 0.0) + 1e-5);
    
    // Diffuse (energy conserved)
    vec3 diffuse = albedo * (1.0 - F) * INV_PI;
    
    // Final lighting
    vec3 result = (diffuse + specular) * lightColor * attenuation;
    
    return result * max(dot(N, L), 0.0);
}

// ============================================================================
// MAIN DEFERRED PASS
// ============================================================================

void main() {
    vec2 uv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    
    // Sample gbuffer
    vec4 albedoData = texture(colortex0, uv);
    vec4 normalData = texture(colortex1, uv);
    vec4 emissionData = texture(colortex2, uv);
    vec4 depthData = texture(colortex3, uv);
    
    vec3 albedo = albedoData.rgb;
    vec3 N = normalData.rgb;
    vec3 emission = emissionData.rgb;
    float depth = depthData.z;
    
    // Skip sky
    if (depth >= 1.0) {
        fragColor = vec4(albedo, 1.0);
        return;
    }
    
    // Reconstruct position
    vec3 viewPos = reconstruct_view_position(uv, depth);
    vec3 worldPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    
    // Extract material properties
    float roughness = normalData.a / 0.9;
    float metallic = fract(normalData.a * 100.0) / 9.0;
    
    // View direction
    vec3 V = normalize(-viewPos);
    
    // ========================================================================
    // ADDITIONAL LIGHTING (Point lights, etc.)
    // ========================================================================
    
    vec3 additionalLighting = vec3(0.0);
    
    // Example: Add point lights here
    // In a full implementation, this would iterate through a light buffer
    
    // Torch-like point light example
    /*
    vec3 torchPos = worldPos + vec3(5.0, 2.0, 5.0);
    vec3 torchColor = vec3(1.0, 0.8, 0.5);
    float torchRadius = 8.0;
    
    additionalLighting += calculate_point_light(
        worldPos, N, V, albedo, roughness, metallic,
        torchPos, torchColor, torchRadius
    );
    */
    
    // ========================================================================
    // SCREEN SPACE REFLECTIONS (Basic)
    // ========================================================================
    
    #ifdef ENABLE_SSR
    vec3 R = reflect(-V, N);
    
    // Simple SSR ray march (very simplified)
    float ssrDistance = 0.0;
    vec3 ssrPos = worldPos;
    const float ssrStep = 0.5;
    const int ssrSteps = 32;
    
    for (int i = 0; i < ssrSteps; i++) {
        ssrPos += R * ssrStep;
        ssrDistance += ssrStep;
        
        // Project to screen space
        vec4 ssrClip = gbufferProjectionInverse * vec4(ssrPos - cameraPosition, 1.0);
        vec2 ssrUv = ssrClip.xy / ssrClip.w * 0.5 + 0.5;
        
        if (ssrUv.x < 0.0 || ssrUv.x > 1.0 || ssrUv.y < 0.0 || ssrUv.y > 1.0) {
            break;
        }
        
        float ssrDepth = texture(depthtex0, ssrUv).r;
        vec3 ssrViewPos = reconstruct_view_position(ssrUv, ssrDepth);
        
        if (length(ssrViewPos) < length(ssrPos - cameraPosition)) {
            // Hit something
            vec3 reflectedColor = texture(colortex0, ssrUv).rgb;
            
            // Fresnel-based blend
            float fresnel = pow(1.0 - max(dot(N, -V), 0.0), 5.0);
            additionalLighting += reflectedColor * fresnel * (1.0 - roughness);
            break;
        }
    }
    #endif
    
    // ========================================================================
    // OUTPUT
    // ========================================================================
    
    fragColor = vec4(additionalLighting, 1.0);
}
