// Fragment-shader approximation of the shape filter described in Intel's
// Conservative Morphological Anti-Aliasing 2.0 article (sections 3 and 4).
// https://www.intel.com/content/www/us/en/developer/articles/technical/conservative-morphological-anti-aliasing-20.html
// Resolve one pixel from the source image, using bounded searches in place of
// the reference implementation's edge buffers and deferred compute writes.

const float EdgeThreshold = 0.065;
const int MaxArmLength = 8;

const ivec2 Directions[4] = ivec2[4](
    ivec2(1, 0), ivec2(0, 1), ivec2(-1, 0), ivec2(0, -1)
);

vec3 CmaaColor(ivec2 pixel)
{
    return FetchColor(clamp(pixel, ivec2(0), ivec2(RESOLUTION) - 1));
}

bool CmaaInBounds(ivec2 pixel)
{
    return all(greaterThanEqual(pixel, ivec2(0))) && all(lessThan(pixel, ivec2(RESOLUTION)));
}

float CmaaDifference(vec3 a, vec3 b)
{
    vec3 difference = abs(a - b);
    return max(difference.r, max(difference.g, difference.b));
}

bool CmaaMatches(vec3 a, vec3 b, float tolerance)
{
    return CmaaDifference(a, b) <= tolerance;
}

int CmaaArmLength(ivec2 start, ivec2 tangent, ivec2 normal, vec3 inside, vec3 outside, float tolerance)
{
    int length = 0;
    for (int i = 0; i < MaxArmLength; ++i) {
        ivec2 pixel = start + tangent * i;
        if (!CmaaInBounds(pixel) || !CmaaInBounds(pixel + normal)) break;
        if (!CmaaMatches(FetchColor(pixel), inside, tolerance) ||
            !CmaaMatches(FetchColor(pixel + normal), outside, tolerance)) break;
        ++length;
    }
    return length;
}

float CmaaStepWeight(ivec2 pixel, ivec2 tangent, ivec2 normal, vec3 inside, vec3 outside, float tolerance)
{
    // Look for a one-pixel step into this side of the silhouette. The opposite
    // side resolves the complementary step in its own fragment invocation.
    for (int distance = 1; distance <= MaxArmLength / 2; ++distance) {
        ivec2 next = pixel + tangent * distance;
        if (!CmaaInBounds(next) || !CmaaInBounds(next + normal)) return 0.0;
        vec3 nextInside = FetchColor(next);
        vec3 nextOutside = FetchColor(next + normal);
        if (!CmaaMatches(nextOutside, outside, tolerance)) return 0.0;
        if (CmaaMatches(nextInside, inside, tolerance)) continue;
        if (!CmaaMatches(nextInside, outside, tolerance)) return 0.0;

        int otherArm = CmaaArmLength(next - normal, tangent, normal, inside, outside, tolerance);
        if (otherArm < 2) return 0.0;
        int thisArm = min(MaxArmLength, distance + CmaaArmLength(pixel - tangent, -tangent, normal, inside, outside, tolerance));
        int shortArm = min(thisArm, otherArm);
        int totalLength = thisArm + otherArm;
        if (totalLength < 5 || max(thisArm, otherArm) * 2 > shortArm * 3) return 0.0;

        // Fit a line between the two arm midpoints. At this pixel's center,
        // the line's distance from the staircase is its missing coverage.
        float centerToMidpoint = 0.5 * float(thisArm) - (float(distance) - 0.5);
        return clamp(2.0 * centerToMidpoint / float(totalLength), 0.0, 0.5);
    }
    return 0.0;
}

void fragment()
{
    ivec2 pixel = PIXCOORD;
    vec3 center = FetchColor(pixel);
    COLOR = center;

    vec3 neighbors[4];
    vec4 contrast;
    for (int i = 0; i < 4; ++i) {
        neighbors[i] = CmaaColor(pixel + Directions[i]);
        contrast[i] = CmaaDifference(center, neighbors[i]);
    }
    if (max(max(contrast.x, contrast.y), max(contrast.z, contrast.w)) < EdgeThreshold) return;

    // Suppress edges dominated by a stronger crossing edge.
    vec4 crossing = max(contrast.yzwx, contrast.wxyz);
    bvec4 edges = greaterThanEqual(contrast - 0.25 * crossing, vec4(EdgeThreshold));
    if (!any(edges)) return;

    vec3 correction = vec3(0.0);
    int steps = 0;
    for (int i = 0; i < 4; ++i) {
        if (!edges[i]) continue;
        int opposite = (i + 2) % 4;
        // A pair of parallel edges can be a thin feature. Keep it sharp.
        if (edges[opposite]) continue;

        ivec2 normal = Directions[i];
        ivec2 tangent = Directions[(i + 1) % 4];
        float tolerance = 0.4 * contrast[i];
        float forward = CmaaStepWeight(pixel, tangent, normal, center, neighbors[i], tolerance);
        float backward = CmaaStepWeight(pixel, -tangent, normal, center, neighbors[i], tolerance);
        float weight = max(forward, backward);
        if (weight > 0.0) {
            correction += weight * (neighbors[i] - center);
            ++steps;
        }
    }
    if (steps > 0) {
        COLOR = center + correction / float(steps);
        return;
    }

    // Blend the tip of a small corner if both crossing neighbors belong to
    // the same surface. Leave isolated pixels and parallel edges alone.
    for (int i = 0; i < 4; ++i) {
        int next = (i + 1) % 4;
        if (!edges[i] || !edges[next] || edges[(i + 2) % 4] || edges[(i + 3) % 4]) continue;

        float tolerance = 0.4 * min(contrast[i], contrast[next]);
        if (!CmaaMatches(neighbors[i], neighbors[next], tolerance)) continue;
        vec3 corner = CmaaColor(pixel + Directions[i] + Directions[next]);
        vec3 outside = 0.5 * (neighbors[i] + neighbors[next]);
        if (CmaaMatches(corner, outside, tolerance)) {
            COLOR = mix(center, outside, 0.2);
        }
        return;
    }
}
