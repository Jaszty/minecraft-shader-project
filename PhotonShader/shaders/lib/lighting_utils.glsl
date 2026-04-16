// Photon Shaderpack - Lighting Utilities Library
// Advanced lighting calculations including photon-inspired indirect lighting
// Compatible with Iris 1.21.1 / OpenGL 4.5+

#ifndef PHOTON_LIGHTING_UTILS_GLSL
#define PHOTON_LIGHTING_UTILS_GLSL

#include "lib/math.glsl"
#include "lib/noise.glsl"

// ============================================================================
// PHYSICALLY BASED LIGHTING CONSTANTS
// ============================================================================

const float PI = 3.14159265359;
const float INV_PI = 0.31830988618;
const float TWO_PI = 6.28318530718;

// Fresnel approximation constants
const vec3 F_DIELECTRIC = vec3(0.04);

// ============================================================================
// ENERGY CONSERVATION
// ============================================================================

/**
 * Ensure reflected + diffuse energy doesn't exceed incoming
 * Uses Schlick approximation for energy conservation
 */
vec3 energy_conservation(vec3 baseColor, float metallic, float roughness) {
    // Dielectric contribution (non-metallic part)
    vec3 F0 = mix(F_DIELECTRIC, baseColor, metallic);
    
    // Energy lost to specular reflection
    float specularEnergy = max(max(F0.r, F0.g), F0.b);
    
    // Remaining energy for diffuse
    float diffuseEnergy = 1.0 - specularEnergy;
    
    return vec3(diffuseEnergy);
}

// ============================================================================
// FRESNEL EQUATIONS
// ============================================================================

/**
 * Schlick Fresnel approximation
 * Fast and accurate for most materials
 */
vec3 fresnel_schlick(float cosTheta, vec3 F0) {
    // Clamp cosTheta to avoid artifacts at grazing angles
    cosTheta = clamp(cosTheta, 0.0, 1.0);
    
    // Schlick approximation: F = F0 + (1 - F0)(1 - cosθ)^5
    return F0 + (1.0 - F0) * pow(1.0 - cosTheta, 5.0);
}

/**
 * Schlick Fresnel with roughness modification
 * Better for rough surfaces
 */
vec3 fresnel_schlick_roughness(float cosTheta, vec3 F0, float roughness) {
    cosTheta = clamp(cosTheta, 0.0, 1.0);
    
    // Modify F0 based on roughness for better energy conservation
    vec3 F0_modified = F0 + (max(vec3(1.0 - roughness), F0) - F0) * pow(1.0 - cosTheta, 5.0);
    
    return F0 + (1.0 - F0) * pow(1.0 - cosTheta, 5.0);
}

// ============================================================================
// NORMAL DISTRIBUTION FUNCTIONS (NDF)
// ============================================================================

/**
 * GGX/Trowbridge-Reitz Normal Distribution Function
 * Industry standard for PBR rendering
 */
float distribution_ggx(vec3 N, vec3 H, float roughness) {
    float a = roughness * roughness;
    float a2 = a * a;
    
    float NdotH = max(dot(N, H), 0.0);
    float NdotH2 = NdotH * NdotH;
    
    float denom = (NdotH2 * (a2 - 1.0) + 1.0);
    denom = PI * denom * denom;
    
    return a2 / max(denom, 1e-7);
}

/**
 * Beckmann NDF
 * Alternative to GGX, sharper highlights
 */
float distribution_beckmann(vec3 N, vec3 H, float roughness) {
    float a = roughness * roughness;
    float a2 = a * a;
    
    float NdotH = max(dot(N, H), 0.0);
    float NdotH2 = NdotH * NdotH;
    
    if (NdotH2 < 1e-7) return 0.0;
    
    float exponent = -(1.0 - NdotH2) / (a2 * NdotH2);
    return exp(exponent) / (PI * a2 * NdotH2 * NdotH2);
}

/**
 * Blinn-Phong NDF
 * Legacy but still useful for certain effects
 */
float distribution_blinn_phong(vec3 N, vec3 H, float shininess) {
    float NdotH = max(dot(N, H), 0.0);
    return pow(NdotH, shininess) * (shininess + 2.0) * INV_PI;
}

// ============================================================================
// GEOMETRY/SHADOWING FUNCTIONS
// ============================================================================

/**
 * Smith Geometry function with GGX
 * Accounts for microfacet shadowing/masking
 */
float geometry_schlick_ggx(float NdotV, float roughness) {
    float r = roughness + 1.0;
    float k = (r * r) / 8.0;
    
    return NdotV / (NdotV * (1.0 - k) + k);
}

/**
 * Full Smith geometry with both view and light directions
 */
float geometry_smith(vec3 N, vec3 V, vec3 L, float roughness) {
    float NdotV = max(dot(N, V), 0.0);
    float NdotL = max(dot(N, L), 0.0);
    
    float ggx2 = geometry_schlick_ggx(NdotV, roughness);
    float ggx1 = geometry_schlick_ggx(NdotL, roughness);
    
    return ggx1 * ggx2;
}

/**
 * Height-correlated Smith geometry (more accurate)
 */
float geometry_height_correlated(vec3 N, vec3 V, vec3 L, float roughness) {
    float a = roughness * roughness;
    
    float NdotV = max(dot(N, V), 0.0);
    float NdotL = max(dot(N, L), 0.0);
    
    if (NdotV <= 0.0 || NdotL <= 0.0) return 0.0;
    
    float tanThetaV = sqrt(1.0 - NdotV * NdotV) / NdotV;
    float tanThetaL = sqrt(1.0 - NdotL * NdotL) / NdotL;
    
    float chiV = (1.0 - 1.259 * tanThetaV) / (1.0 + 0.418 * tanThetaV);
    float chiL = (1.0 - 1.259 * tanThetaL) / (1.0 + 0.418 * tanThetaL);
    
    float Gv = chiV / (a * tanThetaV + 1.0);
    float Gl = chiL / (a * tanThetaL + 1.0);
    
    return Gv * Gl;
}

// ============================================================================
// DIFFUSE LIGHTING
// ============================================================================

/**
 * Lambertian diffuse
 * Simple, energy-conserving diffuse model
 */
vec3 diffuse_lambert(vec3 albedo, vec3 radiance, float NdotL) {
    return albedo * radiance * NdotL * INV_PI;
}

/**
 * Oren-Nayar diffuse
 * Accounts for surface roughness in diffuse reflection
 * More accurate for rough surfaces
 */
vec3 diffuse_oren_nayar(vec3 albedo, vec3 radiance, vec3 N, vec3 V, vec3 L, float roughness) {
    float NdotL = max(dot(N, L), 0.0);
    float NdotV = max(dot(N, V), 0.0);
    
    if (NdotL <= 0.0) return vec3(0.0);
    
    float alpha = max(roughness, 0.01);
    float sigma = alpha * alpha;
    
    float A = 1.0 - 0.5 * sigma / (sigma + 0.33);
    float B = 0.45 * sigma / (sigma + 0.09);
    
    float VdotL = dot(V, L);
    float theta_r = acos(NdotV);
    float theta_i = acos(NdotL);
    
    float sin_theta_i = sqrt(1.0 - NdotL * NdotL);
    float sin_theta_r = sqrt(1.0 - NdotV * NdotV);
    
    float sin_alpha = max(sin_theta_i, sin_theta_r);
    float tan_beta = min(sin_theta_i, sin_theta_r) / max(VdotL, 1e-7);
    
    float diffuse = A + B * max(0.0, VdotL) * sin_alpha * tan_beta;
    
    return albedo * radiance * NdotL * INV_PI * diffuse;
}

/**
 * Disney diffuse (Burley)
 * Subsurface-like scattering effect
 */
vec3 diffuse_disney(vec3 albedo, vec3 radiance, vec3 N, vec3 V, vec3 L, float subsurface) {
    float NdotL = max(dot(N, L), 0.0);
    float NdotV = max(dot(N, V), 0.0);
    float LdotV = dot(L, V);
    
    if (NdotL <= 0.0) return vec3(0.0);
    
    float energyBias = 0.5 * subsurface;
    float energyFactor = 1.0 - 0.5 * subsurface;
    float Fd90 = energyBias + 2.0 * sqr(LdotV) * subsurface;
    
    float Fd = mix(1.0, Fd90, pow(1.0 - NdotL, 5.0)) * 
               mix(1.0, Fd90, pow(1.0 - NdotV, 5.0));
    
    return albedo * radiance * NdotL * INV_PI * Fd * energyFactor;
}

// ============================================================================
// SPECULAR LIGHTING
// ============================================================================

/**
 * Cook-Torrance BRDF specular component
 * Full PBR specular calculation
 */
vec3 specular_cook_torrance(vec3 N, vec3 V, vec3 L, vec3 albedo, float metallic, float roughness) {
    // Half vector
    vec3 H = normalize(V + L);
    
    // Fresnel term
    vec3 F0 = mix(F_DIELECTRIC, albedo, metallic);
    vec3 F = fresnel_schlick_roughness(max(dot(H, V), 0.0), F0, roughness);
    
    // Normal distribution
    float D = distribution_ggx(N, H, roughness);
    
    // Geometry/shadowing
    float G = geometry_smith(N, V, L, roughness);
    
    // Specular BRDF
    vec3 numerator = D * G * F;
    float denominator = 4.0 * max(dot(N, V), 0.0) * max(dot(N, L), 0.0) + 1e-5;
    
    return numerator / denominator;
}

// ============================================================================
// PHOTON-INSPIRED INDIRECT LIGHTING
// ============================================================================

/**
 * Simulate photon bounce direction based on material properties
 * Returns approximate indirect lighting contribution
 */
vec3 photon_bounce_direction(vec3 N, vec3 V, vec3 L, float roughness, float metallic) {
    // Perfect reflection direction
    vec3 R = reflect(-L, N);
    
    // Perturb based on roughness (simulates microfacet scattering)
    float spread = roughness * 0.5;
    vec3 perturbation = normalize(vec3(
        hash(gl_FragCoord.xy + gl_FragCoord.yx) - 0.5,
        hash(gl_FragCoord.yx + gl_FragCoord.xy) - 0.5,
        hash(gl_FragCoord.xyxy) - 0.5
    ));
    
    R = normalize(R + perturbation * spread);
    
    // Blend with diffuse direction for non-metallic surfaces
    if (metallic < 0.5) {
        R = normalize(mix(N, R, 1.0 - metallic));
    }
    
    return R;
}

/**
 * Fake global illumination using photon-inspired approach
 * Simulates light bouncing off nearby surfaces
 */
vec3 fake_gi_photon(vec3 N, vec3 V, vec3 albedo, float roughness, float metallic, 
                    vec3 skyColor, vec3 ambientColor) {
    // Get approximate bounce direction
    vec3 bounceDir = photon_bounce_direction(N, V, -V, roughness, metallic);
    
    // Sample environment (simplified)
    float skyFactor = max(bounceDir.y, 0.0);
    vec3 indirectLight = mix(ambientColor, skyColor, skyFactor);
    
    // Color bleeding from surface
    vec3 bleedColor = albedo * 0.1;
    indirectLight += bleedColor;
    
    // Roughness-based falloff
    float giIntensity = 1.0 - roughness * 0.5;
    
    return indirectLight * giIntensity;
}

/**
 * Screen-space indirect lighting approximation
 * Uses depth and normal buffers for nearby surface approximation
 */
vec3 ss_indirect_lighting(sampler2D depthTexture, sampler2D normalTexture,
                          vec2 uv, vec3 N, vec3 V, vec3 albedo, float roughness) {
    vec3 indirect = vec3(0.0);
    float totalWeight = 0.0;
    
    // Sample nearby pixels for indirect contribution
    const int samples = 4;
    const float radius = 0.02;
    
    for (int i = 0; i < samples; i++) {
        float angle = float(i) / float(samples) * TWO_PI;
        vec2 offset = vec2(cos(angle), sin(angle)) * radius;
        vec2 sampleUv = uv + offset;
        
        if (sampleUv.x >= 0.0 && sampleUv.x <= 1.0 && 
            sampleUv.y >= 0.0 && sampleUv.y <= 1.0) {
            
            float sampleDepth = texture(depthTexture, sampleUv).r;
            vec3 sampleNormal = texture(normalTexture, sampleUv).xyz * 2.0 - 1.0;
            
            float depthDiff = abs(sampleDepth - texture(depthTexture, uv).r);
            
            if (depthDiff < 0.1) {
                // Weight based on normal similarity
                float normalWeight = max(0.0, dot(N, sampleNormal));
                indirect += albedo * normalWeight;
                totalWeight += normalWeight;
            }
        }
    }
    
    if (totalWeight > 0.0) {
        indirect /= totalWeight;
        indirect *= 0.3; // GI intensity
    }
    
    return indirect;
}

// ============================================================================
// AMBIENT OCCLUSION UTILITIES
// ============================================================================

/**
 * Apply AO to lighting
 */
vec3 apply_ao(vec3 color, float ao) {
    return color * ao;
}

/**
 * Color-grade AO for more natural look
 */
float grade_ao(float ao, float strength) {
    return mix(1.0, ao, strength);
}

// ============================================================================
// LIGHT ATTENUATION
// ============================================================================

/**
 * Physically correct light attenuation
 */
float attenuation_physical(float distance, float range) {
    if (distance >= range) return 0.0;
    
    float factor = distance / range;
    float factor2 = factor * factor;
    
    return max(0.0, 1.0 - factor2) * max(0.0, 1.0 - factor2);
}

/**
 * Smooth light attenuation
 */
float attenuation_smooth(float distance, float range) {
    if (distance >= range) return 0.0;
    return smooth_step(range, 0.0, distance);
}

#endif // PHOTON_LIGHTING_UTILS_GLSL
