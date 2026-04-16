// Photon Shaderpack - Bloom Pass
// Multi-pass bloom effect with separable Gaussian blur
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#version 460 compatibility

#define PHASE_BLOOM

#include "lib/math.glsl"

// ============================================================================
// UNIFORMS
// ============================================================================

uniform float viewWidth;
uniform float viewHeight;
uniform float bloomThreshold;
uniform float bloomKnee;
uniform float bloomIntensity;
uniform int bloomIterations;

uniform sampler2D colortex0;      // Source texture
uniform sampler2D colortex1;      // Previous pass (for ping-pong)

// ============================================================================
// OUTPUT
// ============================================================================

out vec4 fragColor;

// ============================================================================
// VARYINGS
// ============================================================================

in vec2 fTexCoord;

// ============================================================================
// BRIGHT PASS EXTRACTION
// ============================================================================

/**
 * Extract bright areas using soft threshold
 */
vec3 extract_bright(vec3 color, float threshold, float knee) {
    float luminance = dot(color, vec3(0.2126, 0.7152, 0.0722));
    
    // Soft threshold curve
    float brightness = max(luminance - threshold, 0.0);
    float softness = brightness / (brightness + knee);
    
    return color * softness;
}

// ============================================================================
// GAUSSIAN BLUR KERNEL
// ============================================================================

/**
 * 1D Gaussian blur with configurable radius
 */
vec3 gaussian_blur_1d(sampler2D tex, vec2 uv, vec2 direction, float radius) {
    vec2 texelSize = 1.0 / vec2(textureSize(tex, 0));
    
    // Gaussian weights precomputed for efficiency
    const float weights[5] = float[](0.227027, 0.1945946, 0.1216216, 0.054054, 0.0162162);
    
    vec3 result = texture(tex, uv).rgb * weights[0];
    
    int samples = min(int(radius), 5);
    
    for (int i = 1; i < samples; i++) {
        float weight = weights[i];
        float offset = float(i);
        
        result += texture(tex, uv + direction * texelSize * offset).rgb * weight;
        result += texture(tex, uv - direction * texelSize * offset).rgb * weight;
    }
    
    return result;
}

/**
 * Full 2D Gaussian blur using separable passes
 */
vec3 gaussian_blur(sampler2D tex, vec2 uv, float radius) {
    // Horizontal pass
    vec3 horizontal = gaussian_blur_1d(tex, uv, vec2(1.0, 0.0), radius);
    
    // Vertical pass
    vec3 vertical = gaussian_blur_1d(tex, uv, vec2(0.0, 1.0), radius);
    
    return (horizontal + vertical) * 0.5;
}

// ============================================================================
// DOWNSAMPLE FOR PERFORMANCE
// ============================================================================

vec3 downsample(sampler2D tex, vec2 uv, float scale) {
    vec2 texelSize = 1.0 / vec2(textureSize(tex, 0));
    
    vec3 result = vec3(0.0);
    float totalWeight = 0.0;
    
    // 2x2 box filter
    for (int x = 0; x < 2; x++) {
        for (int y = 0; y < 2; y++) {
            vec2 offset = vec2(float(x), float(y)) * texelSize * scale;
            result += texture(tex, uv + offset).rgb;
            totalWeight += 1.0;
        }
    }
    
    return result / totalWeight;
}

// ============================================================================
// UPSAMPLE WITH BLENDING
// ============================================================================

vec3 upsample_blend(sampler2D lowRes, sampler2D highRes, vec2 uv) {
    vec2 lowResSize = vec2(textureSize(lowRes, 0));
    vec2 highResSize = vec2(textureSize(highRes, 0));
    
    // Scale UV to low res
    vec2 lowResUv = uv * (lowResSize / highResSize);
    
    // Sample and blend
    vec3 lowResColor = texture(lowRes, lowResUv).rgb;
    vec3 highResColor = texture(highRes, uv).rgb;
    
    return lowResColor + highResColor;
}

// ============================================================================
// MAIN BLOOM PASS
// ============================================================================

void main() {
    vec2 uv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    
    #ifdef BLOOM_EXTRACT
    // First pass: Extract bright areas
    vec3 sourceColor = texture(colortex0, uv).rgb;
    vec3 bright = extract_bright(sourceColor, bloomThreshold, bloomKnee);
    fragColor = vec4(bright, 1.0);
    
    #elif defined(BLOOM_BLUR_H)
    // Horizontal blur pass
    vec3 sourceColor = texture(colortex0, uv).rgb;
    vec3 blurred = gaussian_blur_1d(colortex0, uv, vec2(1.0, 0.0), 4.0);
    fragColor = vec4(blurred, 1.0);
    
    #elif defined(BLOOM_BLUR_V)
    // Vertical blur pass
    vec3 sourceColor = texture(colortex0, uv).rgb;
    vec3 blurred = gaussian_blur_1d(colortex0, uv, vec2(0.0, 1.0), 4.0);
    fragColor = vec4(blurred, 1.0);
    
    #elif defined(BLOOM_COMBINE)
    // Combine bloom with original
    vec3 sourceColor = texture(colortex0, uv).rgb;
    vec3 bloomColor = texture(colortex1, uv).rgb;
    
    vec3 finalColor = sourceColor + bloomColor * bloomIntensity;
    fragColor = vec4(finalColor, 1.0);
    
    #else
    // Default: Simple bloom
    vec3 sourceColor = texture(colortex0, uv).rgb;
    
    // Extract bright
    vec3 bright = extract_bright(sourceColor, bloomThreshold, bloomKnee);
    
    // Blur
    vec3 blurred = gaussian_blur(colortex0, uv, 4.0);
    
    // Combine
    vec3 finalColor = sourceColor + blurred * bloomIntensity;
    
    fragColor = vec4(finalColor, 1.0);
    #endif
}
