const std = @import("std");
const zstbi = @import("zstbi");
const geo = @import("geometry.zig");
const Vec3 = geo.Vec3(f32);
const Quat = geo.Quat(f32);
const Mat4x4 = geo.Mat4x4(f32);
const Allocator = std.mem.Allocator;
const Animation = @import("Animation.zig");
const Gltf = @import("Gltf.zig");
const Light = @import("Light.zig");
const Material = @import("Material.zig");
const Mesh = @import("Mesh.zig");
const Model = @import("Model.zig");
const Node = @import("Node.zig");
const Resources = @import("Resources.zig");
const Scene = @import("Scene.zig");
const Texture = @import("Texture.zig");
const Transform = @import("Transform.zig");

const gltf_log = std.log.scoped(.gltf);

const Parser = @This();

arena: Allocator,
gpa: Allocator,
json: Gltf,
dir: std.fs.Dir,
resources: *Resources,

/// Reads GLTF data from a .gltf file specified by a relative path
pub fn loadFromGltfFile(allocator: Allocator, path: []const u8) !Scene {
    var parser: Parser = undefined;
    var arena: std.heap.ArenaAllocator = .init(allocator);
    defer arena.deinit();
    parser.arena = arena.allocator();
    parser.gpa = allocator;
    parser.dir = try std.fs.cwd().openDir(std.fs.path.dirname(path).?, .{});

    const max_size = std.math.maxInt(usize);
    const gltf = try std.fs.cwd().readFileAlloc(parser.arena, path, max_size);
    parser.json = try std.json.parseFromSliceLeaky(Gltf, parser.arena, gltf, .{
        .ignore_unknown_fields = true,
    });

    return parser.loadSceneSmart();
}

/// Reads GLTF data from a .glb file specified by a relative path
pub fn loadFromGlbFile(allocator: Allocator, path: []const u8) !Scene {
    var parser: Parser = undefined;
    var arena: std.heap.ArenaAllocator = .init(allocator);
    defer arena.deinit();
    parser.arena = arena.allocator();
    parser.gpa = allocator;
    parser.dir = try std.fs.cwd().openDir(std.fs.path.dirname(path).?, .{});

    const max_size = std.math.maxInt(usize);
    const glb = try std.fs.cwd().readFileAlloc(parser.arena, path, max_size);

    var stream = std.io.fixedBufferStream(glb);
    const reader = stream.reader();

    const file_header = reader.readStruct(Gltf.Glb.FileHeader) catch {
        return error.GltfInvalidHeader;
    };
    if (file_header.magic != Gltf.Glb.FileHeader.MAGIC) {
        return error.GltfInvalidHeader;
    }
    if (file_header.length != glb.len) {
        return error.GltfInvalidHeader;
    }

    var chunks: std.ArrayList(Gltf.Glb.Chunk) = .init(parser.arena);
    var chunk_index: usize = 0;
    while (true) : (chunk_index += 1) {
        const chunk_header = try reader.readStruct(Gltf.Glb.ChunkHeader);
        if (chunk_index == 0 and chunk_header.type != .json) {
            // First chunk MUST be JSON
            return error.GltfFirstChunkNotJson;
        } else if (chunk_index > 0 and chunk_header.type != .bin) {
            // The remaining chunks MUST be BIN
            return error.GltfMultipleJsonChunks;
        } else {
            // Valid chunk, process it
            if (reader.context.pos + chunk_header.length > glb.len) {
                return error.EndOfFile;
            }
            const chunk_data = glb[reader.context.pos..][0..chunk_header.length];
            try chunks.append(Gltf.Glb.Chunk{
                .header = chunk_header,
                .data = chunk_data,
            });
        }
        // NOTE: Chunks MUST be 4 byte aligned
        const pos = reader.context.pos + chunk_header.length;
        const chunk_end = std.mem.alignForward(usize, pos, 4);
        if (chunk_end >= glb.len) break;
        try reader.context.seekTo(chunk_end);
    }

    parser.json = try std.json.parseFromSliceLeaky(Gltf, parser.arena, chunks.items[0].data, .{
        .ignore_unknown_fields = true,
    });

    parser.json.buffers.?[0].bytes = chunks.items[1].data;

    return parser.loadSceneSmart();
}

fn getBytes(parser: *Parser, buffer_view: *const Gltf.BufferView) ![]const u8 {
    const buffer = &parser.json.buffers.?[buffer_view.buffer];

    if (buffer.bytes == null) {
        if (buffer.uri) |uri| {
            if (std.mem.startsWith(u8, uri, "data:")) {
                @panic("unimplemented: glTF buffer URI inline data");
            }
            buffer.bytes = try parser.dir.readFileAlloc(parser.arena, uri, std.math.maxInt(usize));
        } else {
            return error.GltfBufferWithoutData;
        }
    }
    return buffer.bytes.?[buffer_view.byteOffset..][0..buffer_view.byteLength];
}

fn loadImage(parser: *Parser, gltf_image: *const Gltf.Image) !zstbi.Image {
    if (gltf_image.uri) |uri| {
        const bytes = try parser.dir.readFileAlloc(parser.arena, uri, std.math.maxInt(usize));
        return zstbi.Image.loadFromMemory(bytes, 0);
    } else {
        const buffer_view = &parser.json.bufferViews.?[gltf_image.bufferView.?];
        const bytes = try parser.getBytes(buffer_view);
        // TODO: Use the mime hint
        return zstbi.Image.loadFromMemory(bytes, 0);
    }
}

fn loadTexture(parser: *Parser, gltf_texture: *const Gltf.Texture, srgb: bool) !Texture {
    if (gltf_texture.source == null) {
        return error.GltfTextureUnspecifiedSource;
    }
    // We don't support samplers yet
    // NOTE: Images probably won't be reused, it's fine to always load
    const gltf_image = &parser.json.images.?[gltf_texture.source.?];
    var image = try parser.loadImage(gltf_image);
    return Texture.fromImages(parser.gpa, &.{&image}, .@"2d", srgb);
}

fn loadTextureInfo(parser: *Parser, gltf_texture_info: *const Gltf.TextureInfo, srgb: bool) !Texture {
    const gltf_texture = &parser.json.textures.?[gltf_texture_info.index];
    if (gltf_texture_info.texCoord != 0) @panic("unimplemented: texture info texcoord");
    return parser.loadTexture(gltf_texture, srgb);
}

fn loadMesh(parser: *Parser, gltf_prim: *const Gltf.Mesh.Primitive) !Mesh {
    var mesh: Mesh = .{};
    errdefer mesh.deinit(parser.gpa);

    const accessors = parser.json.accessors.?;

    var it = gltf_prim.attributes.map.iterator();
    while (it.next()) |attrib| {
        const accessor = accessors[attrib.value_ptr.*];
        const buffer_view = parser.json.bufferViews.?[accessor.bufferView.?];
        const data_type = try accessorTypeEnum(accessor);
        const vert_comps = data_type.componentCount();
        const vert_size = vert_comps * accessorComponentByteSize(accessor);
        const stride = buffer_view.byteStride orelse vert_size;
        const bytes = try parser.getBytes(&buffer_view);
        const bytes_offset = bytes[accessor.byteOffset..];
        const attrib_name = try parser.gpa.dupe(u8, attrib.key_ptr.*);
        const buf = try dupeStride(parser.gpa, bytes_offset, accessor.count, vert_size, stride, null);
        try mesh.vertex_attributes.putNoClobber(parser.gpa, attrib_name, .{
            .components = @intCast(vert_comps),
            .type = accessorVertexAttributeType(accessor),
            .bytes = buf,
        });
    }
    { // Indices
        const accessor = accessors[gltf_prim.indices.?];
        const buffer_view = &parser.json.bufferViews.?[accessor.bufferView.?];
        const bytes = try parser.getBytes(buffer_view);
        const byte_size = accessorComponentByteSize(accessor);
        const stride = buffer_view.byteStride orelse byte_size;
        // const buf = try parser.gpa.allocWithOptions(u8, bytes.len, @alignOf(u32), null);
        // for (bytes, buf) |src, *dst|
        //     dst.* = src;
        const buf = try dupeStride(parser.gpa, bytes[accessor.byteOffset..], accessor.count, byte_size, stride, @alignOf(u32));
        mesh.indices = .{
            .type = switch (accessor.componentType) {
                .unsigned_short => .u16,
                .unsigned_int => .u32,
                else => unreachable,
            },
            .bytes = buf,
        };
    }
    // TODO: Compute flat normals if they don't exist
    if (!mesh.vertex_attributes.contains("TANGENT")) {
        // TODO: Compute tangents without texcoord?
        if (mesh.vertex_attributes.contains("POSITION") and mesh.vertex_attributes.contains("NORMAL") and mesh.vertex_attributes.contains("TEXCOORD_0")) {
            try mesh.computeTangents(parser.gpa);
        }
    }
    return mesh;
}

fn loadMaterial(parser: *Parser, gltf_material: *const Gltf.Material) !Material {
    var material = Material.PBR_BASE;
    errdefer material.deinit(parser.gpa);

    if (gltf_material.normalTexture) |tex_info| {
        if (tex_info.texCoord != 0) @panic("unimplemented: normal texcoord");
        const texture = &parser.resources.textures[tex_info.index];
        texture.srgb = false;
        material.normal_map = texture;
        material.normal_map_scale = @floatCast(tex_info.scale);
    }
    if (gltf_material.pbrMetallicRoughness) |pbr| {
        inline for (0..3) |i| {
            material.params.pbr.base_color_factor.mem[i] = @floatCast(pbr.baseColorFactor[i]);
        }
        if (pbr.baseColorTexture) |tex_info| {
            const texture = &parser.resources.textures[tex_info.index];
            texture.srgb = true;
            material.params.pbr.base_color = texture;
        }
        material.params.pbr.roughness_factor = @floatCast(pbr.roughnessFactor);
        if (pbr.metallicRoughnessTexture) |tex_info| {
            const texture = &parser.resources.textures[tex_info.index];
            texture.srgb = false;
            material.params.pbr.metallic_roughness = texture;
        }
    }
    if (gltf_material.occlusionTexture) |tex_info| {
        //if (tex_info.texCoord != 0) @panic("unimplemented: occlusion texcoord");
        if (tex_info.texCoord == 0) {
            if (tex_info.strength != 1) @panic("unimplemented: occlusion strength");
            const texture = &parser.resources.textures[tex_info.index];
            texture.srgb = false;
            material.occlusion = texture;
        }
    }
    if (gltf_material.emissiveTexture) |tex_info| {
        const texture = &parser.resources.textures[tex_info.index];
        texture.srgb = true;
        material.emissive = texture;
    }
    inline for (0..3) |i| {
        material.emissive_factor.mem[i] = @floatCast(gltf_material.emissiveFactor[i]);
    }

    if (gltf_material.extensions) |extensions| {
        if (extensions.KHR_materials_diffuse_transmission) |ext| {
            material.params.pbr.diffuse_transmission = .{};
            const dt = &material.params.pbr.diffuse_transmission.?;
            if (ext.diffuseTransmissionTexture) |tex_info| {
                const texture = &parser.resources.textures[tex_info.index];
                texture.srgb = true;
                dt.strength = texture;
            }
            if (ext.diffuseTransmissionColorTexture) |tex_info| {
                const texture = &parser.resources.textures[tex_info.index];
                texture.srgb = true;
                dt.color = texture;
            }
            inline for (0..3) |i| {
                dt.factor.mem[i] = @floatCast(ext.diffuseTransmissionColorFactor[i]);
            }
            dt.factor.mem[3] = @floatCast(ext.diffuseTransmissionFactor);
        }
    }

    return material;
}

fn loadAnimations(parser: *Parser) !void {
    if (parser.json.animations == null)
        return;

    const animations = try parser.gpa.alloc(Animation, parser.json.animations.?.len);
    errdefer parser.gpa.free(animations);
    var loaded_animations: usize = 0;
    errdefer for (animations[0 .. loaded_animations + 1]) |animation| {
        animation.deinit(parser.gpa);
    };

    for (animations, parser.json.animations.?) |*animation, gltf_animation| {
        var channels: std.ArrayList(Animation.Channel) = try .initCapacity(parser.gpa, gltf_animation.channels.len);
        errdefer channels.deinit();
        errdefer for (channels.items) |*channel| {
            channel.deinit(parser.gpa);
        };

        var length: f32 = 0;

        for (gltf_animation.channels) |gltf_channel| {
            const node_id = gltf_channel.target.node orelse continue;

            const property = animationProperty(gltf_channel) catch continue;

            const sampler = &gltf_animation.samplers[gltf_channel.sampler];
            if (!std.mem.eql(u8, sampler.interpolation, "LINEAR"))
                continue;

            const times = blk: {
                const accessor = &parser.json.accessors.?[sampler.input];
                if (accessor.componentType != .float or !std.mem.eql(u8, "SCALAR", accessor.type)) {
                    return error.GltfInvalidKeyframeType;
                }
                const buffer_view = &parser.json.bufferViews.?[accessor.bufferView.?];
                const bytes = try parser.getBytes(buffer_view);
                const stride = buffer_view.byteStride orelse @sizeOf(f32);
                const buf = try dupeStride(parser.gpa, bytes[accessor.byteOffset..], accessor.count, @sizeOf(f32), stride, @alignOf(f32));
                break :blk std.mem.bytesAsSlice(f32, buf);
            };

            length = @max(length, times[times.len - 1]);

            const values = blk: {
                const accessor = &parser.json.accessors.?[sampler.output];
                const buffer_view = &parser.json.bufferViews.?[accessor.bufferView.?];
                const bytes = try parser.getBytes(buffer_view);
                // const stride = buffer_view.byteStride orelse @sizeOf(f32);
                // break :blk try dupeStride(parser.gpa, bytes, accessor.count, @sizeOf(f32), stride);
                break :blk try parser.gpa.dupe(u8, bytes[accessor.byteOffset..]);
            };

            channels.appendAssumeCapacity(.{
                .times = times,
                .values = values,
                .property = property,
                .node = &parser.resources.nodes[node_id],
            });
        }

        animation.* = .{
            .channels = try channels.toOwnedSlice(),
            .length = length,
        };
        loaded_animations += 1;
    }
    parser.resources.animations = animations;
}

fn loadLights(parser: *Parser) !void {
    if (parser.json.extensions == null)
        return;
    if (parser.json.extensions.?.KHR_lights_punctual == null)
        return;
    const gltf_lights = parser.json.extensions.?.KHR_lights_punctual.?.lights;
    const lights = try parser.gpa.alloc(Light, gltf_lights.len);
    errdefer parser.gpa.free(lights);
    for (lights, gltf_lights) |*light, gltf_light| {
        var color: Vec3 = undefined;
        inline for (0..3) |i| {
            color.mem[i] = @floatCast(gltf_light.color[i]);
        }
        var light_type: Light.Type = undefined;
        if (std.mem.eql(u8, gltf_light.type, "directional")) {
            light_type = .{ .directional = {} };
        } else if (std.mem.eql(u8, gltf_light.type, "point")) {
            light_type = .{ .point = {} };
        } else if (std.mem.eql(u8, gltf_light.type, "spot")) {
            light_type = .{ .spot = .{
                .inner_cone_angle = @floatCast(gltf_light.spot.?.innerConeAngle),
                .outer_cone_angle = @floatCast(gltf_light.spot.?.outerConeAngle),
            } };
        } else {
            return error.GltfUnknownLightType;
        }
        light.color = color;
        light.intensity = @floatCast(gltf_light.intensity);
        light.type = light_type;
    }

    for (parser.resources.nodes, parser.json.nodes.?) |*node, gltf_node| {
        if (gltf_node.extensions == null)
            continue;
        if (gltf_node.extensions.?.KHR_lights_punctual == null)
            continue;
        const light_index = gltf_node.extensions.?.KHR_lights_punctual.?.light;
        lights[light_index].node = node;
    }
    parser.resources.lights = lights;
}

fn loadMaterials(parser: *Parser) !void {
    if (parser.json.materials == null)
        return;

    const materials = try parser.gpa.alloc(Material, parser.json.materials.?.len);
    errdefer parser.gpa.free(materials);
    var loaded: usize = 0;
    errdefer for (materials[0 .. loaded + 1]) |*material| {
        material.deinit(parser.gpa);
    };
    for (materials, parser.json.materials.?) |*material, gltf_material| {
        material.* = try parser.loadMaterial(&gltf_material);
        loaded += 1;
    }
    parser.resources.materials = materials;
}

fn loadModel(parser: *Parser, gltf_mesh: *const Gltf.Mesh) !Model {
    const primitives = try parser.gpa.alloc(Model.Primitive, gltf_mesh.primitives.len);
    errdefer parser.gpa.free(primitives);
    var loaded_primitives: usize = 0;
    errdefer for (primitives[0 .. loaded_primitives + 1]) |*primitive| {
        primitive.deinit(parser.gpa);
    };
    for (primitives, gltf_mesh.primitives) |*primitive, gltf_primitive| {
        const mesh = try parser.loadMesh(&gltf_primitive);
        const material_id = gltf_primitive.material.?; // FIXME: Support meshes without materials
        primitive.* = .{ .mesh = mesh, .material = &parser.resources.materials[material_id] };
        loaded_primitives += 1;
    }
    return .{
        .primitives = primitives,
        .node = undefined,
    };
}

fn loadModels(parser: *Parser) !void {
    if (parser.json.meshes == null)
        return;

    const models = try parser.gpa.alloc(Model, parser.json.meshes.?.len);
    var loaded_models: usize = 0;
    errdefer for (models[0 .. loaded_models + 1]) |*model| {
        model.deinit(parser.gpa);
    };
    for (models, parser.json.meshes.?) |*model, gltf_mesh| {
        model.* = try parser.loadModel(&gltf_mesh);
        loaded_models += 1;
    }
    parser.resources.models = models;

    for (parser.json.nodes.?, 0..) |gltf_node, node_id| {
        if (gltf_node.mesh) |model_id| {
            parser.resources.models[model_id].node = &parser.resources.nodes[node_id];
        }
    }
}

fn loadTextures(parser: *Parser) !void {
    if (parser.json.textures == null)
        return;

    const textures = try parser.gpa.alloc(Texture, parser.json.textures.?.len);
    errdefer parser.gpa.free(textures);
    var loaded: usize = 0;
    errdefer for (textures[0 .. loaded + 1]) |*tex| {
        tex.deinit(parser.gpa);
    };
    for (textures, parser.json.textures.?) |*texture, gltf_texture| {
        texture.* = try parser.loadTexture(&gltf_texture, false); // NOTE: srgb must be set later
        loaded += 1;
    }
    parser.resources.textures = textures;
}

fn loadNodes(parser: *Parser) !void {
    const nodes = try parser.gpa.alloc(Node, parser.json.nodes.?.len);
    for (nodes) |*node|
        node.* = .{};
    errdefer parser.gpa.free(nodes);
    errdefer for (nodes) |*node| {
        node.deinit(parser.gpa);
    };

    for (nodes, parser.json.nodes.?) |*node, gltf_node| {
        if (gltf_node.children) |gltf_node_ids| {
            node.children = try parser.gpa.alloc(*Node, gltf_node_ids.len);
            for (node.children, gltf_node_ids) |*child, gltf_node_id| {
                child.* = &nodes[gltf_node_id];
                child.*.parent = node;
            }
        }

        if (gltf_node.translation != null or gltf_node.rotation != null or gltf_node.scale != null) {
            if (gltf_node.translation) |t_s| {
                const t_d: @Vector(3, f64) = t_s[0..3].*;
                const t_f: @Vector(3, f32) = @floatCast(t_d);
                node.local_transform.position = .init(t_f);
            }
            if (gltf_node.rotation) |q_s| {
                const q_sd: @Vector(4, f64) = q_s[0..4].*;
                const q_sf: @Vector(4, f32) = @floatCast(q_sd);
                node.local_transform.rotation = .init(q_sf[3], q_sf[0], q_sf[1], q_sf[2]);
            }
            if (gltf_node.scale) |scale| {
                const s_d: @Vector(3, f64) = scale[0..3].*;
                const s_f: @Vector(3, f32) = @floatCast(s_d);
                node.local_transform.scale = .init(s_f);
            }
        } else if (gltf_node.matrix) |entries| {
            var mat: Mat4x4 = undefined;
            inline for (0..4) |i| {
                inline for (0..4) |j| {
                    mat.cols[i][j] = @floatCast(entries[4 * i + j]);
                }
            }
            node.local_transform = Transform.fromMatrix(mat);
        }
    }
    parser.resources.nodes = nodes;
}

fn loadScene(parser: *Parser, gltf_scene: *const Gltf.Scene) !Scene {
    if (gltf_scene.nodes == null)
        return error.GltfSceneWithoutRootNodes;

    try parser.loadNodes();
    try parser.loadTextures();
    try parser.loadMaterials();
    try parser.loadModels();
    try parser.loadLights();
    try parser.loadAnimations();

    const root_nodes = try parser.gpa.alloc(*Node, gltf_scene.nodes.?.len);

    for (root_nodes, gltf_scene.nodes.?) |*root_node, gltf_node_id| {
        root_node.* = &parser.resources.nodes[gltf_node_id];
    }

    return .{
        .root_nodes = root_nodes,
        .resources = parser.resources,
    };
}

/// Tries to load a scene intelligently:
/// 1. If a main scene is specified, it is loaded
/// 2. If some scenes are specified, the first populated is loaded
/// 3. If some nodes are specified, they are loaded into one scene
/// 4. If some meshes are specified, the first one is loaded into a scene
/// 5. Otherwise there is nothing to load and an error is returned
pub fn loadSceneSmart(parser: *Parser) !Scene {
    parser.resources = try parser.gpa.create(Resources);
    parser.resources.* = .{};
    errdefer parser.resources.deinit(parser.gpa);

    const json = &parser.json;

    if (json.scene) |gltf_scene_id| {
        const gltf_scene = &json.scenes.?[gltf_scene_id];
        return parser.loadScene(gltf_scene);
    }

    if (json.scenes) |gltf_scenes| {
        for (gltf_scenes) |gltf_scene| {
            if (gltf_scene.nodes == null)
                continue;
            return parser.loadScene(&gltf_scene);
        }
    }

    if (json.nodes) |gltf_nodes| {
        // NOTE: Find root nodes
        var n_roots: usize = 0;
        for (gltf_nodes) |gltf_node| {
            if (gltf_node.children == null)
                n_roots += 1;
        }

        try parser.loadNodes();

        const root_nodes = try parser.gpa.alloc(*Node, n_roots);
        errdefer parser.gpa.free(root_nodes);
        var i: usize = 0;
        for (gltf_nodes, 0..) |gltf_node, id| {
            if (gltf_node.children == null) {
                root_nodes[i] = &parser.resources.nodes[id];
                i += 1;
            }
        }

        try parser.loadTextures();
        try parser.loadMaterials();
        try parser.loadModels();
        try parser.loadLights();
        try parser.loadAnimations();

        return .{
            .root_nodes = root_nodes,
            .resources = parser.resources,
        };
    }

    if (json.meshes) |gltf_meshes| {
        const root_nodes = try parser.gpa.alloc(*Node, 1);
        const nodes = try parser.gpa.alloc(Node, 1);
        nodes[0] = Node{ .local_transform = .{} };
        root_nodes[0] = &nodes[0];
        parser.resources.nodes = nodes;

        try parser.loadTextures();
        try parser.loadMaterials();
        parser.resources.models = try parser.gpa.alloc(Model, 1);
        parser.resources.models[0] = try parser.loadModel(&gltf_meshes[0]);
        parser.resources.models[0].node = &nodes[0];

        return .{
            .root_nodes = root_nodes,
            .resources = parser.resources,
        };
    }

    return error.NothingToLoad;
}

fn dupeStride(allocator: Allocator, data: []const u8, count: usize, size: usize, stride: usize, comptime alignment: ?u29) !(if (alignment) |alg| []align(alg) u8 else []u8) {
    const bytes = try allocator.allocWithOptions(u8, count * size, alignment, null);
    for (0..count) |i| {
        for (0..size) |byte| {
            bytes[size * i + byte] = data[stride * i + byte];
        }
    }
    return bytes;
}

pub fn accessorComponentByteSize(accessor: Gltf.Accessor) usize {
    return switch (accessor.componentType) {
        .byte, .unsigned_byte => @sizeOf(u8),
        .short, .unsigned_short => @sizeOf(u16),
        .unsigned_int => @sizeOf(u32),
        .float => @sizeOf(f32),
    };
}

pub fn accessorVertexAttributeType(accessor: Gltf.Accessor) Mesh.VertexAttribute.Type {
    return switch (accessor.componentType) {
        .float => .f32,
        .unsigned_short => .u16,
        else => {
            gltf_log.err("vertex attribute: {}", .{accessor.componentType});
            @panic("unimplemented: vertex attribute types");
        },
    };
}

const AccessorType = enum {
    scalar,
    vec2,
    vec3,
    vec4,
    mat2,
    mat3,
    mat4,
    pub fn componentCount(self: @This()) usize {
        return switch (self) {
            .scalar => 1,
            .vec2 => 2,
            .vec3 => 3,
            .vec4, .mat2 => 4,
            .mat3 => 9,
            .mat4 => 16,
        };
    }
};

pub fn accessorTypeEnum(accessor: Gltf.Accessor) !AccessorType {
    const t = accessor.type;
    const map = std.StaticStringMap(AccessorType).initComptime(.{
        .{ "SCALAR", .scalar },
        .{ "VEC2", .vec2 },
        .{ "VEC3", .vec3 },
        .{ "VEC4", .vec4 },
        .{ "MAT2", .mat2 },
        .{ "MAT3", .mat3 },
        .{ "MAT4", .mat4 },
    });
    return map.get(t) orelse error.UnknownAccessorType;
}

pub fn animationProperty(channel: Gltf.Animation.Channel) !Animation.AnimatedProperty {
    const map = std.StaticStringMap(Animation.AnimatedProperty).initComptime(.{
        .{ "translation", .translation },
        .{ "rotation", .rotation },
        // .{ "scale", .scale },
        // .{ "weights", .weights },
    });
    return map.get(channel.target.path) orelse error.UnknownAnimationProperty;
}

pub fn animationInterpolationFn(sampler: Gltf.Animation.Sampler) !(*const fn (f32) f32) {
    _ = sampler;
    return error.UnknownInterpolationFunction;
}
