# Unity Shader Lab

![Unity](https://img.shields.io/badge/Unity-222222?logo=unity&logoColor=white)
![Direct3D 12](https://img.shields.io/badge/C%23-68217A?&logo=csharp&logoColor=white)
![HLSL](https://img.shields.io/badge/HLSL-68215A?&logoColor=white)


A collection of real-time shader experiments and procedural rendering techniques developed with Unity 6 and the Universal Render Pipeline (URP).

## Overview

This repository is a practical graphics programming lab focused on custom HLSL shaders, procedural materials, real-time effects, and mesh generation in Unity.

The project explores how rendering techniques can be implemented and combined through small, focused experiments.

## Features

### Shader Development

- Custom HLSL shaders for the Universal Render Pipeline.
- URP Lit shading using the physically based rendering workflow.
- Procedural noise for surface detail and vertex displacement.
- Animated UV distortion and ripple effects.
- Directional and radial vertex wave animation.
- Procedural sparkle patterns and roughness controls.
- Fresnel and specular effects.


### Procedural Geometry

- Runtime generation of Plane and UV Sphere meshes.
- Configurable mesh resolution and subdivisions.
- Generated UVs, normals, and tangents.
- Geometry suitable for vertex displacement experiments.


## Shader Showcase

A compact gallery of shader experiments. Each entry links to its MP4 demo stored in `docs/videos/`.

<table>
  <tr>
    <td align="center" width="33%">
      <strong>Water</strong><br/>
      <sub>Procedural ripples, UV distortion, vertex waves, and PBR lighting.</sub><br/><br/>
      <a href="docs/videos/water.mp4">▶ Watch MP4</a><br/>
      <sub><code>shd_Water.shader</code></sub>
    </td>
    <td align="center" width="33%">
      <strong>Snow</strong><br/>
      <sub>Procedural noise, surface displacement, roughness, and sparkle details.</sub><br/><br/>
      <a href="docs/videos/snow.mp4">▶ Watch MP4</a><br/>
      <sub><code>shd_Snow.shader</code></sub>
    </td>
  </tr>
</table>

## Procedural Mesh Generator

`ProceduralMeshGenerator.cs` provides a reusable component for generating mesh geometry used by the shader experiments.

Supported primitives:

- **Plane:** configurable width, depth, and subdivisions.
- **UV Sphere:** configurable radius, longitude, and latitude segments.

The generated subdivisions provide additional vertices for vertex displacement. This is CPU-side mesh generation, not GPU hardware tessellation.
