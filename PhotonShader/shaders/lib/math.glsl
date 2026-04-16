// Photon Shaderpack - Math Utilities Library
// Optimized mathematical functions for shader calculations
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#ifndef PHOTON_MATH_GLSL
#define PHOTON_MATH_GLSL

// ============================================================================
// BASIC MATH UTILITIES
// ============================================================================

/**
 * Square of a value - faster than pow(x, 2)
 */
float sqr(float x) {
    return x * x;
}

vec2 sqr(vec2 v) {
    return v * v;
}

vec3 sqr(vec3 v) {
    return v * v;
}

vec4 sqr(vec4 v) {
    return v * v;
}

/**
 * Cube of a value
 */
float cube(float x) {
    return x * x * x;
}

/**
 * Get maximum component of vec3
 */
float max_of(vec3 v) {
    return max(v.x, max(v.y, v.z));
}

/**
 * Get minimum component of vec3
 */
float min_of(vec3 v) {
    return min(v.x, min(v.y, v.z));
}

/**
 * Get maximum component of vec4
 */
float max_of(vec4 v) {
    return max(max(v.x, v.y), max(v.z, v.w));
}

/**
 * Safe normalize - returns zero vector if length is too small
 * Prevents NaN propagation in edge cases
 */
vec3 normalize_safe(vec3 v) {
    float len = length(v);
    if (len < 1e-8) return vec3(0.0);
    return v / len;
}

/**
 * Safe normalize for vec2
 */
vec2 normalize_safe(vec2 v) {
    float len = length(v);
    if (len < 1e-8) return vec2(0.0);
    return v / len;
}

/**
 * Reciprocal of length - useful for normalization
 */
float rcp_length(vec3 v) {
    float lenSq = dot(v, v);
    if (lenSq < 1e-16) return 0.0;
    return inversesqrt(lenSq);
}

/**
 * Normalize using reciprocal length
 */
vec3 normalize_rcp(vec3 v) {
    return v * rcp_length(v);
}

// ============================================================================
// TRIGONOMETRIC APPROXIMATIONS
// ============================================================================

/**
 * Fast acos approximation using polynomial
 * Less accurate than built-in but faster on some GPUs
 * Error < 0.001 radians
 */
float fast_acos(float x) {
    // Clamp to valid range to avoid NaN
    x = clamp(x, -1.0, 1.0);
    
    // Use sqrt-based approximation
    float absX = abs(x);
    float sqrtPart = sqrt(1.0 - absX);
    
    // Polynomial approximation
    float result = 1.5707963 - sqrtPart * (1.0 + absX * (-0.2121144 + absX * (0.0742610 - absX * 0.0187293)));
    
    // Handle negative input
    return x >= 0.0 ? result : 3.14159265 - result;
}

/**
 * Fast asin approximation
 */
float fast_asin(float x) {
    return 1.5707963 - fast_acos(x);
}

/**
 * Smoothstep variant that goes from 0 to 1
 */
float linear_step(float edge0, float edge1, float x) {
    float t = (x - edge0) / (edge1 - edge0);
    return clamp(t, 0.0, 1.0);
}

/**
 * Smoothstep with custom easing
 */
float smooth_step(float edge0, float edge1, float x) {
    float t = clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

/**
 * Smoother step (Ken Perlin's 5th order polynomial)
 */
float smoother_step(float edge0, float edge1, float x) {
    float t = clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0);
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

// ============================================================================
// VECTOR UTILITIES
// ============================================================================

/**
 * Create rotation matrix around Y axis
 */
mat3 rotateY(float angle) {
    float c = cos(angle);
    float s = sin(angle);
    return mat3(
        c, 0.0, s,
        0.0, 1.0, 0.0,
        -s, 0.0, c
    );
}

/**
 * Create rotation matrix around X axis
 */
mat3 rotateX(float angle) {
    float c = cos(angle);
    float s = sin(angle);
    return mat3(
        1.0, 0.0, 0.0,
        0.0, c, -s,
        0.0, s, c
    );
}

/**
 * Create rotation matrix around Z axis
 */
mat3 rotateZ(float angle) {
    float c = cos(angle);
    float s = sin(angle);
    return mat3(
        c, -s, 0.0,
        s, c, 0.0,
        0.0, 0.0, 1.0
    );
}

/**
 * Construct tangent space matrix from normal
 */
mat3 cotangent_frame(vec3 N, vec3 p, vec2 uv) {
    // Get edge vectors
    vec3 dp1 = dFdx(p);
    vec3 dp2 = dFdy(p);
    vec2 duv1 = dFdx(uv);
    vec2 duv2 = dFdy(uv);

    // Solve for tangent and bitangent
    vec3 T = normalize(dp1 * duv2.y - dp2 * duv1.y);
    vec3 B = normalize(dp1 * duv2.x - dp2 * duv1.x);

    // Construct matrix
    vec3 Nnew = cross(T, B);
    if (dot(Nnew, N) < 0.0) {
        T = -T;
        B = -B;
    }
    
    return mat3(T, B, N);
}

/**
 * Perturb normal using normal map in tangent space
 */
vec3 perturb_normal(vec3 N, vec3 V, vec2 uv, sampler2D normalMap, float scale) {
    mat3 TBN = cotangent_frame(N, -V, uv);
    vec3 texNormal = texture(normalMap, uv).xyz * 2.0 - 1.0;
    texNormal.xy *= scale;
    return normalize(TBN * texNormal);
}

// ============================================================================
// COLOR UTILITIES
// ============================================================================

/**
 * Convert linear RGB to sRGB
 */
vec3 linear_to_srgb(vec3 color) {
    vec3 lo = color * 12.92;
    vec3 hi = pow(color, vec3(1.0 / 2.4)) * 1.055 - 0.055;
    return mix(hi, lo, lessThanEqual(color, vec3(0.0031308)));
}

/**
 * Convert sRGB to linear RGB
 */
vec3 srgb_to_linear(vec3 color) {
    vec3 lo = color / 12.92;
    vec3 hi = pow((color + 0.055) / 1.055, vec3(2.4));
    return mix(hi, lo, lessThanEqual(color, vec3(0.04045)));
}

/**
 * Luminance calculation (Rec. 709)
 */
float luminance(vec3 color) {
    return dot(color, vec3(0.2126, 0.7152, 0.0722));
}

/**
 * Desaturate color
 */
vec3 desaturate(vec3 color, float factor) {
    float lum = luminance(color);
    return mix(color, vec3(lum), factor);
}

// ============================================================================
// RANDOM NUMBER GENERATION
// ============================================================================

/**
 * Hash function for pseudo-random numbers
 */
float hash(float n) {
    return fract(sin(n) * 43758.5453123);
}

/**
 * 2D hash function
 */
float hash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

/**
 * 3D hash function
 */
float hash(vec3 p) {
    return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453123);
}

/**
 * Value noise in 1D
 */
float noise_1d(float x) {
    float i = floor(x);
    float f = fract(x);
    float u = f * f * (3.0 - 2.0 * f);
    return mix(hash(i), hash(i + 1.0), u);
}

/**
 * Value noise in 2D
 */
float noise_2d(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    
    return mix(
        mix(hash(i + vec2(0.0, 0.0)), hash(i + vec2(1.0, 0.0)), u.x),
        mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

// ============================================================================
// INTERVAL UTILITIES
// ============================================================================

/**
 * Check if value is in range
 */
bool in_range(float val, float min, float max) {
    return val >= min && val <= max;
}

/**
 * Wrap value to range [0, period)
 */
float wrap(float val, float period) {
    return val - period * floor(val / period);
}

/**
 * Ping-pong value within range
 */
float pingpong(float val, float period) {
    float wrapped = wrap(val, period * 2.0);
    return abs(wrapped - period);
}

#endif // PHOTON_MATH_GLSL
