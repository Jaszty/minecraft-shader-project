// Photon Shaderpack - Shadow Map Generation Pass
// Renders depth from light perspective for shadow mapping
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#version 460 compatibility

#define PHASE_SHADOWS

#include "lib/math.glsl"
#include "lib/ssbo.glsl"

// ============================================================================
// UNIFORMS FROM MINECRAFT/IRIS
// ============================================================================

uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform int shadowMapResolution;
uniform float farPlane;

// Cascade uniforms for CSM
uniform mat4 shadowMatrix0;
uniform mat4 shadowMatrix1;
uniform mat4 shadowMatrix2;
uniform mat4 shadowMatrix3;

// ============================================================================
// OUTPUT
// ============================================================================

out vec4 fragDepth;

// ============================================================================
// VARYINGS
// ============================================================================

in vec3 fViewPosition;
in float fDistance;

// ============================================================================
// VERTEX SHADER
// ============================================================================

void main_vertex() {
    // Transform to light's view space
    vec4 lightViewPos = shadowModelView * gl_Vertex;
    
    fViewPosition = lightViewPos.xyz;
    fDistance = length(lightViewPos.xyz);
    
    // Project to light's clip space
    gl_Position = shadowProjection * lightViewPos;
}

// ============================================================================
// FRAGMENT SHADER
// ============================================================================

void main_fragment() {
    // Store linear depth for better precision
    float linearDepth = length(fViewPosition) / farPlane;
    
    // Encode depth in RGBA for better precision if needed
    // For simple depth texture, just output Z
    fragDepth = vec4(linearDepth, linearDepth, linearDepth, 1.0);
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
