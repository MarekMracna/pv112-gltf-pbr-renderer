const std = @import("std");

const Gltf = @This();

extensionsUsed: ?[]const []const u8 = null,
extensionsRequired: ?[]const []const u8 = null,
accessors: ?[]const Accessor = null,
animations: ?[]const Animation = null,
asset: Asset,
buffers: ?[]Buffer = null,
bufferViews: ?[]const BufferView = null,
images: ?[]const Image = null,
materials: ?[]const Material = null,
meshes: ?[]const Mesh = null,
nodes: ?[]const Node = null,
samplers: ?[]const Sampler = null,
scene: ?Id = null,
scenes: ?[]const Scene = null,
textures: ?[]const Texture = null,
extensions: ?Extensions = null,
pub const Extensions = struct {
    KHR_lights_punctual: ?struct {
        lights: []const Light,
        pub const Light = struct {
            color: [3]f64 = .{ 1, 1, 1 },
            intensity: f64 = 1,
            spot: ?struct {
                innerConeAngle: f64 = 0,
                outerConeAngle: f64 = 0.7853981633974483,
            } = null,
            type: []const u8,
            range: ?f64 = null,
        };
    } = null,
};

pub const Accessor = struct {
    bufferView: ?Id = null,
    byteOffset: usize = 0,
    componentType: ComponentType,
    normalized: bool = false,
    count: usize,
    type: []const u8,
    max: ?[]const f64 = null,
    min: ?[]const f64 = null,
    sparse: ?Sparse = null,
    name: ?[]const u8 = null,
    pub const ComponentType = enum(usize) {
        byte = 5120,
        unsigned_byte = 5121,
        short = 5122,
        unsigned_short = 5123,
        unsigned_int = 5125,
        float = 5126,
    };
    pub const Sparse = struct {
        count: usize,
        indices: Indices,
        values: Values,
        pub const Indices = struct {
            bufferView: Id,
            byteOffset: usize = 0,
            componentType: enum(usize) {
                unsigned_byte = 5121,
                unsigned_short = 5123,
                unsigned_int = 5125,
            },
        };
        pub const Values = struct {
            bufferView: Id,
            byteOffset: usize = 0,
        };
    };
};
pub const Animation = struct {
    channels: []const Channel,
    samplers: []const Animation.Sampler,
    name: ?[]const u8 = null,
    pub const Channel = struct {
        sampler: Id,
        target: Target,

        pub const Target = struct {
            node: ?Id = null,
            path: []const u8,
        };
    };
    pub const Sampler = struct {
        input: Id,
        interpolation: []const u8 = "LINEAR",
        output: Id,
    };
};
pub const Asset = struct {
    copyright: ?[]const u8 = null,
    generator: ?[]const u8 = null,
    version: []const u8,
    minVersion: ?[]const u8 = null,
};
pub const Buffer = struct {
    bytes: ?[]const u8 = null,
    uri: ?[]const u8 = null,
    byteLength: usize,
    name: ?[]const u8 = null,
};
pub const BufferView = struct {
    buffer: Id,
    byteOffset: usize = 0,
    byteLength: usize,
    byteStride: ?u8 = null,
    target: ?Target = null,
    name: ?[]const u8 = null,
    pub const Target = enum(usize) {
        array_buffer = 34962,
        element_array_buffer = 34963,
    };
};
pub const Id = usize;
pub const Image = struct {
    uri: ?[:0]const u8 = null,
    mimeType: ?[]const u8 = null,
    bufferView: ?Id = null,
    name: ?[]const u8 = null,
};
pub const Material = struct {
    name: ?[]const u8 = null,
    pbrMetallicRoughness: ?PbrMetallicRoughness = null,
    normalTexture: ?NormalTextureInfo = null,
    occlusionTexture: ?OcclusionTextureInfo = null,
    emissiveTexture: ?TextureInfo = null,
    emissiveFactor: [3]f64 = .{ 0, 0, 0 },
    extensions: ?MaterialExtensions = null,
    pub const PbrMetallicRoughness = struct {
        baseColorFactor: [4]f64 = .{ 1, 1, 1, 1 },
        baseColorTexture: ?TextureInfo = null,
        roughnessFactor: f64 = 1,
        metallicRoughnessTexture: ?TextureInfo = null,
    };
    pub const NormalTextureInfo = struct {
        index: Id,
        texCoord: usize = 0,
        scale: f64 = 1,
    };
    pub const OcclusionTextureInfo = struct {
        index: Id,
        texCoord: usize = 0,
        strength: f64 = 1,
    };
    pub const MaterialExtensions = struct {
        KHR_materials_diffuse_transmission: ?struct {
            diffuseTransmissionFactor: f64 = 0,
            diffuseTransmissionTexture: ?TextureInfo = null,
            diffuseTransmissionColorFactor: [3]f64 = [3]f64{ 1, 1, 1 },
            diffuseTransmissionColorTexture: ?TextureInfo = null,
        } = null,
    };
};
pub const Mesh = struct {
    primitives: []const Primitive,
    weights: ?[]const f64 = null,
    name: ?[]const u8 = null,

    pub const Primitive = struct {
        attributes: std.json.ArrayHashMap(Id),
        indices: ?Id = null,
        material: ?Id = null,
        mode: enum(usize) {
            points = 0,
            lines = 1,
            line_loop = 2,
            line_strip = 3,
            triangles = 4,
            triangle_strip = 5,
            triangle_fan = 6,
        } = .triangles,
        targets: ?std.json.ArrayHashMap(Id) = null,
    };
};
pub const Node = struct {
    camera: ?Id = null,
    children: ?[]const Id = null,
    skin: ?Id = null,
    matrix: ?[]const f64 = null,
    mesh: ?Id = null,
    rotation: ?[]const f64 = null,
    scale: ?[]const f64 = null,
    translation: ?[]const f64 = null,
    weights: ?[]const f64 = null,
    name: ?[]const u8 = null,
    extensions: ?NodeExtensions = null,
    pub const NodeExtensions = struct {
        KHR_lights_punctual: ?struct {
            light: Id,
        } = null,
    };
};
pub const Sampler = struct {
    magFilter: ?enum(usize) {
        nearest = 9728,
        linear = 9729,
    } = null,
    minFilter: ?enum(usize) {
        nearest = 9728,
        linear = 9729,
        nearest_mipmap_nearest = 9984,
        linear_mipmap_nearest = 9985,
        nearest_mipmap_linear = 9986,
        linear_mipmap_linear = 9987,
    } = null,
    wrapS: enum(usize) {
        clamp_to_edge = 33071,
        mirrored_repeat = 33648,
        repeat = 10497,
    } = .repeat,
    wrapT: enum(usize) {
        clamp_to_edge = 33071,
        mirrored_repeat = 33648,
        repeat = 10497,
    } = .repeat,
};
pub const Scene = struct {
    nodes: ?[]const Id,
    name: ?[]const u8 = null,
};
pub const Texture = struct {
    sampler: ?Id = null,
    source: ?Id = null,
    name: ?[]const u8 = null,
};
pub const TextureInfo = struct {
    index: Id,
    texCoord: usize = 0,
};

pub const Glb = struct {
    pub const FileHeader = extern struct {
        pub const MAGIC = 0x46546C67; // ascii: glTF
        magic: u32,
        version: u32,
        length: u32,
    };

    pub const ChunkHeader = extern struct {
        length: u32,
        type: enum(u32) {
            json = 0x4E4F534A, // ascii: JSON
            bin = 0x004E4942, // ascii: BIN\0
            _, // extensions, we may ignore them
        },
    };

    pub const Chunk = struct {
        header: ChunkHeader,
        data: []const u8,
    };
};
