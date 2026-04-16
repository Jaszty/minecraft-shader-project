// Photon Shaderpack - Main Composition Pass
// Combines gbuffer data, applies lighting, AO, and prepares for post-processing
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#version 460 compatibility

#define PHASE_COMPOSITE

#include "lib/math.glsl"
#include "lib/lighting_utils.glsl"
#include "lib/shadows.glsl"
#include "lib/gtao.glsl"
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
uniform vec3 shadowAngle;
uniform float viewWidth;
uniform float viewHeight;
uniform float farPlane;
uniform int worldTime;
uniform float rainStrength;

uniform sampler2D colortex0; // Albedo
uniform sampler2D colortex1; // Normal + Material
uniform sampler2D colortex2; // Emission + AO
uniform sampler2D colortex3; // Depth
uniform sampler2DShadow shadowtex0;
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
// RECONSTRUCT POSITION FROM DEPTH
// ============================================================================

vec3 reconstruct_view_position(vec2 uv, float depth) {
    vec4 clipPos = vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
    vec4 viewPos = gbufferProjectionInverse * clipPos;
    return viewPos.xyz / viewPos.w;
}

// ============================================================================
// MAIN COMPOSITION
// ============================================================================

void main() {
    vec2 uv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    
    // ========================================================================
    // SAMPLE GBUFFERS
    // ========================================================================
    
    vec4 albedoData = texture(colortex0, uv);
    vec4 normalData = texture(colortex1, uv);
    vec4 emissionData = texture(colortex2, uv);
    vec4 depthData = texture(colortex3, uv);
    
    vec3 albedo = albedoData.rgb;
    vec3 N = normalData.rgb;
    float materialPacked = normalData.a;
    vec3 emission = emissionData.rgb;
    float aoFromGBuffer = emissionData.a;
    float depth = depthData.z;
    
    // ========================================================================
    // RECONSTRUCT POSITION
    // ========================================================================
    
    vec3 viewPos = reconstruct_view_position(uv, depth);
    vec3 worldPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    
    // ========================================================================
    // EXTRACT MATERIAL PROPERTIES
    // ========================================================================
    
    float roughness = materialPacked / 0.9;
    float metallic = fract(materialPacked * 100.0) / 9.0;
    
    // Detect water from alpha value
    bool isWater = (albedoData.a >= 0.4 && albedoData.a <= 0.6);
    bool isSky = (depth >= 1.0);
    
    // ========================================================================
    // LIGHTING CALCULATION
    // ========================================================================
    
    vec3 lightDir = normalize(sunPosition);
    vec3 viewDir = normalize(-viewPos);
    
    // Sun/moon color based on time
    float sunHeight = sunPosition.y;
    vec3 sunColor = vec3(1.0, 0.95, 0.8);
    vec3 moonColor = vec3(0.7, 0.8, 1.0);
    
    // Adjust sun color for sunset/sunrise
    if (sunHeight < 0.3 && sunHeight > 0.0) {
        sunColor = mix(sunColor, vec3(1.0, 0.5, 0.2), 1.0 - sunHeight / 0.3);
    }
    
    // Determine primary light source
    vec3 lightCol = sunHeight > 0.0 ? sunColor : moonColor;
    vec3 lightDirection = sunHeight > 0.0 ? lightDir : normalize(moonPosition);
    
    // ========================================================================
    // SHADOW CALCULATION
    // ========================================================================
    
    float shadow = 1.0;
    
    if (!isSky && !isWater) {
        // Transform to shadow space
        vec4 shadowCoord = vec4(uv, depth, 1.0);
        
        // Simple shadow test (would use CSM in full implementation)
        shadow = texture(shadowtex0, shadowCoord).r;
        
        // Apply PCF softening
        shadow = shadow_pcf_3x3(shadowtex0, shadowCoord, 0.0001);
    }
    
    // ========================================================================
    // AMBIENT OCCLUSION
    // ========================================================================
    
    float ao = aoFromGBuffer;
    
    #ifdef ENABLE_GTAO
    if (!isSky) {
        // GTAO calculation
        ao = ambient_occlusion_gtao_fast(viewPos, N, uv, depthtex0, 0.5, 0.02);
    }
    #endif
    
    // ========================================================================
    // DIFFUSE + SPECULAR LIGHTING
    // ========================================================================
    
    vec3 finalColor = vec3(0.0);
    
    if (!isSky) {
        // Ambient term
        vec3 ambientColor = skyColor * 0.3;
        finalColor += ambientColor * albedo * ao;
        
        // Direct lighting
        float NdotL = max(dot(N, lightDirection), 0.0);
        
        if (NdotL > 0.0) {
            // Diffuse
            vec3 diffuse = albedo * lightCol * NdotL * INV_PI;
            
            // Specular (Cook-Torrance)
            vec3 specular = specular_cook_torrance(N, viewDir, lightDirection, 
                                                   albedo, metallic, roughness);
            
            // Combine with shadow
            finalColor += (diffuse + specular) * shadow;
        }
        
        // Add emission
        finalColor += emission;
        
        // ====================================================================
        // FAKE GLOBAL ILLUMINATION (Photon-inspired)
        // ====================================================================
        
        #ifdef ENABLE_FAKE_GI
        vec3 giColor = fake_gi_photon(N, viewDir, albedo, roughness, metallic,
                                       skyColor, ambientColor);
        finalColor += giColor * 0.3 * ao;
        #endif
    } else {
        // Sky passthrough
        finalColor = albedo;
    }
    
    // ========================================================================
    // WATER SPECIAL HANDLING
    // ========================================================================
    
    if (isWater) {
        float fresnel = normalData.a;
        
        // Reflection factor
        vec3 reflection = reflect(-viewDir, N);
        float reflectionFactor = fresnel * shadow;
        
        // Sample reflected color (simplified - would use planar reflection)
        vec3 reflectedColor = calculate_sky_gradient(reflection, sky);
        
        // Mix water color with reflection
        finalColor = mix(albedo, reflectedColor, reflectionFactor * 0.5);
        
        // Add specular highlights
        vec3 halfVector = normalize(lightDirection - viewDir);
        float NdotH = max(dot(N, halfVector), 0.0);
        float specularHighlight = pow(NdotH, 128.0) * lightCol * shadow;
        finalColor += specularHighlight;
    }
    
    // ========================================================================
    // VOLUMETRIC FOG (Lightweight)
    // ========================================================================
    
    #ifdef ENABLE_VOLUMETRIC_FOG
    float fogDensity = 0.02;
    float dist = length(viewPos);
    float fogFactor = 1.0 - exp(-fogDensity * dist);
    
    vec3 fogColor = mix(skyColorHorizon, skyColorTop, max(0.0, viewDir.y));
    finalColor = mix(finalColor, fogColor, fogFactor * 0.5);
    #endif
    
    // ========================================================================
    // OUTPUT
    // ========================================================================
    
    fragColor = vec4(finalColor, 1.0);
}
