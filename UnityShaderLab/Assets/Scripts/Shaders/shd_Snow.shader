Shader "HLSL/Snow"
{
    Properties
    {
        [Header(Base Surface)]
        [MainColor] _BaseColor ("Base Color", Color) = (0.88, 0.93, 0.98, 1)
        _ColorVariation ("Noise Color Variation", Range(0, 1)) = 0.12

        [Header(Procedural Snow Volume)]
        _NoiseScale ("Noise Scale", Range(0.1, 12)) = 2.5
        _NoiseDisplacement ("Volume Displacement", Range(0, 0.5)) = 0.08
        _NoiseContrast ("Noise Contrast", Range(0.5, 2)) = 1.1
        _NoiseOffset ("Noise Offset", Vector) = (0, 0, 0, 0)
        _NormalStrength ("Procedural Normal Strength", Range(0, 3)) = 0.45

        [Header(Specular Lighting)]
        [HDR] _SpecColor ("Specular Color", Color) = (0.22, 0.25, 0.30, 1)
        _SpecIntensity ("Specular Intensity", Range(0, 5)) = 1
        _Smoothness ("Smoothness", Range(0, 1)) = 0.72

        [Header(Snow Dither Sparkles)]
        [HDR] _SparkleColor ("Sparkle Color", Color) = (1, 1, 1, 1)
        _SparkleScale ("Sparkle Density Scale", Range(1, 64)) = 18
        _SparkleSize ("Sparkle Size", Range(0.01, 0.3)) = 0.16
        _SparkleDensity ("Sparkle Density", Range(0, 1)) = 0.42
        _SparkleIntensity ("Sparkle Intensity", Range(0, 10)) = 2.0
        _SparkleViewPower ("View Angle Response", Range(0.1, 8)) = 2

        [Header(Fresnel)]
        [HDR] _FresnelColor ("Fresnel Color", Color) = (0.45, 0.62, 0.85, 1)
        _FresnelIntensity ("Fresnel Intensity", Range(0, 2)) = 0.12
        _FresnelPower ("Fresnel Power", Range(0.5, 8)) = 3
    }

    SubShader
    {
        Tags
        {
            "RenderType" = "Opaque"
            "RenderPipeline" = "UniversalPipeline"
            "Queue" = "Geometry"
        }

        LOD 300

        HLSLINCLUDE
        #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

        CBUFFER_START(UnityPerMaterial)
            half4 _BaseColor;
            half4 _SpecColor;
            half4 _SparkleColor;
            half4 _FresnelColor;
            float4 _NoiseOffset;

            half _ColorVariation;
            half _NoiseScale;
            half _NoiseDisplacement;
            half _NoiseContrast;
            half _NormalStrength;
            half _SpecIntensity;
            half _Smoothness;
            half _SparkleScale;
            half _SparkleSize;
            half _SparkleDensity;
            half _SparkleIntensity;
            half _SparkleViewPower;
            half _FresnelIntensity;
            half _FresnelPower;
        CBUFFER_END

        // ---------------------------------------------------------------------
        // Procedural 3D value noise and FBM. No external textures are required.
        // ---------------------------------------------------------------------
        float Hash31(float3 p)
        {
            p = frac(p * 0.1031);
            p += dot(p, p.yzx + 33.33);
            return frac((p.x + p.y) * p.z);
        }

        float ValueNoise3D(float3 p)
        {
            float3 cell = floor(p);
            float3 f = frac(p);
            f = f * f * (3.0 - 2.0 * f);

            float n000 = Hash31(cell + float3(0, 0, 0));
            float n100 = Hash31(cell + float3(1, 0, 0));
            float n010 = Hash31(cell + float3(0, 1, 0));
            float n110 = Hash31(cell + float3(1, 1, 0));
            float n001 = Hash31(cell + float3(0, 0, 1));
            float n101 = Hash31(cell + float3(1, 0, 1));
            float n011 = Hash31(cell + float3(0, 1, 1));
            float n111 = Hash31(cell + float3(1, 1, 1));

            float nx00 = lerp(n000, n100, f.x);
            float nx10 = lerp(n010, n110, f.x);
            float nx01 = lerp(n001, n101, f.x);
            float nx11 = lerp(n011, n111, f.x);
            float nxy0 = lerp(nx00, nx10, f.y);
            float nxy1 = lerp(nx01, nx11, f.y);
            return lerp(nxy0, nxy1, f.z);
        }

        float SnowFBM(float3 p)
        {
            float value = 0.0;
            float amplitude = 0.5;

            [unroll]
            for (int octave = 0; octave < 4; octave++)
            {
                value += ValueNoise3D(p) * amplitude;
                p = p * 2.03 + 17.17;
                amplitude *= 0.5;
            }

            return value / 0.9375;
        }

        float SnowHeight(float3 positionOS)
        {
            float3 noisePosition = positionOS * _NoiseScale + _NoiseOffset.xyz;
            float noiseValue = saturate(SnowFBM(noisePosition));
            noiseValue = pow(noiseValue, max(_NoiseContrast, 0.001));
            return (noiseValue * 2.0 - 1.0) * _NoiseDisplacement;
        }

        // Displaces existing mesh vertices. A sufficiently subdivided mesh is
        // required for a smooth result; this function does not create triangles.
        float3 ApplySnowDisplacementOS(float3 positionOS, float3 normalOS)
        {
            float height = SnowHeight(positionOS);
            return positionOS + normalize(normalOS) * height;
        }

        // Estimate the procedural surface gradient to add small-scale snow relief
        // to the lighting normal, independently of the mesh's vertex density.
        float3 CalculateSnowNormalOS(float3 positionOS, float3 normalOS)
        {
            float epsilon = max(0.001, 0.02 / max(_NoiseScale, 0.01));

            float hL = SnowHeight(positionOS - float3(epsilon, 0, 0));
            float hR = SnowHeight(positionOS + float3(epsilon, 0, 0));
            float hD = SnowHeight(positionOS - float3(0, epsilon, 0));
            float hU = SnowHeight(positionOS + float3(0, epsilon, 0));
            float hB = SnowHeight(positionOS - float3(0, 0, epsilon));
            float hF = SnowHeight(positionOS + float3(0, 0, epsilon));

            float3 gradient = float3(hR - hL, hU - hD, hF - hB) / (2.0 * epsilon);
            float3 baseNormal = normalize(normalOS);
            gradient -= baseNormal * dot(gradient, baseNormal);

            return normalize(baseNormal - gradient * _NormalStrength);
        }

        // ---------------------------------------------------------------------
        // Procedural point sparkles. Each cell can contain one small bright dot.
        // The pattern is generated in object space and remains attached to mesh.
        // ---------------------------------------------------------------------
        float Hash21(float2 p)
        {
            p = frac(p * float2(123.34, 456.21));
            p += dot(p, p + 45.32);
            return frac(p.x * p.y);
        }

        float2 GetSparkleCoordinates(float3 positionOS, float3 normalOS)
        {
            float3 n = normalize(normalOS);
            float3 referenceAxis = (abs(n.y) < 0.95)
                ? float3(0, 1, 0)
                : float3(1, 0, 0);

            float3 tangent = normalize(cross(referenceAxis, n));
            float3 bitangent = normalize(cross(n, tangent));

            return float2(dot(positionOS, tangent), dot(positionOS, bitangent)) * _SparkleScale;
        }

        float SnowSparkleMask(float2 coordinates)
        {
            float2 cell = floor(coordinates);
            float2 local = frac(coordinates);

            float cellRandom = Hash21(cell);
            float enabled = step(1.0 - _SparkleDensity, cellRandom);

            // Keep each point away from cell borders so individual dots stay round.
            float2 randomPoint = float2(
                Hash21(cell + 17.17),
                Hash21(cell + 39.73)
            );
            randomPoint = lerp(0.25, 0.75, randomPoint);

            float distanceToPoint = length(local - randomPoint);
            float radius = max(_SparkleSize, 0.001);
            float antiAliasing = max(fwidth(distanceToPoint), 0.001);
            float dotMask = 1.0 - smoothstep(
                max(radius - antiAliasing, 0.0),
                radius + antiAliasing,
                distanceToPoint
            );

            return dotMask * enabled;
        }

        ENDHLSL

        // ---------------------------------------------------------------------
        // Forward Lit
        // ---------------------------------------------------------------------
        Pass
        {
            Name "ForwardLit"
            Tags { "LightMode" = "UniversalForward" }

            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex SnowVert
            #pragma fragment SnowFrag

            #pragma multi_compile _ _FORWARD_PLUS
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
            #pragma multi_compile _ _ADDITIONAL_LIGHTS_VERTEX _ADDITIONAL_LIGHTS
            #pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
            #pragma multi_compile_fragment _ _SHADOWS_SOFT
            #pragma multi_compile_fog
            #pragma multi_compile_instancing

            #define _SPECULAR_SETUP 1
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

            struct Attributes
            {
                float4 positionOS : POSITION;
                float3 normalOS : NORMAL;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float3 positionWS : TEXCOORD0;
                float3 positionOS : TEXCOORD1;
                half3 normalOS : TEXCOORD2;
                half fogFactor : TEXCOORD3;
                UNITY_VERTEX_INPUT_INSTANCE_ID
                UNITY_VERTEX_OUTPUT_STEREO
            };

            Varyings SnowVert(Attributes IN)
            {
                Varyings OUT = (Varyings)0;
                UNITY_SETUP_INSTANCE_ID(IN);
                UNITY_TRANSFER_INSTANCE_ID(IN, OUT);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(OUT);

                float3 displacedPositionOS = ApplySnowDisplacementOS(IN.positionOS.xyz, IN.normalOS);
                VertexPositionInputs positionInputs = GetVertexPositionInputs(displacedPositionOS);

                OUT.positionCS = positionInputs.positionCS;
                OUT.positionWS = positionInputs.positionWS;
                OUT.positionOS = IN.positionOS.xyz;
                OUT.normalOS = IN.normalOS;
                OUT.fogFactor = ComputeFogFactor(positionInputs.positionCS.z);
                return OUT;
            }

            half4 SnowFrag(Varyings IN) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(IN);
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(IN);

                float3 normalOS = CalculateSnowNormalOS(IN.positionOS, IN.normalOS);
                half3 normalWS = NormalizeNormalPerPixel(TransformObjectToWorldNormal(normalOS));
                half3 viewDirectionWS = GetWorldSpaceNormalizeViewDir(IN.positionWS);

                float noiseValue = saturate(SnowFBM(IN.positionOS * _NoiseScale + _NoiseOffset.xyz));
                half colorVariation = lerp(1.0h - _ColorVariation, 1.0h + _ColorVariation, noiseValue);
                half3 albedo = _BaseColor.rgb * colorVariation;

                float2 sparkleCoordinates = GetSparkleCoordinates(IN.positionOS, normalOS);
                half sparkleMask = SnowSparkleMask(sparkleCoordinates);
                half sparkleView = pow(saturate(1.0h - dot(normalWS, viewDirectionWS)), _SparkleViewPower);
                half sparkleVisibility = lerp(0.55h, 1.0h, sparkleView);
                half3 sparkleEmission = _SparkleColor.rgb * (sparkleMask * sparkleVisibility * _SparkleIntensity);

                half fresnel = 1.0h - saturate(dot(normalWS, viewDirectionWS));
                half3 fresnelEmission = _FresnelColor.rgb * (pow(fresnel, _FresnelPower) * _FresnelIntensity);

                InputData inputData = (InputData)0;
                inputData.positionWS = IN.positionWS;
                inputData.positionCS = IN.positionCS;
                inputData.normalWS = normalWS;
                inputData.viewDirectionWS = viewDirectionWS;
                inputData.shadowCoord = TransformWorldToShadowCoord(IN.positionWS);
                inputData.fogCoord = IN.fogFactor;
                inputData.vertexLighting = VertexLighting(IN.positionWS, normalWS);
                inputData.bakedGI = SampleSH(normalWS);
                inputData.normalizedScreenSpaceUV = GetNormalizedScreenSpaceUV(IN.positionCS);
                inputData.shadowMask = half4(1, 1, 1, 1);

                // This material has no normal texture. Build a stable tangent frame
                // from the procedural world normal for URP's InputData structure.
                half3 referenceAxis = (abs(normalWS.y) < 0.95h)
                    ? half3(0, 1, 0)
                    : half3(1, 0, 0);
                half3 tangentWS = normalize(cross(referenceAxis, normalWS));
                half3 bitangentWS = normalize(cross(normalWS, tangentWS));
                inputData.tangentToWorld = half3x3(tangentWS, bitangentWS, normalWS);

                SurfaceData surfaceData = (SurfaceData)0;
                surfaceData.albedo = albedo;
                surfaceData.specular = saturate(_SpecColor.rgb * _SpecIntensity);
                surfaceData.metallic = 0.0h;
                surfaceData.smoothness = saturate(_Smoothness);
                surfaceData.normalTS = half3(0, 0, 1);
                surfaceData.emission = sparkleEmission + fresnelEmission;
                surfaceData.occlusion = 1.0h;
                surfaceData.alpha = _BaseColor.a;
                surfaceData.clearCoatMask = 0.0h;
                surfaceData.clearCoatSmoothness = 0.0h;

                half4 color = UniversalFragmentPBR(inputData, surfaceData);
                color.rgb = MixFog(color.rgb, IN.fogFactor);
                return color;
            }
            ENDHLSL
        }

        // ---------------------------------------------------------------------
        // Shadow Caster - uses the same procedural displacement.
        // ---------------------------------------------------------------------
        Pass
        {
            Name "ShadowCaster"
            Tags { "LightMode" = "ShadowCaster" }
            ZWrite On
            ZTest LEqual
            ColorMask 0

            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex SnowShadowVert
            #pragma fragment SnowShadowFrag
            #pragma multi_compile_vertex _ _CASTING_PUNCTUAL_LIGHT_SHADOW
            #pragma multi_compile_instancing

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Shadows.hlsl"

            float3 _LightDirection;
            float3 _LightPosition;

            struct ShadowAttributes
            {
                float4 positionOS : POSITION;
                float3 normalOS : NORMAL;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct ShadowVaryings
            {
                float4 positionCS : SV_POSITION;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            ShadowVaryings SnowShadowVert(ShadowAttributes IN)
            {
                ShadowVaryings OUT;
                UNITY_SETUP_INSTANCE_ID(IN);
                UNITY_TRANSFER_INSTANCE_ID(IN, OUT);

                float3 displacedPositionOS = ApplySnowDisplacementOS(IN.positionOS.xyz, IN.normalOS);
                float3 positionWS = TransformObjectToWorld(displacedPositionOS);
                float3 normalWS = TransformObjectToWorldNormal(IN.normalOS);

                #if _CASTING_PUNCTUAL_LIGHT_SHADOW
                    float3 lightDirectionWS = normalize(_LightPosition - positionWS);
                #else
                    float3 lightDirectionWS = _LightDirection;
                #endif

                float4 positionCS = TransformWorldToHClip(
                    ApplyShadowBias(positionWS, normalWS, lightDirectionWS)
                );
                OUT.positionCS = ApplyShadowClamping(positionCS);
                return OUT;
            }

            half4 SnowShadowFrag(ShadowVaryings IN) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(IN);
                return 0;
            }
            ENDHLSL
        }

        // ---------------------------------------------------------------------
        // Depth Normals - includes procedural normal variation.
        // ---------------------------------------------------------------------
        Pass
        {
            Name "DepthNormals"
            Tags { "LightMode" = "DepthNormals" }
            ZWrite On

            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex SnowDepthNormalsVert
            #pragma fragment SnowDepthNormalsFrag
            #pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT
            #pragma multi_compile_instancing

            struct DepthNormalsAttributes
            {
                float4 positionOS : POSITION;
                float3 normalOS : NORMAL;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct DepthNormalsVaryings
            {
                float4 positionCS : SV_POSITION;
                float3 positionOS : TEXCOORD0;
                half3 normalOS : TEXCOORD1;
                UNITY_VERTEX_INPUT_INSTANCE_ID
                UNITY_VERTEX_OUTPUT_STEREO
            };

            DepthNormalsVaryings SnowDepthNormalsVert(DepthNormalsAttributes IN)
            {
                DepthNormalsVaryings OUT = (DepthNormalsVaryings)0;
                UNITY_SETUP_INSTANCE_ID(IN);
                UNITY_TRANSFER_INSTANCE_ID(IN, OUT);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(OUT);

                float3 displacedPositionOS = ApplySnowDisplacementOS(IN.positionOS.xyz, IN.normalOS);
                OUT.positionCS = TransformObjectToHClip(displacedPositionOS);
                OUT.positionOS = IN.positionOS.xyz;
                OUT.normalOS = IN.normalOS;
                return OUT;
            }

            half4 SnowDepthNormalsFrag(DepthNormalsVaryings IN) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(IN);
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(IN);

                float3 normalOS = CalculateSnowNormalOS(IN.positionOS, IN.normalOS);
                half3 normalWS = NormalizeNormalPerPixel(TransformObjectToWorldNormal(normalOS));

                #if defined(_GBUFFER_NORMALS_OCT)
                    float2 octNormalWS = PackNormalOctQuadEncode(normalWS);
                    float2 remappedOctNormalWS = saturate(octNormalWS * 0.5 + 0.5);
                    half3 packedNormalWS = PackFloat2To888(remappedOctNormalWS);
                    return half4(packedNormalWS, 0.0h);
                #else
                    return half4(normalWS, 0.0h);
                #endif
            }
            ENDHLSL
        }

        // ---------------------------------------------------------------------
        // Depth Only - matches the procedural vertex displacement.
        // ---------------------------------------------------------------------
        Pass
        {
            Name "DepthOnly"
            Tags { "LightMode" = "DepthOnly" }
            ZWrite On
            ColorMask 0

            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex SnowDepthVert
            #pragma fragment SnowDepthFrag
            #pragma multi_compile_instancing

            struct DepthAttributes
            {
                float4 positionOS : POSITION;
                float3 normalOS : NORMAL;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct DepthVaryings
            {
                float4 positionCS : SV_POSITION;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            DepthVaryings SnowDepthVert(DepthAttributes IN)
            {
                DepthVaryings OUT;
                UNITY_SETUP_INSTANCE_ID(IN);
                UNITY_TRANSFER_INSTANCE_ID(IN, OUT);

                float3 displacedPositionOS = ApplySnowDisplacementOS(IN.positionOS.xyz, IN.normalOS);
                OUT.positionCS = TransformObjectToHClip(displacedPositionOS);
                return OUT;
            }

            half4 SnowDepthFrag(DepthVaryings IN) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(IN);
                return 0;
            }
            ENDHLSL
        }
    }

    FallBack Off
}
