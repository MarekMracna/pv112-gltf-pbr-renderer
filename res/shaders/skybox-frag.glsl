layout(binding = 0) uniform samplerCube s_skybox;

layout(location = 0) in vec3 vs_texcoord;

out vec4 out_col;

vec3 tonemap(vec3 col)
{
    const float start_compression = 0.8 - 0.04;
    const float desaturation = 0.15;

    float x = min(col.r, min(col.g, col.b));
    float offset = x < 0.08 ? x - 6.25 * x * x : 0.04;
    col -= offset;

    float peak = max(col.r, max(col.g, col.b));
    if (peak < start_compression) return col;

    const float d = 1. - start_compression;
    float new_peak = 1. - d * d / (peak + d - start_compression);
    col *= new_peak / peak;

    float g = 1. - 1. / (desaturation * (peak - new_peak) + 1.);
    return mix(col, new_peak * vec3(1, 1, 1), g);
}

void main() {
    vec3 col = textureLod(s_skybox, vs_texcoord, 0.0).rgb;
    col = tonemap(col);
    //col = col / (col + vec3(1.0));
    col = pow(col, vec3(1.0 / 2.2));
    out_col = vec4(col, 1.0);
}
