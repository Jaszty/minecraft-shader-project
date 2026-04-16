// Photon Shaderpack - SSBO (Shader Storage Buffer Object) Structures
// Data structures for GPU buffer storage and sharing between shader stages
// Compatible with Iris 1.21.1 / OpenGL 4.5+
// Note: Full SSBO support depends on Minecraft/Iris configuration

#ifndef PHOTON_SSBO_GLSL
#define PHOTON_SSBO_GLSL

// ============================================================================
// LIGHT DATA STRUCTURES
// ============================================================================

/**
 * Point light data for deferred rendering
 */
struct LightData {
    vec3 position;
    float radius;
    vec3 color;
    float intensity;
    vec3 direction;      // For spotlights
    float innerCone;     // Inner cone angle (spotlight)
    float outerCone;     // Outer cone angle (spotlight)
    int lightType;       // 0=point, 1=directional, 2=spot
    int castsShadow;     // Boolean as int for alignment
};

/**
 * Array of lights (simulated via uniform block if SSBO unavailable)
 */
const int MAX_LIGHTS = 64;

// ============================================================================
// MATERIAL DATA STRUCTURES
// ============================================================================

/**
 * Material properties for PBR rendering
 */
struct MaterialData {
    vec3 albedo;
    float metallic;
    vec3 emission;
    float roughness;
    vec3 normal;         // Normal map scale
    float ao;            // Ambient occlusion strength
    float subsurface;    // Subsurface scattering amount
    float transmission;  // Transparency/transmission
};

/**
 * Default material preset values
 */
MaterialData get_default_material() {
    MaterialData mat;
    mat.albedo = vec3(0.8);
    mat.metallic = 0.0;
    mat.emission = vec3(0.0);
    mat.roughness = 0.5;
    mat.normal = vec3(1.0);
    mat.ao = 1.0;
    mat.subsurface = 0.0;
    mat.transmission = 0.0;
    return mat;
}

// ============================================================================
// CAMERA DATA STRUCTURES
// ============================================================================

/**
 * Camera parameters for frame-to-frame consistency
 */
struct CameraData {
    mat4 viewMatrix;
    mat4 projectionMatrix;
    mat4 previousViewMatrix;
    mat4 previousProjectionMatrix;
    vec3 position;
    float fov;
    vec3 forward;
    int frameIndex;
};

/**
 * Extract view direction from camera
 */
vec3 get_view_direction(CameraData cam) {
    return normalize(cam.forward);
}

/**
 * Extract right vector from camera
 */
vec3 get_right_vector(CameraData cam) {
    return normalize(cross(cam.forward, vec3(0.0, 1.0, 0.0)));
}

/**
 * Extract up vector from camera
 */
vec3 get_up_vector(CameraData cam) {
    return normalize(cross(get_right_vector(cam), cam.forward));
}

// ============================================================================
// SHADOW DATA STRUCTURES
// ============================================================================

/**
 * Shadow cascade data for CSM
 */
struct ShadowCascadeData {
    mat4 cascadeMatrix[4];
    vec4 cascadeDistances;   // Distance thresholds for each cascade
    float shadowBias;
    float shadowNormalBias;
    int shadowMapResolution;
    int numCascades;
};

/**
 * Single shadow sampler data
 */
struct ShadowData {
    mat4 shadowMatrix;
    float shadowBias;
    float shadowNormalBias;
    float nearPlane;
    float farPlane;
    int shadowMapResolution;
};

// ============================================================================
// FOG/VOLUMETRIC DATA STRUCTURES
// ============================================================================

/**
 * Volumetric fog parameters
 */
struct FogData {
    vec3 fogColor;
    float fogDensity;
    float fogHeightFalloff;
    float fogStart;
    float fogEnd;
    vec3 sunColor;
    vec3 sunDirection;
    float volumetricStrength;
    int volumetricSamples;
};

/**
 * Height fog calculation
 */
float calculate_height_fog(float height, FogData fog) {
    return exp(-height * fog.fogHeightFalloff);
}

/**
 * Exponential fog density
 */
float calculate_exponential_fog(float distance, FogData fog) {
    return 1.0 - exp(-fog.fogDensity * distance);
}

/**
 * Combined fog with height falloff
 */
float calculate_combined_fog(vec3 position, FogData fog) {
    float dist = length(position.xz);
    float heightFog = calculate_height_fog(position.y, fog);
    float distFog = calculate_exponential_fog(dist, fog);
    
    return mix(distFog, 1.0, heightFog);
}

// ============================================================================
// WATER DATA STRUCTURES
// ============================================================================

/**
 * Water rendering parameters
 */
struct WaterData {
    vec3 waterColor;
    float waterOpacity;
    float waterReflectivity;
    float waveHeight;
    float waveFrequency;
    float waveSpeed;
    float foamIntensity;
    float causticIntensity;
};

/**
 * Default water preset
 */
WaterData get_default_water() {
    WaterData water;
    water.waterColor = vec3(0.1, 0.3, 0.5);
    water.waterOpacity = 0.9;
    water.waterReflectivity = 0.02;
    water.waveHeight = 0.3;
    water.waveFrequency = 0.5;
    water.waveSpeed = 1.0;
    water.foamIntensity = 0.5;
    water.causticIntensity = 0.3;
    return water;
}

// ============================================================================
// SKY/ATMOSPHERE DATA STRUCTURES
// ============================================================================

/**
 * Sky and atmosphere parameters
 */
struct SkyData {
    vec3 skyColorTop;
    vec3 skyColorHorizon;
    vec3 groundColor;
    vec3 sunColor;
    vec3 moonColor;
    vec3 sunDirection;
    vec3 moonDirection;
    float sunSize;
    float moonSize;
    float starIntensity;
    int enableStars;
};

/**
 * Procedural sky gradient
 */
vec3 calculate_sky_gradient(vec3 viewDir, SkyData sky) {
    float horizonFactor = max(0.0, viewDir.y);
    return mix(sky.skyColorHorizon, sky.skyColorTop, horizonFactor);
}

/**
 * Sun disk rendering
 */
vec3 render_sun_disk(vec3 viewDir, vec3 sunDir, vec3 sunColor, float sunSize) {
    float cosAngle = dot(viewDir, sunDir);
    float sunDisk = smooth_step(cos(sunSize), cos(sunSize * 0.5), cosAngle);
    return sunColor * sunDisk;
}

// ============================================================================
// POST-PROCESSING DATA STRUCTURES
// ============================================================================

/**
 * Bloom effect parameters
 */
struct BloomData {
    float threshold;
    float knee;
    float intensity;
    int iterations;
    float blurRadius;
};

/**
 * Tonemapping parameters
 */
struct TonemapData {
    float exposure;
    float contrast;
    float saturation;
    int tonemapType;      // 0=none, 1=ACES, 2=Reinhard, 3=Filmic
    bool autoExposure;
    float autoExposureSpeed;
};

/**
 * Color grading parameters
 */
struct ColorGradingData {
    vec3 lift;
    vec3 gamma;
    vec3 gain;
    float vibrance;
    float saturation;
};

// ============================================================================
// DEBUG/VISUALIZATION STRUCTURES
// ============================================================================

/**
 * Debug visualization modes
 */
enum DebugMode {
    DEBUG_NONE = 0,
    DEBUG_NORMALS = 1,
    DEBUG_ALBEDO = 2,
    DEBUG_ROUGHNESS = 3,
    DEBUG_METALLIC = 4,
    DEBUG_SHADOWS = 5,
    DEBUG_AO = 6,
    DEBUG_DEPTH = 7,
    DEBUG_MOTION_VECTORS = 8,
    DEBUG_LIGHT_COUNT = 9
};

/**
 * Debug settings
 */
struct DebugData {
    int debugMode;
    bool showFPS;
    bool showGBufferInfo;
    vec3 debugColor;
};

// ============================================================================
// PERFORMANCE METRICS
// ============================================================================

/**
 * Frame timing data (for performance monitoring)
 */
struct FrameMetrics {
    float frameTime;
    float avgFrameTime;
    int drawCalls;
    int trianglesRendered;
    int shadowsRendered;
    float gpuTemperature;    // If available
};

// ============================================================================
// UNIFORM BLOCK DECLARATIONS
// ============================================================================

/**
 * Main scene uniform block
 * Contains frequently updated per-frame data
 */
layout(std140) uniform SceneData {
    CameraData camera;
    ShadowData shadow;
    FogData fog;
    SkyData sky;
    WaterData water;
    BloomData bloom;
    TonemapData tonemap;
    ColorGradingData colorGrading;
    DebugData debug;
};

/**
 * Material array (if supported)
 */
// layout(std430, binding = 0) buffer Materials {
//     MaterialData materials[];
// } materialBuffer;

/**
 * Light array (if supported)
 */
// layout(std430, binding = 1) buffer Lights {
//     LightData lights[];
// } lightBuffer;

// ============================================================================
// HELPER FUNCTIONS FOR BUFFER ACCESS
// ============================================================================

/**
 * Get light at index (fallback if SSBO not available)
 */
LightData get_light(int index) {
    // Placeholder - would access lightBuffer.lights[index] with SSBO
    LightData light;
    light.position = vec3(0.0);
    light.radius = 10.0;
    light.color = vec3(1.0);
    light.intensity = 1.0;
    light.direction = vec3(0.0, -1.0, 0.0);
    light.innerCone = 0.9;
    light.outerCone = 0.95;
    light.lightType = 0;
    light.castsShadow = 1;
    return light;
}

/**
 * Get material at index (fallback if SSBO not available)
 */
MaterialData get_material(int index) {
    return get_default_material();
}

#endif // PHOTON_SSBO_GLSL
