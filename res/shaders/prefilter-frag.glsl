precision highp float;

layout(binding = 0) uniform samplerCube s_env;
layout(location = 1) uniform float u_roughness;
layout(location = 2) uniform float u_width;

layout(location = 0) in vec3 vs_texcoord;

out vec4 out_col;

const float PI = 3.14159265359;

float sqr(float a) {
    return a * a;
}

float dotClamped(vec3 a, vec3 b) {
    return clamp(0.0, 1.0, dot(a, b));
}

float luminance(vec3 color) {
    return dot(color, vec3(0.299, 0.587, 0.114));
}

mat3 generateTBN(vec3 N)
{
    vec3 B = vec3(0.0, 1.0, 0.0);

    float NdotU = dot(N, vec3(0.0, 1.0, 0.0));
    float epsilon = 0.0000001;
    if (1.0 - abs(NdotU) <= epsilon)
    {
        if (NdotU > 0.0)
        {
            B = vec3(0.0, 0.0, 1.0);
        }
        else
        {
            B = vec3(0.0, 0.0, -1.0);
        }
    }

    vec3 T = normalize(cross(B, N));
    B = cross(N, T);

    return mat3(T, B, N);
}

float radicalInverse_VdC(uint bits) {
    bits = (bits << 16u) | (bits >> 16u);
    bits = ((bits & 0x55555555u) << 1u) | ((bits & 0xAAAAAAAAu) >> 1u);
    bits = ((bits & 0x33333333u) << 2u) | ((bits & 0xCCCCCCCCu) >> 2u);
    bits = ((bits & 0x0F0F0F0Fu) << 4u) | ((bits & 0xF0F0F0F0u) >> 4u);
    bits = ((bits & 0x00FF00FFu) << 8u) | ((bits & 0xFF00FF00u) >> 8u);
    return float(bits) * 2.3283064365386963e-10; // / 0x100000000
}

vec2 hammersley(uint i, uint N) {
    return vec2(float(i) / float(N), radicalInverse_VdC(i));
}

float GGX(float aa, float NdotH) {
    return aa / (PI * sqr((aa - 1.0) * sqr(NdotH) + 1.0));
}

vec3 importanceSampleGGX(float aa, vec2 Xi, vec3 N) {
    float phi = 2.0 * PI * Xi.x;
    float cp = cos(phi), sp = sin(phi);
    float ct = sqrt((1.0 - Xi.y) / (1.0 + (aa - 1.0) * Xi.y));
    float st = sqrt(1.0 - sqr(ct));

    vec3 H = normalize(vec3(cp * st, sp * st, ct));

    mat3 TBN = generateTBN(N);

    return TBN * H;
}

void main()
{
    vec3 N = normalize(vs_texcoord);
    vec3 V = N;

    const uint sample_count = 1024u;
    float total_weight = 0.0;
    vec3 prefiltered_col = vec3(0.0);
    float aa = sqr(sqr(u_roughness));

    for (uint i = 0u; i < sample_count; ++i) {
        vec2 Xi = hammersley(i, sample_count);
        vec3 H = importanceSampleGGX(aa, Xi, N);
        vec3 L = 2.0 * dot(V, H) * H - V;

        float NdotL = dotClamped(N, L);
        float NdotH = dotClamped(N, H);
        float HdotV = dotClamped(H, V);

        if (NdotL > 0.0) {
            float D = GGX(aa, NdotH);
            float pdf = (D * NdotH / (4 * HdotV)) + 0.0001;

            float mip_level = 0.5 * log2(6.0 * u_width * u_width / (float(sample_count) * pdf));
            if (u_roughness == 0.0) {
                mip_level = 0.0;
            }

            vec3 env_sample = textureLod(s_env, L, mip_level).rgb * NdotL;
            // We tone map to reduce fireflies
            env_sample /= 1 + luminance(env_sample);
            prefiltered_col += env_sample;
            total_weight += NdotL;
        }
    }

    prefiltered_col /= max(total_weight, 0.001);
    prefiltered_col /= 1 - luminance(prefiltered_col);

    out_col = vec4(prefiltered_col, 1.0);
}
