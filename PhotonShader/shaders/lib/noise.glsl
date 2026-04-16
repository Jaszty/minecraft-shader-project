// Photon Shaderpack - Noise Functions Library
// High-quality noise functions for procedural generation
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#ifndef PHOTON_NOISE_GLSL
#define PHOTON_NOISE_GLSL

#include "lib/math.glsl"

// ============================================================================
// GRADIENT NOISE (Perlin-style)
// ============================================================================

/**
 * Gradient vector hash for Perlin noise
 */
vec2 gradient_hash(vec2 p) {
    float h = hash(p);
    // Convert hash to gradient direction
    float angle = h * 6.2831853;
    return vec2(cos(angle), sin(angle));
}

vec3 gradient_hash(vec3 p) {
    float h = hash(p);
    float angle = h * 6.2831853;
    return normalize(vec3(cos(angle), sin(angle), cos(angle * 2.0)));
}

/**
 * Perlin noise in 2D
 * Smooth, continuous noise suitable for textures
 */
float perlin_noise_2d(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    
    // Quintic interpolation curve (smoother than cubic)
    vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    
    // Get gradients at four corners
    vec2 g00 = gradient_hash(i + vec2(0.0, 0.0));
    vec2 g10 = gradient_hash(i + vec2(1.0, 0.0));
    vec2 g01 = gradient_hash(i + vec2(0.0, 1.0));
    vec2 g11 = gradient_hash(i + vec2(1.0, 1.0));
    
    // Dot products of gradients with distance vectors
    float n00 = dot(g00, f - vec2(0.0, 0.0));
    float n10 = dot(g10, f - vec2(1.0, 0.0));
    float n01 = dot(g01, f - vec2(0.0, 1.0));
    float n11 = dot(g11, f - vec2(1.0, 1.0));
    
    // Interpolate
    float nx0 = mix(n00, n10, u.x);
    float nx1 = mix(n01, n11, u.x);
    return mix(nx0, nx1, u.y);
}

/**
 * Perlin noise in 3D
 */
float perlin_noise_3d(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    
    // Quintic interpolation
    vec3 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    
    // Get gradients at eight corners
    vec3 g000 = gradient_hash(i + vec3(0.0, 0.0, 0.0));
    vec3 g100 = gradient_hash(i + vec3(1.0, 0.0, 0.0));
    vec3 g010 = gradient_hash(i + vec3(0.0, 1.0, 0.0));
    vec3 g110 = gradient_hash(i + vec3(1.0, 1.0, 0.0));
    vec3 g001 = gradient_hash(i + vec3(0.0, 0.0, 1.0));
    vec3 g101 = gradient_hash(i + vec3(1.0, 0.0, 1.0));
    vec3 g011 = gradient_hash(i + vec3(0.0, 1.0, 1.0));
    vec3 g111 = gradient_hash(i + vec3(1.0, 1.0, 1.0));
    
    // Dot products
    float n000 = dot(g000, f - vec3(0.0, 0.0, 0.0));
    float n100 = dot(g100, f - vec3(1.0, 0.0, 0.0));
    float n010 = dot(g010, f - vec3(0.0, 1.0, 0.0));
    float n110 = dot(g110, f - vec3(1.0, 1.0, 0.0));
    float n001 = dot(g001, f - vec3(0.0, 0.0, 1.0));
    float n101 = dot(g101, f - vec3(1.0, 0.0, 1.0));
    float n011 = dot(g011, f - vec3(0.0, 1.0, 1.0));
    float n111 = dot(g111, f - vec3(1.0, 1.0, 1.0));
    
    // Trilinear interpolation
    float nx00 = mix(n000, n100, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx11 = mix(n011, n111, u.x);
    
    float nxy0 = mix(nx00, nx10, u.y);
    float nxy1 = mix(nx01, nx11, u.y);
    
    return mix(nxy0, nxy1, u.z);
}

// ============================================================================
// SIMPLEX NOISE
// More efficient than Perlin noise, fewer artifacts
// ============================================================================

/**
 * 2D Simplex noise contribution
 */
float simplex_grad_2d(float x, float y, float gx, float gy) {
    float t = 0.5 - x * x - y * y;
    if (t < 0.0) return 0.0;
    t *= t;
    return t * t * (gx * x + gy * y);
}

/**
 * Simplex noise in 2D
 */
float simplex_noise_2d(vec2 p) {
    const float F2 = 0.5 * (sqrt(3.0) - 1.0);
    const float G2 = (3.0 - sqrt(3.0)) / 6.0;
    
    // Skew input space to determine which simplex cell we're in
    float s = (p.x + p.y) * F2;
    vec2 i = floor(p + s);
    float t = (i.x + i.y) * G2;
    vec2 X0 = i - t;
    vec2 P0 = p - X0;
    
    // Determine which simplex we're in
    vec2 i1 = P0.x > P0.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
    
    // Offsets for corners
    vec2 X1 = X0 + i1 - G2;
    vec2 P1 = P0 - i1 + G2;
    vec2 X2 = X0 + 1.0 - 2.0 * G2;
    vec2 P2 = P0 - 1.0 + 2.0 * G2;
    
    // Hash and get gradients
    vec2 g0 = gradient_hash(i);
    vec2 g1 = gradient_hash(i + i1);
    vec2 g2 = gradient_hash(i + vec2(1.0, 1.0));
    
    // Sum contributions
    float n0 = simplex_grad_2d(P0.x, P0.y, g0.x, g0.y);
    float n1 = simplex_grad_2d(P1.x, P1.y, g1.x, g1.y);
    float n2 = simplex_grad_2d(P2.x, P2.y, g2.x, g2.y);
    
    return 70.0 * (n0 + n1 + n2);
}

// ============================================================================
// FRACTAL BROWNIAN MOTION (FBM)
// Layered noise for natural-looking patterns
// ============================================================================

/**
 * Fractal Brownian Motion using Perlin noise
 * @param p Sample position
 * @param octaves Number of noise layers
 * @param lacunarity Frequency multiplier between octaves
 * @param gain Amplitude multiplier between octaves
 */
float fbm_2d(vec2 p, int octaves, float lacunarity, float gain) {
    float value = 0.0;
    float amplitude = 0.5;
    float frequency = 1.0;
    float normalization = 0.0;
    
    for (int i = 0; i < octaves; i++) {
        value += amplitude * perlin_noise_2d(p * frequency);
        normalization += amplitude;
        amplitude *= gain;
        frequency *= lacunarity;
    }
    
    return value / normalization;
}

/**
 * FBM with domain warping for more organic patterns
 */
float warped_fbm_2d(vec2 p, int octaves, float lacunarity, float gain, float warpStrength) {
    vec2 q = vec2(
        fbm_2d(p + vec2(0.0, 0.0), octaves, lacunarity, gain),
        fbm_2d(p + vec2(5.2, 1.3), octaves, lacunarity, gain)
    );
    
    vec2 r = vec2(
        fbm_2d(p + 1.0 * q + vec2(1.7, 9.2), octaves, lacunarity, gain),
        fbm_2d(p + 1.0 * q + vec2(8.3, 2.8), octaves, lacunarity, gain)
    );
    
    return fbm_2d(p + warpStrength * r, octaves, lacunarity, gain);
}

// ============================================================================
// VALUE NOISE
// Simpler but faster than gradient noise
// ============================================================================

/**
 * Smooth value noise in 2D
 */
float value_noise_2d(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    
    // Smoothstep interpolation
    vec2 u = f * f * (3.0 - 2.0 * f);
    
    float a = hash(i);
    float b = hash(i + vec2(1.0, 0.0));
    float c = hash(i + vec2(0.0, 1.0));
    float d = hash(i + vec2(1.0, 1.0));
    
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// ============================================================================
// CELLULAR NOISE (Worley Noise)
// Good for stone, scales, and cellular patterns
// ============================================================================

/**
 * Cellular noise returning distance to nearest point
 */
float cellular_noise_2d(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    
    float minDist = 1.0;
    
    // Check neighboring cells
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 neighbor = vec2(float(x), float(y));
            vec2 point = vec2(hash(i + neighbor), hash(i + neighbor + vec2(13.0, 17.0)));
            point = neighbor + point - f;
            minDist = min(minDist, length(point));
        }
    }
    
    return minDist;
}

/**
 * Cellular noise with multiple distances (F1, F2, etc.)
 * Returns vec2(F1, F2) where F1 is nearest, F2 is second nearest
 */
vec2 cellular_noise_2d_f1f2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    
    float f1 = 1.0;
    float f2 = 1.0;
    
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 neighbor = vec2(float(x), float(y));
            vec2 point = vec2(hash(i + neighbor), hash(i + neighbor + vec2(13.0, 17.0)));
            point = neighbor + point - f;
            float dist = length(point);
            
            if (dist < f1) {
                f2 = f1;
                f1 = dist;
            } else if (dist < f2) {
                f2 = dist;
            }
        }
    }
    
    return vec2(f1, f2);
}

// ============================================================================
// RIDGED MULTI-FRACTAL
// Good for mountain-like terrain
// ============================================================================

/**
 * Ridged multifractal noise
 * Creates sharp ridges and valleys
 */
float ridged_mf_2d(vec2 p, int octaves, float lacunarity, float gain) {
    float value = 0.0;
    float amplitude = 0.5;
    float frequency = 1.0;
    float weight = 1.0;
    float normalization = 0.0;
    
    for (int i = 0; i < octaves; i++) {
        float signal = perlin_noise_2d(p * frequency);
        signal = abs(signal);
        signal = 1.0 - signal;
        signal *= signal;
        signal *= weight;
        
        value += signal * amplitude;
        normalization += amplitude;
        
        weight = signal * gain;
        weight = clamp(weight, 0.0, 1.0);
        
        amplitude *= gain;
        frequency *= lacunarity;
    }
    
    return value / normalization;
}

// ============================================================================
// TURBULENCE NOISE
// Absolute value of noise for turbulent patterns
// ============================================================================

/**
 * Turbulence from FBM
 */
float turbulence_2d(vec2 p, int octaves, float lacunarity, float gain) {
    float value = 0.0;
    float amplitude = 0.5;
    float frequency = 1.0;
    float normalization = 0.0;
    
    for (int i = 0; i < octaves; i++) {
        value += amplitude * abs(perlin_noise_2d(p * frequency));
        normalization += amplitude;
        amplitude *= gain;
        frequency *= lacunarity;
    }
    
    return value / normalization;
}

#endif // PHOTON_NOISE_GLSL
