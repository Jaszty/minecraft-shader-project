# Photon Shaderpack for Iris 1.21.1

A modern, high-performance shaderpack inspired by SEUS PTGI, BSL, and Eclipse-Unstable.

## Features

### Lighting System (Photon-inspired)
- Fake indirect lighting with photon-like bounce behavior
- Energy-conserving diffuse + specular lighting
- Roughness-based reflections
- Transmission logic for translucent materials

### Ambient Occlusion
- Ground Truth Ambient Occlusion (GTAO) implementation
- Screen-space optimized with horizon angle calculations
- Configurable quality presets

### Shadows
- Soft shadows with PCF/PCSS filtering
- Cascaded Shadow Mapping (CSM)
- Peter-panning fix (GriAndEmin style)
- Configurable shadow bias

### Water Rendering
- Reflection and refraction
- Fresnel effect
- Wave distortion using procedural noise

### Sky & Atmosphere
- Procedural sky color gradient
- Sun and moon positioning
- Lightweight volumetric fog

### Post Processing
- Temporal Anti-Aliasing (TAA) with Halton sequence jitter
- Bloom effect
- ACES tonemapping
- Gamma correction

### Performance Utilities
- Optimized math functions
- SSBO-style data handling
- Modular include system

## Quality Presets

Edit `shaders/shader.properties` to change quality settings:

- **LOW**: Disabled TAA, reduced shadow resolution, no bloom
- **MEDIUM**: TAA enabled, standard shadows, basic bloom
- **HIGH**: Full features, maximum quality

## Installation

1. Install Iris Loader for Minecraft 1.21.1
2. Place this folder in `.minecraft/shaderpacks/`
3. Enable in video settings

## File Structure

```
/shaders/
  ├── gbuffers_terrain.glsl    - Terrain geometry pass
  ├── gbuffers_entities.glsl   - Entity rendering pass
  ├── gbuffers_sky.glsl        - Sky rendering pass
  ├── gbuffers_water.glsl      - Water rendering pass
  ├── composite.glsl           - Main composition pass
  ├── final.glsl               - Final post-processing
  ├── shadows.glsl             - Shadow map generation
  ├── deferred.glsl            - Deferred lighting calculations
  ├── lighting.glsl            - Lighting utilities
  ├── post/
  │     ├── taa.glsl           - Temporal anti-aliasing
  │     ├── bloom.glsl         - Bloom effect
  │     └── tonemap.glsl       - Tonemapping
  └── lib/
        ├── math.glsl          - Math utilities
        ├── lighting_utils.glsl - Lighting helper functions
        ├── shadows.glsl       - Shadow sampling utilities
        ├── noise.glsl         - Noise functions
        ├── ssbo.glsl          - SSBO structures
        ├── taa_jitter.glsl    - TAA jitter patterns
        └── gtao.glsl          - GTAO implementation
```

## Performance Tips

- Reduce shadow quality for FPS boost
- Disable TAA for competitive play
- Lower render quality scale for significant performance gain
- Use FSR for upscaling on lower-end GPUs

## License

MIT License - Free to use and modify
