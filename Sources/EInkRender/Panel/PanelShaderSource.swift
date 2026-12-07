/// The panel shaders, compiled at runtime: the SwiftPM command line does not
/// compile `.metal` files.
///
/// Every formula here mirrors `PanelMath` in EInkKit, written the same way
/// (`a·(1 − t) + b·t`, clamp after the sum) so the two agree to float precision;
/// `PanelRendererTests` holds them to it.
enum PanelShaderSource {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Params {
        float ghostStrength;
        float ghostDecay;
        float ghostCap;
        float grain;
        float4 ink;
        float4 paper;
        uint pixelScale;
        uint frame;
        uint partial;
        uint padding;
    };

    // RefreshFrame, in declaration order.
    constant uint kFlickerInverse = 0;
    constant uint kApproach = 1;
    constant uint kSettled = 2;
    constant uint kSolidBlack = 3;

    static float mixf(float a, float b, float t) { return a * (1.0 - t) + b * t; }
    static bool isChanged(float a, float b) { return abs(a - b) > (1.0 / 512.0); }
    static float shownValue(float target, float residue) { return clamp(target + residue, 0.0, 1.0); }

    static float frameValue(uint frame, float previousShown, float target, float newResidue, bool changed) {
        if (frame == kFlickerInverse) { return changed ? mixf(previousShown, 1.0 - target, 0.5) : previousShown; }
        if (frame == kApproach) { return changed ? mixf(previousShown, target, 0.6) : previousShown; }
        if (frame == kSettled) { return shownValue(target, newResidue); }
        if (frame == kSolidBlack) { return 0.0; }
        return 1.0;
    }

    kernel void updateResidue(
        texture2d<float, access::read> previousTarget [[texture(0)]],
        texture2d<float, access::read> target [[texture(1)]],
        texture2d<float, access::read> oldResidue [[texture(2)]],
        texture2d<float, access::write> newResidue [[texture(3)]],
        constant Params &p [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]])
    {
        if (gid.x >= target.get_width() || gid.y >= target.get_height()) { return; }
        float residue = 0.0;
        if (p.partial != 0) {
            float before = previousTarget.read(gid).r;
            float after = target.read(gid).r;
            residue = oldResidue.read(gid).r;
            if (isChanged(before, after)) {
                residue = clamp(p.ghostDecay * residue + p.ghostStrength * (before - after), -p.ghostCap, p.ghostCap);
            }
        }
        newResidue.write(float4(residue), gid);
    }

    struct VertexOut { float4 position [[position]]; };

    vertex VertexOut fullScreen(uint vid [[vertex_id]]) {
        float2 corner = float2((vid << 1) & 2, vid & 2);
        VertexOut out;
        out.position = float4(corner * 2.0 - 1.0, 0.0, 1.0);
        return out;
    }

    static float panelValue(
        uint2 panel,
        texture2d<float, access::read> previousTarget,
        texture2d<float, access::read> target,
        texture2d<float, access::read> oldResidue,
        texture2d<float, access::read> newResidue,
        constant Params &p)
    {
        float before = previousTarget.read(panel).r;
        float after = target.read(panel).r;
        float previousShown = shownValue(before, oldResidue.read(panel).r);
        return frameValue(p.frame, previousShown, after, newResidue.read(panel).r, isChanged(before, after));
    }

    fragment float4 present(
        VertexOut in [[stage_in]],
        texture2d<float, access::read> previousTarget [[texture(0)]],
        texture2d<float, access::read> target [[texture(1)]],
        texture2d<float, access::read> oldResidue [[texture(2)]],
        texture2d<float, access::read> newResidue [[texture(3)]],
        texture2d<float, access::read> grain [[texture(4)]],
        constant Params &p [[buffer(0)]])
    {
        uint2 pixel = uint2(in.position.xy);
        uint2 limit = uint2(target.get_width() - 1, target.get_height() - 1);
        uint2 panel = min(pixel / p.pixelScale, limit);
        float value = panelValue(panel, previousTarget, target, oldResidue, newResidue, p);
        float noise = grain.read(pixel % uint2(grain.get_width(), grain.get_height())).r;
        float g = p.grain * (noise - 0.5);
        float3 colour = float3(mixf(p.ink.r, p.paper.r, value), mixf(p.ink.g, p.paper.g, value), mixf(p.ink.b, p.paper.b, value));
        return float4(clamp(colour + g, 0.0, 1.0), 1.0);
    }

    fragment float values(
        VertexOut in [[stage_in]],
        texture2d<float, access::read> previousTarget [[texture(0)]],
        texture2d<float, access::read> target [[texture(1)]],
        texture2d<float, access::read> oldResidue [[texture(2)]],
        texture2d<float, access::read> newResidue [[texture(3)]],
        constant Params &p [[buffer(0)]])
    {
        return panelValue(uint2(in.position.xy), previousTarget, target, oldResidue, newResidue, p);
    }
    """
}
