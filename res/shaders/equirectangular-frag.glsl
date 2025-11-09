layout(binding = 0) uniform sampler2D s_hdr;

layout(location = 0) in vec3 vs_texcoord;

out vec4 out_col;

const vec2 inv_atan = vec2(0.1591, 0.3183);

void main()
{
    vec3 v = normalize(vs_texcoord);
    vec2 uv = vec2(atan(v.z, v.x), asin(v.y));
    uv *= inv_atan;
    uv += 0.5;

    vec3 col = texture(s_hdr, uv).rgb;

    out_col = vec4(col, 1.0);
}
