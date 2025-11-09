layout(binding = 0) uniform samplerCube s_env;

layout(location = 0) in vec3 vs_texcoord;

out vec2 out_col;

const float PI = 3.14159265359;

float sqr(float a) {
    return a * a;
}

float dotClamped(vec3 a, vec3 b) {
    return clamp(0.0, 1.0, dot(a, b));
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

float schlick(float a) {
    float m = 1.0 - a;
    float mm = m*m;
    return mm * mm * m;
}

float SmithGGX(float aa, float NdotL, float NdotV) {
    float ggxl = NdotL * sqrt(aa + (1 - aa) * sqr(NdotL));
    float ggxv = NdotV * sqrt(aa + (1 - aa) * sqr(NdotV));
    return 0.5 / (ggxl + ggxv);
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
    float NdotV = vs_texcoord.x * 0.5 + 0.5;
    float roughness = vs_texcoord.y * 0.5 + 0.5;
    vec3 V = vec3(sqrt(1.0 - sqr(NdotV)), 0.0, NdotV);
    vec3 N = vec3(0.0, 0.0, 1.0);

    float A = 0.0;
    float B = 0.0;

    const uint sample_count = 1024u;
    float a = sqr(roughness);
    float aa = sqr(a);
    for (uint i = 0u; i < sample_count; ++i) {
        vec2 Xi = hammersley(i, sample_count);
        vec3 H = importanceSampleGGX(aa, Xi, N);
        vec3 L = normalize(reflect(-V, H));

        float NdotL = max(L.z, 0.0);
        float NdotH = max(H.z, 0.0);
        float HdotV = max(0.0, dot(H, V));

        if (NdotL > 0.0) {
            float V_pdf = SmithGGX(aa, NdotL, NdotV) * HdotV * NdotL / NdotH;
            float Fc = schlick(HdotV);

            A += (1.0 - Fc) * V_pdf;
            B += Fc * V_pdf;
        }
    }

    // REVIEW: multiple of 4 here?
    out_col = vec2(4.0 * A, 4.0 * B) / float(sample_count);
}
