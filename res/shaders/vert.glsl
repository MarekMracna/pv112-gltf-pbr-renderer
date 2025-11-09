layout(location = 0) uniform mat4 u_mvp;
layout(location = 1) uniform mat4 u_model;
layout(location = 2) uniform mat4 u_normal;

layout(location = 0) in vec3 in_pos;
#ifdef HAS_TEXCOORD
layout(location = 1) in vec2 in_texcoord;
#endif
layout(location = 2) in vec3 in_normal;
layout(location = 3) in vec4 in_tangent;
#ifdef HAS_VERTEX_COLOR
layout(location = 4) in vec4 in_color;
#endif

out Interpolators {
    vec3 pos;
#ifdef HAS_TEXCOORD
    vec2 texcoord;
#endif
    vec3 normal;
    vec3 tangent;
    vec3 bitangent;
#ifdef HAS_VERTEX_COLOR
    vec4 color;
#endif
} fs;

void main() {
    fs.pos = vec3(u_model * vec4(in_pos, 1.0));
#ifdef HAS_TEXCOORD
    fs.texcoord = in_texcoord;
#endif
    fs.normal = vec3(u_normal * vec4(in_normal, 1.0));
    fs.tangent = vec3(u_normal * vec4(in_tangent.xyz, 1.0));
    fs.bitangent = cross(fs.normal, fs.tangent) * in_tangent.w;
#ifdef HAS_VERTEX_COLOR
    fs.color = in_color;
#endif

    gl_Position = u_mvp * vec4(in_pos, 1.0);
}
