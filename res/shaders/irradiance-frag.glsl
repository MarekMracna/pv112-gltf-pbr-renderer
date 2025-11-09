layout(binding = 0) uniform samplerCube s_env;

layout(location = 0) in vec3 vs_texcoord;

out vec4 out_col;

const float PI = 3.14159265359;

void main()
{
    vec3 irradiance = vec3(0.0);

    vec3 N = normalize(vs_texcoord);
    vec3 B = vec3(0.0, 1.0, 0.0);
    vec3 T = normalize(cross(B, N));
    B = normalize(cross(N, T));
    mat3 TBN = mat3(T, B, N);

    float delta = 0.025;
    float n_samples = 0.0;
    for(float phi = 0.0; phi < 2.0 * PI; phi += delta)
    {
        float cp = cos(phi), sp = sin(phi);
        for(float theta = 0.0; theta < 0.5 * PI; theta += delta)
        {
            float ct = cos(theta), st = sin(theta);
            // spherical to cartesian (in tangent space)
            vec3 tangent_sample = vec3(st * cp, st * sp, ct);
            vec3 world_sample = TBN * tangent_sample;

            irradiance += texture(s_env, world_sample).rgb * ct * st;
            n_samples++;
        }
    }
    irradiance = PI * irradiance / n_samples;

    out_col = vec4(irradiance, 1.0);
}
