#ifdef HAS_TEXCOORD
#ifdef HAS_BASE_COLOR
layout(binding = 0) uniform sampler2D s_base_color;
#endif // HAS_BASE_COLOR
#ifdef HAS_NORMAL_MAP
layout(binding = 1) uniform sampler2D s_normal;
#endif // HAS_NORMAL_MAP
#ifdef HAS_METALLIC_ROUGHNESS
layout(binding = 2) uniform sampler2D s_roughness;
#endif // HAS_METALLIC_ROUGHNESS
#ifdef HAS_OCCLUSION
layout(binding = 3) uniform sampler2D s_occlusion;
#endif // HAS_OCCLUSION
#ifdef HAS_EMISSIVE
layout(binding = 4) uniform sampler2D s_emissive;
#endif // HAS_EMISSIVE
#ifdef HAS_DIFFUSE_TRANSMISSION_STRENGTH
layout(binding = 8) uniform sampler2D s_diffuse_transmission_strength;
#endif // HAS_DIFFUSE_TRANSMISSION_STRENGTH
#ifdef HAS_DIFFUSE_TRANSMISSION_COLOR
layout(binding = 9) uniform sampler2D s_diffuse_transmission_color;
#endif // HAS_DIFFUSE_TRANSMISSION_COLOR
#endif // HAS_TEXCOORD

layout(binding = 5) uniform samplerCube s_irradiance;
layout(binding = 6) uniform samplerCube s_prefilter;
layout(binding = 7) uniform sampler2D s_brdf_lut;

layout(location = 3) uniform vec3 u_eye;

#ifdef HAS_NORMAL_MAP
layout(location = 4) uniform float u_normal_scale;
#endif // HAS_NORMAL_MAP
layout(location = 5) uniform vec3 u_emissive_factor;
layout(location = 6) uniform vec3 u_base_color_factor;
layout(location = 7) uniform float u_metallic_factor;
layout(location = 8) uniform float u_roughness_factor;
#ifdef HAS_DIFFUSE_TRANSMISSION
layout(location = 9) uniform vec4 u_diffuse_transmission_factor;
#endif // HAS_DIFFUSE_TRANSMISSION

in Interpolators {
    vec3 pos;
#ifdef HAS_TEXCOORD
    vec2 texcoord;
#endif // HAS_TEXCOORD
    vec3 normal;
    vec3 tangent;
    vec3 bitangent;
#ifdef HAS_VERTEX_COLOR
    vec4 color;
#endif // HAS_VERTEX_COLOR
} vs;

out vec4 out_col;

struct PbrMat {
    vec3 base_color;
    float roughness;
    vec3 emissive;
    float metallic;
#ifdef HAS_DIFFUSE_TRANSMISSION
    vec4 diffuse_transmission;
#endif // HAS_DIFFUSE_TRANSMISSION
    vec3 Cd;
    float aa;
    vec3 f0;
} mat;

#if defined(NUM_LIGHTS_DIRECTIONAL) || defined(NUM_LIGHTS_POINT) || defined(NUM_LIGHTS_SPOT)
struct LightDirectional {
    vec3 color;
    float intensity;
    vec3 direction;
};

struct LightPoint {
    vec3 color;
    float intensity;
    vec3 position;
};

struct LightSpot {
    vec3 color;
    float intensity;
    vec3 direction;
    float inner_cos;
    vec3 position;
    float outer_cos;
};

layout(binding = 0, std140) uniform LightData {
#ifdef NUM_LIGHTS_DIRECTIONAL
    LightDirectional directional[NUM_LIGHTS_DIRECTIONAL];
#endif
#ifdef NUM_LIGHTS_POINT
    LightPoint point[NUM_LIGHTS_POINT];
#endif
#ifdef NUM_LIGHTS_SPOT
    LightSpot spot[NUM_LIGHTS_SPOT];
#endif
} u_lights;
#endif // NUM_LIGHTS_DIRECTIONAL || NUM_LIGHTS_POINT ||NUM_LIGHTS_SPOT

#if defined(HAS_TEXCOORD) && defined(HAS_NORMAL_MAP)
vec3 normalMap() {
    vec3 tex = texture(s_normal, vs.texcoord).rgb;
    return normalize((tex * 2.0 - vec3(1.0)) * vec3(u_normal_scale, u_normal_scale, 1.0));

}
#endif // HAS_TEXCOORD && HAS_NORMAL_MAP

const float PI = 3.14159265359;
const float GAMMA = 2.2;
const float INV_GAMMA = 1.0 / GAMMA;

float dotClamped(vec3 a, vec3 b) {
    return max(0.0, dot(a, b));
}

float sqr(float a) {
    return a * a;
}

float schlick(float a) {
    float m = 1.0 - a;
    float mm = m*m;
    return mm * mm * m;
}

float GGX(float aa, float NdotH) {
    return aa / (PI * sqr((aa - 1) * sqr(NdotH) + 1));
}

float SmithGGX(float aa, float NdotL, float NdotV) {
    float ggxl = NdotL * sqrt(aa + (1 - aa) * sqr(NdotL));
    float ggxv = NdotV * sqrt(aa + (1 - aa) * sqr(NdotV));
    float ggx = ggxl + ggxv;
    if (ggx > 0.0)
    {
        return 0.5 / ggx;
    }
    return 0.0;
}

vec3 tonemap(vec3 col)
{
    const float start_compression = 0.8 - 0.04;
    const float desaturation = 0.15;

    float x = min(col.r, min(col.g, col.b));
    float offset = x < 0.08 ? x - 6.25 * x * x : 0.04;
    col -= offset;

    float peak = max(col.r, max(col.g, col.b));
    if (peak < start_compression) return col;

    const float d = 1.0 - start_compression;
    float new_peak = 1.0 - d * d / (peak + d - start_compression);
    col *= new_peak / peak;

    float g = 1.0 - 1.0 / (desaturation * (peak - new_peak) + 1.0);
    return mix(col, new_peak * vec3(1.0, 1.0, 1.0), g);
}

vec3 pbr(PbrMat mat, vec3 N, vec3 L, vec3 V) {
    float NdotV = dotClamped(N, V);
    vec3 H = normalize(L + V);
    float NdotL = dotClamped(N, L);
    float NdotH = dotClamped(N, H);
    float LdotH = dotClamped(L, H);

    vec3 F = mat.f0 + (1.0 - mat.f0) * schlick(LdotH);

    vec3 Fd = (1.0 / PI) * mat.Cd * NdotL;
    vec3 Fs = vec3(1.0) * GGX(mat.aa, NdotH) * SmithGGX(mat.aa, NdotL, NdotV) * NdotL;
#ifdef HAS_DIFFUSE_TRANSMISSION
    vec3 Fdt = (1.0 / PI) * mat.diffuse_transmission.rgb * dotClamped(-N, L);
    Fd = mix(Fd, Fdt, mat.diffuse_transmission.a);
#endif
    return mix(Fd, Fs, F);
}

void main() {
    vec3 V = normalize(u_eye - vs.pos);
    vec3 N = normalize(vs.normal);
    vec3 T = normalize(vs.tangent);
    vec3 B = normalize(vs.bitangent);
#if defined(HAS_TEXCOORD) && defined(HAS_NORMAL_MAP)
    vec3 normal_map = normalMap();
    N = mat3(T, B, N) * normal_map;
#endif // HAS_TEXCOORD && HAS_NORMAL_MAP

    // Material properties
    mat.base_color = vec3(1.0);
    mat.roughness = 1.0;
    mat.metallic = 0.0;
    mat.emissive = u_emissive_factor;
#ifdef HAS_DIFFUSE_TRANSMISSION
    mat.diffuse_transmission = u_diffuse_transmission_factor;
#endif // HAS_DIFFUSE_TRANSMISSION

#ifdef HAS_TEXCOORD
#ifdef HAS_METALLIC_ROUGHNESS
    vec2 rm = texture(s_roughness, vs.texcoord).gb;
    mat.roughness = rm.r;
    mat.metallic = rm.g;
#endif // HAS_METALLIC_ROUGHNESS
#ifdef HAS_BASE_COLOR
    mat.base_color = texture(s_base_color, vs.texcoord).rgb;
#endif // HAS_BASE_COLOR
#ifdef HAS_EMISSIVE
    mat.emissive *= texture(s_emissive, vs.texcoord).rgb;
#endif
#ifdef HAS_DIFFUSE_TRANSMISSION_STRENGTH
    float dt = texture(s_diffuse_transmission_strength, vs.texcoord).a;
    dt *= u_diffuse_transmission_factor.a;
    mat.diffuse_transmission.a = dt;
#endif // HAS_DIFFUSE_TRANSMISSION_STRENGTH
#ifdef HAS_DIFFUSE_TRANSMISSION_COLOR
    vec3 dtc = texture(s_diffuse_transmission_color, vs.texcoord).rgb;
    dtc *= u_diffuse_transmission_factor.rgb;
    mat.diffuse_transmission.rgb = dtc;
#endif // HAS_DIFFUSE_TRANSMISSION_COLOR
#endif // HAS_TEXCOORD

#ifdef HAS_VERTEX_COLOR
    mat.base_color *= vs.color.rgb;
#endif // HAS_VERTEX_COLOR

    mat.base_color *= u_base_color_factor;
    mat.roughness *= u_roughness_factor;
    mat.metallic *= u_metallic_factor;

    mat.Cd = mix(mat.base_color, vec3(0.0), mat.metallic);
    mat.f0 = mix(vec3(0.04), mat.base_color, mat.metallic);
    mat.aa = sqr(sqr(mat.roughness));


    float NdotV = dotClamped(N, V);  // cos θ_v

    // Ambient IBL
    vec3 Fad = texture(s_irradiance, N).rgb * mat.Cd;
    vec3 Fa = mat.f0 + (max(vec3(1.0 - mat.roughness), mat.f0) - mat.f0) * schlick(NdotV);

#ifdef HAS_DIFFUSE_TRANSMISSION
    vec3 Fadt = texture(s_irradiance, -N).rgb * mat.diffuse_transmission.rgb;
    Fad = mix(Fad, Fadt, mat.diffuse_transmission.a);
#endif // HAS_DIFFUSE_TRANSMISSION

    vec3 R = reflect(-V, N);
    const float MAX_REFLECTION_LOD = 4.0;
    vec3 prefilter = textureLod(s_prefilter, R, mat.roughness * MAX_REFLECTION_LOD).rgb;
    vec2 env_brdf = texture(s_brdf_lut, vec2(NdotV, mat.roughness)).rg;

    vec3 ambient = (1.0 - Fa) * Fad + (Fa * env_brdf.x + env_brdf.y) * prefilter;
#if defined(HAS_TEXCOORD) && defined(HAS_OCCLUSION)
    float ambient_occlusion = texture(s_occlusion, vs.texcoord).r;
    ambient *= ambient_occlusion;
#endif
    vec3 col = ambient;

    // Lights
#ifdef NUM_LIGHTS_DIRECTIONAL
    for (uint i = 0u; i < NUM_LIGHTS_DIRECTIONAL; ++i) {
        LightDirectional l = u_lights.directional[i];
        vec3 L = -l.direction;
        L = normalize(L);
        vec3 Li = l.color * l.intensity;

        col += Li * pbr(mat, N, L, V);
    }
#endif
#ifdef NUM_LIGHTS_POINT
    for (uint i = 0u; i < NUM_LIGHTS_POINT; ++i) {
        LightPoint l = u_lights.point[i];
        vec3 L = l.position - vs.pos;
        float Latt = 1.0 / dot(L, L);
        L = normalize(L);
        vec3 Li = l.color * l.intensity * Latt;

        col += Li * pbr(mat, N, L, V);
    }
#endif
#ifdef NUM_LIGHTS_SPOT
    for (uint i = 0u; i < NUM_LIGHTS_SPOT; ++i) {
        LightSpot l = u_lights.spot[i];
        vec3 L = l.position - vs.pos;

        float Latt = 1.0 / dot(L, L);
        L = normalize(L);

        float angle_cos = dot(l.direction, -L);
        float scale = 1.0 / max(0.001, l.inner_cos - l.outer_cos);
        float offset = -l.outer_cos * scale;
        float Laatt = max(0.0, angle_cos * scale + offset);
        Laatt *= Laatt;

        vec3 Li = l.color * l.intensity * Latt * Laatt;

        col += Li * pbr(mat, N, L, V);
    }
#endif
    col += mat.emissive;

    // HDR tonemapping
    col = tonemap(col);
    // Gamma correction
    col = pow(col, vec3(INV_GAMMA));
    out_col = vec4(col, 1.0);
}
