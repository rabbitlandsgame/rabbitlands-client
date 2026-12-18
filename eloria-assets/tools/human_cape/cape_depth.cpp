// Slice each posed triangle at each relevant X, then intersect the slice
// with parallel lines below the yoke and a fan over the shoulder.
// out and inner store the farthest and closest positive intersections.
#include <algorithm>
#include <array>
#include <cmath>
#include <numeric>
#include <vector>
using namespace std;
struct Pt
{
    double x, y, z;
};
struct P
{
    double y, z;
};
static inline double cross(P a, P b)
{
    return a.y * b.z - a.z * b.y;
}
extern "C"
#if defined(_WIN32)
    __declspec(dllexport)
#endif
    void
    depth(int n, int w, int h, int nv, int nf, double scale, double step, double y0, double xmin,
          double arcmin, const Pt *p, const int *f, double *out, double *inner)
{
    vector<P> dirs(h);
    // A close inspection may cover only the waist or only the shoulder.
    // Keep both passes within the allocated row even if the pivot is outside it.
    const int half = min(h, max(0, int(round(-arcmin / step))));
    for (int k = 0; k < h; ++k)
    {
        double angle = max(0., arcmin + step * k) / scale;
        dirs[k] = {sin(angle), -cos(angle)};
    }
    for (int frame = 0; frame < n; ++frame, p += nv, out += w * h, inner += w * h)
    {
        for (int j = 0; j < nf * 3; j += 3)
        {
            const Pt *a = p + f[j], *b = p + f[j + 1], *c = p + f[j + 2];
            if (a->x > b->x)
                swap(a, b);
            if (b->x > c->x)
                swap(b, c);
            if (a->x > b->x)
                swap(a, b);
            if (a->x > xmin + step * w || c->x < xmin || c->x - a->x < 1.e-12 ||
                max({a->y, b->y, c->y}) < y0 + min(0., arcmin))
                continue;
            int lo = max(0, int(ceil((a->x - xmin) / step))),
                hi = min(w - 1, int(floor((c->x - xmin) / step)));
            for (int m = lo; m <= hi; ++m)
            {
                double x = xmin + m * step;
                auto lerp = [&](const Pt *l, const Pt *r) {
                    double t = (x - l->x) / (r->x - l->x);
                    return P{(1. - t) * l->y + t * r->y - y0, (1. - t) * l->z + t * r->z};
                };
                P s = lerp(a, c), t = (x < b->x ? lerp(a, b) : lerp(b, c));
                if (!isfinite(t.y) || !isfinite(t.z))
                    continue;
                if (s.y > t.y)
                    swap(s, t);
                P d = {t.y - s.y, t.z - s.z};
                int idx = m * h;
                auto touch = [&](int k, double r) {
                    if (r > .012 && r < .38)
                    {
                        auto i = idx + k;
                        out[i] = max(out[i], r);
                        inner[i] = min(inner[i], r);
                    }
                };
                if (s.y < 0 && d.y > 1e-9)
                {
                    int k0 = max(0, int(ceil((s.y - arcmin) / step))),
                        k1 = min(half - 1, int(floor((t.y - arcmin) / step)));
                    for (int k = k0; k <= k1; ++k)
                        touch(k, -(s.z + d.z * ((k * step + arcmin - s.y) / d.y)));
                }
                if (t.y < 0)
                    continue;
                auto angle = [&](P a) { return atan2(max(0., a.y), -a.z) * scale; };
                if (s.y < 0 && d.y > 1e-9)
                {
                    s.z -= s.y * (d.z / d.y);
                    s.y = 0.;
                    d = {t.y, t.z - s.z};
                }
                double sa = angle(s), ta = angle(t);
                int k0 = max(half, int(ceil((min(sa, ta) - arcmin) / step))),
                    k1 = min(h - 1, int(floor((max(sa, ta) - arcmin) / step)));
                double z = cross(s, d);
                for (int k = k0; k <= k1; ++k)
                    touch(k, z / cross(dirs[k], d));
            }
        }
    }
}

// Check the actual cloth triangles at the collar. Radial samples can miss
// metal studs, overhanging plates and small points between adjacent rays.
// The tree uses the same split in each frame. Refit only the bounds.

namespace
{
using Face = array<int, 3>;

Pt sub(Pt a, Pt b)
{
    return {a.x - b.x, a.y - b.y, a.z - b.z};
}
Pt axis(Pt a, Pt b)
{
    return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x};
}
double dot(Pt a, Pt b)
{
    return a.x * b.x + a.y * b.y + a.z * b.z;
}

struct Box
{
    Pt lo, hi;
    void add(Pt p)
    {
        lo = {min(lo.x, p.x), min(lo.y, p.y), min(lo.z, p.z)};
        hi = {max(hi.x, p.x), max(hi.y, p.y), max(hi.z, p.z)};
    }
    bool overlaps(const Box &b, double gap) const
    {
        return lo.x <= b.hi.x + gap && b.lo.x <= hi.x + gap && lo.y <= b.hi.y + gap &&
               b.lo.y <= hi.y + gap && lo.z <= b.hi.z + gap && b.lo.z <= hi.z + gap;
    }
};

struct Triangle
{
    Pt a, b, c;
    Box box;
    void update(const Pt *p, Face f)
    {
        a = p[f[0]];
        b = p[f[1]];
        c = p[f[2]];
        box = {a, a};
        box.add(b);
        box.add(c);
    }
    double center(int k) const
    {
        return k == 0 ? a.x + b.x + c.x : k == 1 ? a.y + b.y + c.y : a.z + b.z + c.z;
    }

    // Overlap along a separating axis gives an interval of translation.
    // The first axis to separate the cloth from the obstacle gives the lift.
    double lift(const Triangle &obstacle, Pt direction, double gap) const
    {
        double height = .02;
        auto test = [&](Pt n) {
            double norm = dot(n, n);
            if (norm < 1.e-22)
                return true;
            double padding = gap * sqrt(norm);
            double l = dot(a, n), m = dot(b, n), r = dot(c, n);
            double x = dot(obstacle.a, n), y = dot(obstacle.b, n), z = dot(obstacle.c, n);
            double forward = max({x, y, z}) - min({l, m, r}) + padding;
            double backward = max({l, m, r}) - min({x, y, z}) + padding;
            if (forward < 0 || backward < 0)
                return false;
            double stride = dot(n, direction);
            if (stride > 0)
                height = min(height, forward / stride);
            if (stride < 0)
                height = min(height, -backward / stride);
            return true;
        };
        Pt u[] = {sub(b, a), sub(c, b), sub(a, c)};
        Pt v[] = {sub(obstacle.b, obstacle.a), sub(obstacle.c, obstacle.b),
                  sub(obstacle.a, obstacle.c)};
        Pt n = axis(u[0], u[1]), other = axis(v[0], v[1]);
        if (!test(n) || !test(other))
            return 0;
        for (Pt s : u)
            for (Pt t : v)
                if (!test(axis(s, t)))
                    return 0;
        // Parallel neighbors can also be separated in the plane.
        for (int k = 0; k < 3; ++k)
            if (!test(axis(n, u[k])) || !test(axis(other, v[k])))
                return 0;
        return height;
    }
};

struct Patch
{
    vector<Triangle> cloth;
    vector<int> order;
    vector<Box> bounds;
    Patch(int count) : cloth(count), order(count), bounds(count * 4)
    {
        iota(order.begin(), order.end(), 0);
    }
    void refit(int id, int start, int end, bool initial)
    {
        auto &box = bounds[id];
        if (initial || end - start <= 6)
        {
            box = cloth[order[start]].box;
            for (int i = start + 1; i < end; ++i)
            {
                const Box &b = cloth[order[i]].box;
                box.add(b.lo);
                box.add(b.hi);
            }
        }
        if (end - start <= 6)
            return;
        int middle = (start + end) / 2;
        if (initial)
        {
            Pt span = sub(box.hi, box.lo);
            int k = span.x > span.y ? (span.x > span.z ? 0 : 2) : (span.y > span.z ? 1 : 2);
            auto less = [&](int a, int b) { return cloth[a].center(k) < cloth[b].center(k); };
            nth_element(order.begin() + start, order.begin() + middle, order.begin() + end, less);
        }
        refit(2 * id, start, middle, initial);
        refit(2 * id + 1, middle, end, initial);
        box = bounds[2 * id];
        box.add(bounds[2 * id + 1].lo);
        box.add(bounds[2 * id + 1].hi);
    }
    void visit(int id, int start, int end, const Triangle &body, double gap, const Pt *directions,
               double *lift) const
    {
        if (!bounds[id].overlaps(body.box, gap))
            return;
        if (end - start <= 6)
        {
            for (int i = start; i < end; ++i)
            {
                int k = order[i];
                const auto &t = cloth[k];
                if (t.box.overlaps(body.box, gap))
                    lift[k] = max(lift[k], t.lift(body, directions[k], gap));
            }
            return;
        }
        int middle = (start + end) / 2;
        visit(2 * id, start, middle, body, gap, directions, lift);
        visit(2 * id + 1, middle, end, body, gap, directions, lift);
    }
};
} // namespace

extern "C"
#if defined(_WIN32)
    __declspec(dllexport)
#endif
    void
    contact(int frames, int count, int nf, int vertices, int faces, double gap, const Pt *cloth,
            const Face *seams, const Pt *body, const Face *mesh, const Pt *directions, double *lift)
{
    if (nf <= 0 || faces <= 0 || count <= 0 || vertices <= 0)
        return;
    Patch patch(nf);
    for (int k = 0; k < frames; ++k, cloth += count, body += vertices, lift += nf, directions += nf)
    {
        for (int i = 0; i < nf; ++i)
            patch.cloth[i].update(cloth, seams[i]);
        patch.refit(1, 0, nf, k == 0);
        for (int i = 0; i < faces; ++i)
        {
            Triangle t;
            t.update(body, mesh[i]);
            patch.visit(1, 0, nf, t, gap, directions, lift);
        }
    }
}
