layout(location = 0) uniform mat4 mvp;

layout(location = 0) in vec3 in_pos;

layout(location = 0) out vec3 fs_texcoord;


void main()
{
    fs_texcoord = in_pos;
    vec4 pos = mvp * vec4(in_pos, 1.0);
    gl_Position = pos.xyww;
}
