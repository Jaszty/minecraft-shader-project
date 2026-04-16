// Photon Shaderpack - Entity GBuffer Pass
// Renders entities (mobs, players, items) to gbuffer
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#version 460 compatibility

#define PHASE_GBUFFERS
#define GBUFFERS_ENTITIES

#include "lib/math.glsl"
#include "lib/ssbo.glsl"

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

uniform sampler2D texture;
uniform sampler2D lightmap;

// Entity-specific uniforms
uniform int entityId;
uniform float entityBrightness;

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
in vec2 fLightmapCoord;
in vec3 fNormal;
in vec4 fVertexColor;
in float fDistance;

// ============================================================================
// VERTEX SHADER
// ============================================================================

void main_vertex() {
    // Transform to view space
    vec4 viewPos = gbufferModelView * gl_Vertex;
    vec4 worldPos = gbufferModelViewInverse * viewPos;
    
    // Pass to fragment shader
    fWorldPosition = worldPos.xyz;
    fViewPosition = viewPos.xyz;
    fTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    fLightmapCoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    fNormal = normalize(gl_NormalMatrix * gl_Normal);
    fVertexColor = gl_Color;
    fDistance = length(viewPos.xyz);
    
    // TAA jitter
    #ifdef ENABLE_TAA
    vec2 jitterOffset = generate_taa_jitter_halton(frameCounter % 64, 
                                                    vec2(viewWidth, viewHeight));
    vec4 clipPos = gbufferProjection * viewPos;
    clipPos.xy += jitterOffset * clipPos.w;
    gl_Position = clipPos;
    #else
    gl_Position = gbufferProjection * viewPos;
    #endif
}

// ============================================================================
// FRAGMENT SHADER
// ============================================================================

void main_fragment() {
    // Sample textures
    vec4 albedoSample = texture(texture, fTexCoord);
    vec4 lightmapSample = texture(lightmap, fLightmapCoord);
    
    // Apply vertex color and entity brightness
    vec3 baseColor = albedoSample.rgb * fVertexColor.rgb * entityBrightness;
    
    // ========================================================================
    // ENTITY TYPE DETECTION
    // ========================================================================
    
    // Determine entity type for special rendering
    bool isPlayer = (entityId == 0);
    bool isHostile = (entityId >= 1 && entityId <= 10);
    bool isItem = (entityId >= 100);
    
    // ========================================================================
    // ALBEDO OUTPUT
    // ========================================================================
    
    // Entity alpha handling
    float alpha = albedoSample.a;
    
    // Items can have emissive properties
    if (isItem && alpha < 0.5) {
        // Translucent item (like potion)
        gbufferAlbedo = vec4(baseColor, 0.5);
    } else {
        gbufferAlbedo = vec4(baseColor, alpha > 0.1 ? 1.0 : 0.0);
    }
    
    // ========================================================================
    // NORMAL OUTPUT
    // ========================================================================
    
    vec3 N = normalize(fNormal);
    
    // Entities typically have smooth shading
    float roughness = 0.6;
    float metallic = 0.0;
    
    // Armor can be metallic
    if (isPlayer || isHostile) {
        // Check for armor pieces (simplified detection)
        metallic = 0.3;
        roughness = 0.4;
    }
    
    float packedMaterial = roughness * 0.9 + metallic * 0.09;
    gbufferNormal = vec4(N, packedMaterial);
    
    // ========================================================================
    // EMISSION OUTPUT
    // ========================================================================
    
    vec3 emission = vec3(0.0);
    
    // Glowing entities (blaze, magma cube, etc.)
    float blockLight = lightmapSample.r;
    
    if (blockLight > 0.95) {
        emission = baseColor * (blockLight - 0.95) * 20.0;
    }
    
    // Creeper before explosion (could be detected via entity state)
    // Eyes glow effect for hostile mobs
    if (isHostile) {
        // Simple eye glow based on UV coordinates
        vec2 eyeUV = fTexCoord;
        if (eyeUV.x > 0.25 && eyeUV.x < 0.4 && eyeUV.y > 0.7 && eyeUV.y < 0.85) {
            emission += vec3(1.0, 0.0, 0.0) * 2.0;
        }
        if (eyeUV.x > 0.6 && eyeUV.x < 0.75 && eyeUV.y > 0.7 && eyeUV.y < 0.85) {
            emission += vec3(1.0, 0.0, 0.0) * 2.0;
        }
    }
    
    float ao = lightmapSample.g;
    gbufferEmission = vec4(emission, ao);
    
    // ========================================================================
    // DEPTH OUTPUT
    // ========================================================================
    
    float viewDepth = length(fViewPosition);
    float normalizedDepth = viewDepth / farPlane;
    
    vec4 clipPos = gbufferProjection * vec4(fViewPosition, 1.0);
    vec2 screenPos = clipPos.xy / clipPos.w * 0.5 + 0.5;
    
    gbufferDepth = vec4(screenPos, normalizedDepth, 1.0);
}

// Entry point (Iris handles vertex/fragment separation)
void main() {
    // This will be split by Iris based on shader stage
    #ifdef VERTEX_SHADER
    main_vertex();
    #endif
    #ifdef FRAGMENT_SHADER
    main_fragment();
    #endif
}
