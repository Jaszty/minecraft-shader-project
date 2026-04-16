// Photon Shaderpack - Sky GBuffer Pass
// Renders sky, sun, moon, and stars
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#version 460 compatibility

#define PHASE_GBUFFERS
#define GBUFFERS_SKY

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

uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 shadowAngle;
uniform float viewWidth;
uniform float viewHeight;
uniform float aspectRatio;
uniform float farPlane;
uniform int worldTime;
uniform int isNight;

uniform float skyTextureRed;
uniform float skyTextureGreen;
uniform float skyTextureBlue;

uniform sampler2D texture;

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
in vec3 fViewDirection;
in vec2 fTexCoord;
in float fDistance;

// ============================================================================
// VERTEX SHADER
// ============================================================================

void main_vertex() {
    // Sky is rendered at far plane
    vec4 viewPos = gbufferModelView * gl_Vertex;
    vec4 worldPos = gbufferModelViewInverse * viewPos;
    
    // Normalize to unit sphere for sky rendering
    fViewDirection = normalize(viewPos.xyz);
    fWorldPosition = worldPos.xyz;
    fViewPosition = viewPos.xyz;
    fTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    fDistance = length(viewPos.xyz);
    
    // Project to clip space at far plane
    vec4 clipPos = gbufferProjection * viewPos;
    clipPos.z = clipPos.w - 0.0001; // Ensure it's at far plane
    gl_Position = clipPos;
}

// ============================================================================
// SKY COLOR CALCULATION
// ============================================================================

vec3 calculate_sky_color(vec3 viewDir, float timeOfDay) {
    // Time-based sky colors
    vec3 noonColor = vec3(0.5, 0.7, 1.0);      // Bright blue
    vec3 sunsetColor = vec3(1.0, 0.5, 0.3);    // Orange/red
    vec3 nightColor = vec3(0.05, 0.05, 0.15);  // Dark blue/purple
    vec3 midnightColor = vec3(0.02, 0.02, 0.08);
    
    // Determine sun height for interpolation
    float sunHeight = sunPosition.y;
    
    // Interpolate between sky colors based on sun position
    vec3 skyColor;
    
    if (sunHeight > 0.3) {
        // Day time
        skyColor = noonColor;
    } else if (sunHeight > 0.0) {
        // Sunrise/sunset
        float t = smooth_step(0.0, 0.3, sunHeight);
        skyColor = mix(sunsetColor, noonColor, t);
    } else if (sunHeight > -0.3) {
        // Dusk/dawn
        float t = smooth_step(-0.3, 0.0, sunHeight);
        skyColor = mix(nightColor, sunsetColor, t);
    } else {
        // Night
        skyColor = nightColor;
    }
    
    // Apply Minecraft sky color modifiers
    skyColor *= vec3(skyTextureRed, skyTextureGreen, skyTextureBlue);
    
    return skyColor;
}

// ============================================================================
// SUN RENDERING
// ============================================================================

vec3 render_sun(vec3 viewDir, vec3 sunDir) {
    float cosAngle = dot(normalize(viewDir), normalize(sunDir));
    
    // Sun disk with soft edges
    float sunSize = 0.02; // ~1 degree
    float sunDisk = smooth_step(cos(sunSize), cos(sunSize * 0.5), cosAngle);
    
    // Sun glow (larger, softer)
    float glowSize = 0.1;
    float sunGlow = smooth_step(cos(glowSize), cos(glowSize * 0.3), cosAngle) * 0.3;
    
    // Sun color (warmer at sunset)
    vec3 sunColor = vec3(1.0, 0.95, 0.8);
    
    // Modify color based on sun height
    if (sunDir.y < 0.3 && sunDir.y > 0.0) {
        // Sunset - more orange/red
        sunColor = mix(sunColor, vec3(1.0, 0.5, 0.2), 1.0 - sunDir.y / 0.3);
    }
    
    return sunColor * (sunDisk + sunGlow);
}

// ============================================================================
// MOON RENDERING
// ============================================================================

vec3 render_moon(vec3 viewDir, vec3 moonDir) {
    float cosAngle = dot(normalize(viewDir), normalize(moonDir));
    
    // Moon disk
    float moonSize = 0.015;
    float moonDisk = smooth_step(cos(moonSize), cos(moonSize * 0.5), cosAngle);
    
    // Moon glow
    float glowSize = 0.05;
    float moonGlow = smooth_step(cos(glowSize), cos(glowSize * 0.3), cosAngle) * 0.2;
    
    // Moon color (cool white)
    vec3 moonColor = vec3(0.9, 0.95, 1.0);
    
    return moonColor * (moonDisk + moonGlow);
}

// ============================================================================
// STAR RENDERING
// ============================================================================

float render_stars(vec3 viewDir, float timeOfDay) {
    // Only visible at night
    if (timeOfDay > 0.7 || timeOfDay < 0.2) {
        // Use view direction as seed for consistent star positions
        vec3 dir = normalize(viewDir);
        
        // Create star field using hash function
        float starField = 0.0;
        
        // Multiple layers of stars
        for (int i = 0; i < 3; i++) {
            vec3 scaledDir = dir * (1.0 + float(i) * 0.5);
            vec3 gridPos = floor(scaledDir * 100.0);
            
            float starHash = hash(gridPos);
            float starBrightness = step(0.97, starHash);
            
            // Twinkle effect
            float twinkle = sin(worldTime * 0.01 + starHash * 6.28) * 0.5 + 0.5;
            
            starField += starBrightness * twinkle * (1.0 / float(i + 1));
        }
        
        return starField * 0.5;
    }
    
    return 0.0;
}

// ============================================================================
// CLOUD RENDERING (Procedural)
// ============================================================================

float render_clouds(vec3 viewDir, float cloudHeight) {
    // Ray-march through cloud layer
    vec3 rayDir = normalize(viewDir);
    
    // Calculate intersection with cloud plane
    float t = (cloudHeight - cameraPosition.y) / max(rayDir.y, 0.001);
    
    if (t < 0.0 || t > farPlane) return 0.0;
    
    vec3 cloudPos = cameraPosition + rayDir * t;
    
    // Sample noise for cloud density
    float cloudDensity = 0.0;
    
    // Multi-octave noise for clouds
    cloudDensity += fbm_2d(cloudPos.xz * 0.01, 4, 2.0, 0.5) * 1.0;
    cloudDensity += fbm_2d(cloudPos.xz * 0.02 + vec2(100.0), 3, 2.0, 0.5) * 0.5;
    
    // Threshold for cloud formation
    cloudDensity = smooth_step(0.4, 0.8, cloudDensity);
    
    return cloudDensity;
}

// ============================================================================
// FRAGMENT SHADER
// ============================================================================

void main_fragment() {
    vec3 viewDir = normalize(fViewDirection);
    
    // ========================================================================
    // SKY COLOR
    // ========================================================================
    
    // Calculate time of day (0-1 range)
    float timeOfDay = fract(float(worldTime) / 24000.0);
    
    vec3 skyColor = calculate_sky_color(viewDir, timeOfDay);
    
    // ========================================================================
    // CELESTIAL BODIES
    // ========================================================================
    
    vec3 sunDir = normalize(sunPosition);
    vec3 moonDir = normalize(moonPosition);
    
    vec3 sunContribution = render_sun(viewDir, sunDir);
    vec3 moonContribution = render_moon(viewDir, moonDir);
    
    // ========================================================================
    // STARS
    // ========================================================================
    
    float stars = render_stars(viewDir, timeOfDay);
    
    // ========================================================================
    // CLOUDS (Optional)
    // ========================================================================
    
    #ifdef ENABLE_CLOUDS
    float clouds = render_clouds(viewDir, 128.0); // Cloud height
    vec3 cloudColor = vec3(0.9, 0.9, 0.95);
    
    // Light clouds based on sun position
    float cloudLight = max(0.0, dot(viewDir, sunDir)) * 0.5 + 0.5;
    cloudColor *= cloudLight;
    
    skyColor = mix(skyColor, cloudColor, clouds * 0.8);
    #endif
    
    // ========================================================================
    // COMBINE ALL ELEMENTS
    // ========================================================================
    
    vec3 finalColor = skyColor + sunContribution + moonContribution;
    finalColor += vec3(stars);
    
    // Apply rain/fog desaturation
    #ifdef RAIN_EFFECT
    if (rainStrength > 0.0) {
        vec3 rainySky = mix(skyColor, vec3(0.3, 0.35, 0.4), rainStrength);
        finalColor = mix(finalColor, rainySky, rainStrength * 0.5);
    }
    #endif
    
    // ========================================================================
    // OUTPUT TO GBUFFERS
    // ========================================================================
    
    // Albedo: Store sky color
    gbufferAlbedo = vec4(finalColor, 1.0);
    
    // Normal: Store view direction for atmospheric calculations
    gbufferNormal = vec4(viewDir, 1.0);
    
    // Emission: Store sun/moon intensity
    float celestialIntensity = length(sunContribution + moonContribution);
    gbufferEmission = vec4(sunContribution + moonContribution, celestialIntensity);
    
    // Depth: Sky is at far plane
    gbufferDepth = vec4(fTexCoord, 1.0, 1.0);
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
