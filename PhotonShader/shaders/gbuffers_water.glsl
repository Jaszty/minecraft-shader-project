// Photon Shaderpack - Water GBuffer Pass
// Renders water with reflection/refraction properties
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#version 460 compatibility

#define PHASE_GBUFFERS
#define GBUFFERS_WATER

#include "lib/math.glsl"
#include "lib/ssbo.glsl"
#include "lib/noise.glsl"

// ============================================================================
// UNIFORMS FROM MINECRAFT/IRIS
// ============================================================================

uniform int frameCounter;
uniform vec3 cameraPosition;
uniform mat4 gbufferModelView;
uniform mat4 gbufferProjection;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;

uniform float viewWidth;
uniform float viewHeight;
uniform float farPlane;
uniform int worldTime;
uniform float rainStrength;

uniform sampler2D texture;
uniform sampler2D lightmap;

// ============================================================================
// OUTPUT BUFFERS
// ============================================================================

out vec4 gbufferAlbedo;
out vec4 gbufferNormal;
out vec4 gbufferEmission;
out vec4 gbufferDepth;

// ============================================================================
// VARYINGS
// ============================================================================

in vec3 fWorldPosition;
in vec3 fViewPosition;
in vec2 fTexCoord;
in vec3 fNormal;
in float fDistance;

// ============================================================================
// WATER WAVE FUNCTIONS
// ============================================================================

/**
 * Gerstner wave for realistic water surface
 */
vec3 gerstner_wave(vec2 uv, float time, float steepness, float wavelength) {
    float k = 2.0 * PI / wavelength;
    float c = sqrt(9.8 / k); // Phase velocity (deep water)
    vec2 d = normalize(vec2(1.0, 1.0)); // Wave direction
    
    float f = k * (dot(uv, d) - c * time);
    float a = steepness / k;
    
    return vec3(
        d.x * (a * cos(f)),
        d.y * (a * cos(f)),
        a * sin(f)
    );
}

/**
 * Combined water surface displacement
 */
vec3 calculate_water_displacement(vec2 uv, float time) {
    vec3 displacement = vec3(0.0);
    
    // Multiple wave layers
    displacement += gerstner_wave(uv, time, 0.15, 10.0);
    displacement += gerstner_wave(uv, time * 1.3, 0.1, 5.0);
    displacement += gerstner_wave(uv, time * 0.7, 0.05, 2.5);
    
    return displacement;
}

/**
 * Calculate water normal from displacement
 */
vec3 calculate_water_normal(vec2 uv, vec3 baseNormal, float time) {
    float epsilon = 0.01;
    
    vec3 dispCenter = calculate_water_displacement(uv, time);
    vec3 dispX = calculate_water_displacement(uv + vec2(epsilon, 0.0), time);
    vec3 dispY = calculate_water_displacement(uv + vec2(0.0, epsilon), time);
    
    vec3 tangent = normalize(vec3(epsilon, 0.0, dispX.z - dispCenter.z));
    vec3 bitangent = normalize(vec3(0.0, epsilon, dispY.z - dispCenter.z));
    
    return normalize(cross(tangent, bitangent));
}

// ============================================================================
// VERTEX SHADER
// ============================================================================

void main_vertex() {
    vec4 viewPos = gbufferModelView * gl_Vertex;
    vec4 worldPos = gbufferModelViewInverse * viewPos;
    
    fWorldPosition = worldPos.xyz;
    fViewPosition = viewPos.xyz;
    fTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    fNormal = normalize(gl_NormalMatrix * gl_Normal);
    fDistance = length(viewPos.xyz);
    
    // Apply vertex displacement for waves
    float time = float(worldTime) * 0.001;
    vec3 displacement = calculate_water_displacement(fWorldPosition.xz, time);
    
    // Modify vertex position
    gl_Position = gbufferProjection * (viewPos + vec4(displacement, 0.0));
}

// ============================================================================
// FRAGMENT SHADER
// ============================================================================

void main_fragment() {
    float time = float(worldTime) * 0.001;
    
    // ========================================================================
    // WATER NORMAL WITH WAVES
    // ========================================================================
    
    vec3 baseNormal = normalize(fNormal);
    vec3 waterNormal = calculate_water_normal(fTexCoord, baseNormal, time);
    
    // ========================================================================
    // WATER COLOR AND PROPERTIES
    // ========================================================================
    
    // Base water color (deep blue-green)
    vec3 deepWaterColor = vec3(0.02, 0.15, 0.25);
    vec3 shallowWaterColor = vec3(0.1, 0.4, 0.5);
    
    // Depth-based color interpolation
    float depthFactor = clamp(fDistance / 50.0, 0.0, 1.0);
    vec3 waterColor = mix(shallowWaterColor, deepWaterColor, depthFactor);
    
    // Lightmap influence (underwater brightness)
    vec4 lightmapSample = texture(lightmap, fTexCoord * 0.5);
    waterColor *= (lightmapSample.r * 0.5 + 0.5);
    
    // ========================================================================
    // FRESNEL EFFECT
    // ========================================================================
    
    vec3 viewDir = normalize(-fViewPosition);
    float NdotV = max(dot(waterNormal, viewDir), 0.0);
    
    // Schlick Fresnel approximation
    float fresnelBias = 0.02;
    float fresnelPower = 5.0;
    float fresnel = fresnelBias + (1.0 - fresnelBias) * pow(1.0 - NdotV, fresnelPower);
    
    // ========================================================================
    // ALBEDO OUTPUT
    // ========================================================================
    
    // Store water color with transparency flag
    // Water is semi-transparent, so we use alpha to indicate this
    gbufferAlbedo = vec4(waterColor, 0.5); // 0.5 indicates water
    
    // ========================================================================
    // NORMAL OUTPUT
    // ========================================================================
    
    // Pack water normal and material properties
    // RGB: Normal
    // A: Fresnel factor for reflection strength
    gbufferNormal = vec4(waterNormal, fresnel);
    
    // ========================================================================
    // EMISSION OUTPUT
    // ========================================================================
    
    // Water doesn't emit, but we store additional data
    // R: Reflectivity
    // G: Refraction index approximation
    // B: Foam amount
    // A: Reserved
    
    float reflectivity = fresnel * 0.8 + 0.02;
    float refractionIndex = 1.33; // Real water IOR
    float foamAmount = 0.0;
    
    // Add foam at wave peaks (based on normal deviation)
    float waveSteepness = 1.0 - abs(waterNormal.y);
    foamAmount = smooth_step(0.3, 0.8, waveSteepness) * 0.5;
    
    gbufferEmission = vec4(reflectivity, refractionIndex / 2.0, foamAmount, 1.0);
    
    // ========================================================================
    // DEPTH OUTPUT
    // ========================================================================
    
    float viewDepth = length(fViewPosition);
    float normalizedDepth = viewDepth / farPlane;
    
    vec4 clipPos = gbufferProjection * vec4(fViewPosition, 1.0);
    vec2 screenPos = clipPos.xy / clipPos.w * 0.5 + 0.5;
    
    gbufferDepth = vec4(screenPos, normalizedDepth, 1.0);
}

// Entry point
void main() {
    #ifdef VERTEX_SHADER
    main_vertex();
    #endif
    #ifdef FRAGMENT_SHADER
    main_fragment();
    #endif
}
