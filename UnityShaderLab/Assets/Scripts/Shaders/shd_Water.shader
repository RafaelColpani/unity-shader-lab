Shader "HLSL/Water"
{
    Properties
    {
        [Header(Base Surface)]
        [MainColor] _BaseColor ("Base Color", Color) = (0.12, 0.38, 0.48, 0.685)

        [Header(Ripple Effect)]
        _RippleTex ("Ripple Texture", 2D) = "black" {}
        _RippleColor ("Ripple Color", Color) = (0.55, 0.82, 1.0, 0.5)
        _RippleOpenEffect ("Ripple Open", Range(0.01, 0.1)) = 0.0415
        _RippleCloseEffect ("Ripple Close", Range(0.1, 1.0)) = 0.646
        _RippleIntensity ("Ripple Distortion", Range(0.1, 15.0)) = 9.9
        _RipplePosAnimation ("Ripple Center Offset (UV)", Vector) = (0, 0, 0, 0)
        _RippleSpeed ("Ripple Animation Speed", Range(0.1, 1.0)) = 0.377

        [Header(Vertex Waves)]
        [Enum(Off, 0, Ripple, 1, Directional, 2)] _VertexWaveMode ("Vertex Wave Mode", Float) = 1
        _VertexWaveAmplitude ("Wave Amplitude", Range(0.0, 0.5)) = 0.08
        _VertexWaveFrequency ("Wave Frequency", Range(0.1, 20.0)) = 6.0
        _VertexWaveSpeed ("Directional Wave Speed", Range(0.0, 5.0)) = 1.0
        _VertexWaveDirection ("Wave Direction (X, Z)", Vector) = (1, 0, 0, 0)

        [Header(Lighting)]
        _NormalMap ("Normal Map", 2D) = "bump" {}
        _NormalScale ("Normal Scale", Range(0, 2)) = 1.0
        _Metallic ("Metallic", Range(0, 1)) = 0.0
        _Smoothness ("Smoothness", Range(0, 1)) = 0.9
    }

    SubShader
    {
        Tags
        {
            "RenderPipeline" = "UniversalPipeline"
            "RenderType" = "Transparent"
            "Queue" = "Transparent"
            "IgnoreProjector" = "True"
        }

        LOD 300

        Pass
        {
            Name "ForwardLit"
            Tags { "LightMode" = "UniversalForward" }

            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            Cull Back

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex vert
            #pragma fragment frag

            #pragma multi_compile_instancing
            #pragma multi_compile_fog
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
            #pragma multi_compile _ _ADDITIONAL_LIGHTS_VERTEX _ADDITIONAL_LIGHTS
            #pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
            #pragma multi_compile_fragment _ _SHADOWS_SOFT
            #pragma multi_compile_fragment _ _SCREEN_SPACE_OCCLUSION
            #pragma multi_compile_fragment _ _LIGHT_COOKIES
            #pragma multi_compile _ _CLUSTER_LIGHT_LOOP
            #pragma multi_compile_fragment _ _REFLECTION_PROBE_BLENDING
            #pragma multi_compile_fragment _ _REFLECTION_PROBE_BOX_PROJECTION

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

            TEXTURE2D(_RippleTex);
            SAMPLER(sampler_RippleTex);
            TEXTURE2D(_NormalMap);
            SAMPLER(sampler_NormalMap);

            CBUFFER_START(UnityPerMaterial)
                half4 _BaseColor;
                float4 _RippleTex_ST;
                float4 _NormalMap_ST;
                half4 _RippleColor;
                half _RippleOpenEffect;
                half _RippleCloseEffect;
                half _RippleIntensity;
                float4 _RipplePosAnimation;
                half _RippleSpeed;
                half _VertexWaveMode;
                half _VertexWaveAmplitude;
                half _VertexWaveFrequency;
                half _VertexWaveSpeed;
                float4 _VertexWaveDirection;
                half _NormalScale;
                half _Metallic;
                half _Smoothness;
            CBUFFER_END

            struct Attributes
            {
                float4 positionOS : POSITION;
                float3 normalOS : NORMAL;
                float4 tangentOS : TANGENT;
                float2 uv : TEXCOORD0;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float3 positionWS : TEXCOORD0;
                float3 normalWS : TEXCOORD1;
                float4 tangentWS : TEXCOORD2;
                float2 uv : TEXCOORD3;
                half fogFactor : TEXCOORD4;
                UNITY_VERTEX_INPUT_INSTANCE_ID
                UNITY_VERTEX_OUTPUT_STEREO
            };

            // Shared radial ripple mask used by both the texture distortion and the ripple-following vertex wave.
            half GetRippleMask(float2 uv, out half rippleTimer, out float2 centeredUV)
            {
                rippleTimer = frac(_Time.y * _RippleSpeed);

                // This offset changes only the ripple center. It does not modify the mesh UVs or texture tiling.
                centeredUV = uv * 2.0 - 1.0 - _RipplePosAnimation.xy;

                half distanceFromCenter = length(centeredUV);
                half outside = 1.0h - smoothstep(
                    distanceFromCenter - _RippleCloseEffect,
                    distanceFromCenter + _RippleOpenEffect,
                    rippleTimer
                );

                return saturate(outside * (1.0h - outside) * 4.0h);
            }

            // Returns displacement along the mesh normal.
            // The directional mode uses the object's local XZ plane, suitable for a horizontal water mesh.
            float GetVertexWaveHeight(float3 positionOS, float2 uv)
            {
                if (_VertexWaveMode < 0.5h || _VertexWaveAmplitude <= 0.0h)
                    return 0.0;

                if (_VertexWaveMode < 1.5h)
                {
                    half rippleTimer;
                    float2 centeredUV;
                    half rippleMask = GetRippleMask(uv, rippleTimer, centeredUV);
                    half radius = length(centeredUV);
                    half phase = (radius - rippleTimer) * _VertexWaveFrequency * 6.28318530718 + 1.57079632679;

                    return sin(phase) * rippleMask * _VertexWaveAmplitude;
                }

                float2 direction = _VertexWaveDirection.xz;
                float directionLength = length(direction);
                direction = directionLength > 0.0001 ? direction / directionLength : float2(1.0, 0.0);

                float phaseDirectional = dot(positionOS.xz, direction) * _VertexWaveFrequency
                    - _Time.y * _VertexWaveSpeed * 6.28318530718;

                return sin(phaseDirectional) * _VertexWaveAmplitude;
            }

            Varyings vert(Attributes IN)
            {
                Varyings OUT;

                UNITY_SETUP_INSTANCE_ID(IN);
                UNITY_TRANSFER_INSTANCE_ID(IN, OUT);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(OUT);

                float3 displacedPositionOS = IN.positionOS.xyz;
                float waveHeight = GetVertexWaveHeight(displacedPositionOS, IN.uv);
                displacedPositionOS += IN.normalOS * waveHeight;

                VertexPositionInputs positionInputs = GetVertexPositionInputs(displacedPositionOS);
                VertexNormalInputs normalInputs = GetVertexNormalInputs(IN.normalOS, IN.tangentOS);

                OUT.positionCS = positionInputs.positionCS;
                OUT.positionWS = positionInputs.positionWS;
                OUT.normalWS = normalInputs.normalWS;
                OUT.tangentWS = float4(normalInputs.tangentWS, IN.tangentOS.w * GetOddNegativeScale());
                OUT.uv = IN.uv;
                OUT.fogFactor = ComputeFogFactor(positionInputs.positionCS.z);

                return OUT;
            }

            half4 frag(Varyings IN) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(IN);
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(IN);

                half rippleTimer;
                float2 centeredUV;
                half rippleMask = GetRippleMask(IN.uv, rippleTimer, centeredUV);

                // The ripple position offset is deliberately excluded from the texture UVs.
                float2 rippleUV = TRANSFORM_TEX(IN.uv, _RippleTex);
                float2 distortedRippleUV = rippleUV
                    - centeredUV * rippleMask * _RippleIntensity * (1.0h - rippleTimer);

                half4 rippleSample = SAMPLE_TEXTURE2D(_RippleTex, sampler_RippleTex, distortedRippleUV);
                half3 rippleLayer = rippleSample.rgb * _RippleColor.rgb * rippleSample.a * _RippleColor.a;
                half3 albedo = saturate(_BaseColor.rgb + rippleLayer);
                half alpha = saturate(_BaseColor.a);

                // Use the deformed mesh's geometric normal when vertex waves are enabled.
                half3 normalWS = normalize(IN.normalWS);
                if (_VertexWaveMode > 0.5h)
                {
                    half3 deformedNormalWS = normalize(cross(ddy(IN.positionWS), ddx(IN.positionWS)));
                    if (dot(deformedNormalWS, normalWS) < 0.0h)
                        deformedNormalWS = -deformedNormalWS;
                    normalWS = deformedNormalWS;
                }

                // Re-orthogonalize the tangent against the deformed geometric normal before applying the normal map.
                half3 tangentWS = normalize(IN.tangentWS.xyz - normalWS * dot(IN.tangentWS.xyz, normalWS));
                half3 bitangentWS = normalize(cross(normalWS, tangentWS)) * IN.tangentWS.w;

                float2 normalUV = TRANSFORM_TEX(IN.uv, _NormalMap);
                half3 normalTS = UnpackNormalScale(
                    SAMPLE_TEXTURE2D(_NormalMap, sampler_NormalMap, normalUV),
                    _NormalScale
                );

                normalWS = NormalizeNormalPerPixel(
                    TransformTangentToWorld(normalTS, half3x3(tangentWS, bitangentWS, normalWS))
                );

                InputData inputData = (InputData)0;
                inputData.positionWS = IN.positionWS;
                inputData.positionCS = IN.positionCS;
                inputData.normalWS = normalWS;
                inputData.viewDirectionWS = GetWorldSpaceNormalizeViewDir(IN.positionWS);
                inputData.shadowCoord = TransformWorldToShadowCoord(IN.positionWS);
                inputData.fogCoord = IN.fogFactor;
                inputData.vertexLighting = VertexLighting(IN.positionWS, normalWS);
                inputData.bakedGI = SampleSH(normalWS);
                inputData.normalizedScreenSpaceUV = GetNormalizedScreenSpaceUV(IN.positionCS);
                inputData.shadowMask = half4(1.0h, 1.0h, 1.0h, 1.0h);

                SurfaceData surfaceData = (SurfaceData)0;
                surfaceData.albedo = albedo;
                surfaceData.metallic = _Metallic;
                surfaceData.specular = half3(0.0h, 0.0h, 0.0h);
                surfaceData.smoothness = _Smoothness;
                surfaceData.normalTS = normalTS;
                surfaceData.emission = half3(0.0h, 0.0h, 0.0h);
                surfaceData.occlusion = 1.0h;
                surfaceData.alpha = alpha;
                surfaceData.clearCoatMask = 0.0h;
                surfaceData.clearCoatSmoothness = 0.0h;

                half4 color = UniversalFragmentPBR(inputData, surfaceData);
                color.rgb = MixFog(color.rgb, inputData.fogCoord);
                color.a = alpha;

                return color;
            }
            ENDHLSL
        }
    }

    FallBack Off
}
