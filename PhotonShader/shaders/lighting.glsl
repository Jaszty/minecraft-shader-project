// Photon Shaderpack - Dedicated Lighting Pass
// Separate pass for complex lighting calculations
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#version 460 compatibility

#define PHASE_LIGHTING

#include "lib/math.glsl"
#include "lib/lighting_utils.glsl"
#include "lib/shadows.glsl"
#include "lib/ssbo.glsl"

// ============================================================================
// UNIFORMS FROM MINECRAFT/IRIS
// ============================================================================

uniform int frameCounter;
uniform vec3 cameraPosition;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;

uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float viewWidth;
uniform float viewHeight;
uniform float farPlane;
uniform int worldTime;

uniform sampler2D colortex0; // Albedo
uniform sampler2D colortex1; // Normal + Material
uniform sampler2D colortex2; // Emission + AO
uniform sampler2D colortex3; // Depth
uniform sampler2DShadow shadowtex0;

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
// SKY COLOR UTILITIES
// ============================================================================

vec3 get_sky_color() {
    float sunHeight = sunPosition.y;
    
    if (sunHeight > 0.3) {
        return vec3(0.5, 0.7, 1.0);
    } else if (sunHeight > 0.0) {
        float t = smooth_step(0.0, 0.3, sunHeight);
        return mix(vec3(1.0, 0.5, 0.3), vec3(0.5, 0.7, 1.0), t);
    } else if (sunHeight > -0.3) {
        float t = smooth_step(-0.3, 0.0, sunHeight);
        return mix(vec3(0.05, 0.05, 0.15), vec3(1.0, 0.5, 0.3), t);
    } else {
        return vec3(0.05, 0.05, 0.15);
    }
}

// ============================================================================
// MAIN LIGHTING CALCULATION
// ============================================================================

void main() {
    vec2 uv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    
    // Sample gbuffer data
    vec4 albedoData = texture(colortex0, uv);
    vec4 normalData = texture(colortex1, uv);
    vec4 emissionData = texture(colortex2, uv);
    vec4 depthData = texture(colortex3, uv);
    
    vec3 albedo = albedoData.rgb;
    vec3 N = normalData.rgb;
    vec3 emission = emissionData.rgb;
    float ao = emissionData.a;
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
    // SUN/MOON LIGHTING
    // ========================================================================
    
    float sunHeight = sunPosition.y;
    bool isDay = sunHeight > 0.0;
    
    vec3 lightDir = normalize(isDay ? sunPosition : moonPosition);
    vec3 lightColor = isDay ? vec3(1.0, 0.95, 0.8) : vec3(0.7, 0.8, 1.0);
    
    // Sunset/sunrise color adjustment
    if (!isDay && sunHeight > -0.3) {
        lightColor = mix(lightColor, vec3(1.0, 0.5, 0.2), 1.0 - abs(sunHeight) / 0.3);
    }
    
    // ========================================================================
    // SHADOW CALCULATION
    // ========================================================================
    
    float shadow = 1.0;
    
    // Transform to shadow space
    vec4 shadowCoord = vec4(uv, depth, 1.0);
    
    // Sample shadow map with PCF
    shadow = shadow_pcf_3x3(shadowtex0, shadowCoord, 0.0001);
    
    // Slope-dependent bias fix
    float NdotL = max(dot(N, lightDir), 0.0);
    if (NdotL < 0.5) {
        shadow = mix(shadow, 1.0, (0.5 - NdotL) * 0.5);
    }
    
    // ========================================================================
    // PBR LIGHTING CALCULATION
    // ========================================================================
    
    vec3 finalColor = vec3(0.0);
    
    // Ambient term
    vec3 skyColor = get_sky_color();
    vec3 ambientColor = skyColor * 0.3 * ao;
    finalColor += ambientColor * albedo;
    
    // Direct lighting
    if (NdotL > 0.0) {
        // Half vector
        vec3 H = normalize(lightDir + V);
        
        // Fresnel
        vec3 F0 = mix(F_DIELECTRIC, albedo, metallic);
        vec3 F = fresnel_schlick_roughness(max(dot(H, V), 0.0), F0, roughness);
        
        // NDF (GGX)
        float D = distribution_ggx(N, H, roughness);
        
        // Geometry (Smith)
        float G = geometry_smith(N, V, lightDir, roughness);
        
        // Specular BRDF
        vec3 specular = (D * G * F) / (4.0 * max(dot(N, V), 0.0) * NdotL + 1e-5);
        
        // Diffuse (energy conserved)
        vec3 diffuse = albedo * (1.0 - F) * INV_PI;
        
        // Combine with shadow
        finalColor += (diffuse + specular) * lightColor * shadow * NdotL;
    }
    
    // Add emission
    finalColor += emission;
    
    // ========================================================================
    // FAKE GLOBAL ILLUMINATION
    // ========================================================================
    
    #ifdef ENABLE_FAKE_GI
    vec3 giColor = fake_gi_photon(N, V, albedo, roughness, metallic, 
                                   skyColor, ambientColor);
    finalColor += giColor * 0.25 * ao;
    #endif
    
    // ========================================================================
    // OUTPUT
    // ========================================================================
    
    fragColor = vec4(finalColor, 1.0);
}
