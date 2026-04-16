// Photon Shaderpack - Terrain GBuffer Pass
// Renders terrain geometry to multiple render targets (MRT)
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#version 460 compatibility

#define PHASE_GBUFFERS
#define GBUFFERS_TERRAIN

// ============================================================================
// INCLUDE LIBRARIES
// ============================================================================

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

uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 shadowAngle;
uniform float viewWidth;
uniform float viewHeight;
uniform float aspectRatio;
uniform float farPlane;
uniform float nearPlane;
uniform int worldTime;
uniform int isEyeInWater;
uniform float rainStrength;
uniform float skyTextureRed;
uniform float skyTextureGreen;
uniform float skyTextureBlue;

// Texture uniforms
uniform sampler2D texture;
uniform sampler2D lightmap;
uniform sampler2D normalmap;

// ============================================================================
// OUTPUT BUFFERS (GBUFFERS)
// ============================================================================

// gl_FragData[0] - Albedo/Base Color (RGB) + Material flags (A)
// gl_FragData[1] - Normals (RGB) + Roughness/Metallic (A packed)
// gl_FragData[2] - Emission (RGB) + AO (A)
// gl_FragData[3] - Depth/Position data

out vec4 gbufferAlbedo;
out vec4 gbufferNormal;
out vec4 gbufferEmission;
out vec4 gbufferDepth;

// ============================================================================
// INCOMING ATTRIBUTES
// ============================================================================

in VertexData {
    vec4 position;
    vec2 texCoord;
    vec2 lmCoord;      // Lightmap coordinates
    vec3 normal;
    vec3 tangent;
    vec3 binormal;
    vec4 color;
} vData;

// ============================================================================
// VARYINGS TO FRAGMENT SHADER
// ============================================================================

in FragmentData {
    vec3 worldPosition;
    vec3 viewPosition;
    vec2 texCoord;
    vec2 lightmapCoord;
    vec3 normal;
    vec3 tangent;
    vec3 binormal;
    vec4 vertexColor;
    float distance;
} fData;

// ============================================================================
// VERTEX SHADER
// ============================================================================

void vertex_main() {
    // Transform position to view space
    vec4 viewPos = gbufferModelView * gl_Vertex;
    
    // Calculate world position
    vec4 worldPos = gbufferModelViewInverse * viewPos;
    
    // Pass data to fragment shader
    fData.worldPosition = worldPos.xyz;
    fData.viewPosition = viewPos.xyz;
    fData.texCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    fData.lightmapCoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    fData.normal = normalize(gl_NormalMatrix * gl_Normal);
    fData.tangent = normalize(gl_NormalMatrix * gl_MultiTexCoord3.xyz);
    fData.binormal = normalize(gl_NormalMatrix * gl_MultiTexCoord4.xyz);
    fData.vertexColor = gl_Color;
    fData.distance = length(viewPos.xyz);
    
    // Apply TAA jitter if enabled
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

void fragment_main() {
    // Sample textures
    vec4 albedoSample = texture(texture, fData.texCoord);
    vec4 lightmapSample = texture(lightmap, fData.lightmapCoord);
    
    // Apply vertex color
    vec3 baseColor = albedoSample.rgb * fData.vertexColor.rgb;
    
    // ========================================================================
    // ALBEDO OUTPUT
    // ========================================================================
    
    // Store albedo with material flag in alpha
    // Alpha > 0.5 indicates opaque, <= 0.5 indicates transparent/cutout
    float materialFlag = albedoSample.a > 0.1 ? 1.0 : 0.0;
    gbufferAlbedo = vec4(baseColor, materialFlag);
    
    // ========================================================================
    // NORMAL OUTPUT
    // ========================================================================
    
    // Reconstruct tangent space normal from normal map if available
    vec3 N = normalize(fData.normal);
    vec3 T = normalize(fData.tangent);
    vec3 B = normalize(fData.binormal);
    
    // Check if normal map should be used (based on material properties)
    bool useNormalMap = false; // Could be determined by material ID
    
    if (useNormalMap) {
        vec3 texNormal = texture(normalmap, fData.texCoord).rgb * 2.0 - 1.0;
        mat3 TBN = mat3(T, B, N);
        N = normalize(TBN * texNormal);
    }
    
    // Pack normal and roughness/metallic into gbufferNormal
    // RGB: Normal in view space
    // A: Roughness (derived from lightmap or constant)
    float roughness = 0.8; // Default roughness for terrain
    float metallic = 0.0;  // Terrain is typically non-metallic
    
    // Encode roughness and metallic in alpha channel
    // Using 4 bits each: roughness in high nibble, metallic in low nibble
    float packedMaterial = roughness * 0.9 + metallic * 0.09;
    
    gbufferNormal = vec4(N, packedMaterial);
    
    // ========================================================================
    // EMISSION OUTPUT
    // ========================================================================
    
    // Calculate emission from lightmap (block light)
    float blockLight = lightmapSample.r;
    float skyLight = lightmapSample.g;
    
    // Blocks with high block light emit (torches, lava, etc.)
    vec3 emission = vec3(0.0);
    
    if (blockLight > 0.9) {
        // High block light indicates light-emitting blocks
        emission = baseColor * blockLight * 2.0;
    }
    
    // Store emission with AO in alpha
    // AO derived from sky light (less sky light = more occlusion)
    float ao = skyLight;
    gbufferEmission = vec4(emission, ao);
    
    // ========================================================================
    // DEPTH OUTPUT
    // ========================================================================
    
    // Store view-space depth for reconstruction
    float viewDepth = length(fData.viewPosition);
    float normalizedDepth = viewDepth / farPlane;
    
    // Also store screen-space position for SS effects
    vec4 clipPos = gbufferProjection * vec4(fData.viewPosition, 1.0);
    vec2 screenPos = clipPos.xy / clipPos.w * 0.5 + 0.5;
    
    gbufferDepth = vec4(screenPos, normalizedDepth, 1.0);
}

// ============================================================================
// ENTRY POINTS
// ============================================================================

void main() {
    vertex_main();
}

// Note: In Iris, vertex and fragment shaders are separate
// This file contains both for reference, but they should be split
// The actual implementation uses #ifdef VERTEX_SHADER and #ifdef FRAGMENT_SHADER
