using UnityEngine;
using Brush = TextureForge.VFX.ForgeBatch.Brush;

namespace TextureForge.VFX
{
    internal sealed partial class ForgeRenderer
    {
        private void Orb()
        {
            float opacity = 1 - scatter;
            Glow(size * 2.12f, .34f * opacity);
            Haze(.55f, -.13f, .56f);
            float tilt = .31f + .11f * Mathf.Sin(flow * 1.1f);
            Vector3 axis = new Vector3(.91f, .17f, .38f).normalized;
            Vector3 other = Vector3.Cross(axis, new Vector3(-.22f, 1, tilt)).normalized;
            Arc(Vector3.zero, axis, other, size * (.55f + .061f * recipe.spread),
                seed * Tau + spin * 1.28f, 3.64f, size * .027f, Tint(.22f, .24f, .63f, .54f * opacity));
            if (detail > 0)
                Arc(Vector3.zero, new Vector3(.87f, -.49f, 0), Vector3.forward, size * .69f,
                    spin * .92f - 3.1f, 2.14f, size * .016f, Tint(.38f, .16f, .42f, .54f * opacity));
            Crystals(false);
            Specks();
        }

        private void Crystals(bool frost)
        {
            for (int i = 0; i < data.Shards.Length; i++)
            {
                Mote s = data.Shards[i];
                float phi = s.phase * Tau + spin * (frost ? .18f : .89f + .11f * s.rate);
                Vector3 radial = Radial(phi);
                Vector3 side = new Vector3(-radial.z, 0, radial.x);
                float drift = Mathf.Sin(flow * 1.68f * s.rate + s.phase * 9.2f);
                Vector3 pos, axis;
                float length;
                if (frost)
                {
                    float edge = Fract(s.radius * 1.83f + s.tilt * .62f);
                    axis = (Vector3.up + radial * (.09f + edge * .94f) + side * (.2f * s.tilt)).normalized;
                    length = size * (.54f + .47f * s.size) * (1 - .58f * edge);
                    pos = size * (radial * (edge * .24f * recipe.spread) - Vector3.up * .32f) + axis * (.42f * length);
                }
                else
                {
                    float elevation = .64f * s.height + .09f * drift * recipe.turbulence;
                    float radius = .572f + .158f * s.radius * recipe.spread + .038f * s.tilt;
                    Vector3 orbit = radial * Mathf.Cos(elevation) + Vector3.up * Mathf.Sin(elevation);
                    pos = size * radius * orbit;
                    axis = (Vector3.up * (.65f + .52f * s.height)
                        + radial * (.15f + s.tilt * .79f) + side * (.44f * drift - .31f)).normalized;
                    length = size * s.size * (.136f + s.tilt * .042f);
                }
                Vector3 exit = (radial + Vector3.up * (.29f + s.height * .82f)).normalized;
                pos += diameter * scatter * recipe.spread * (exit * (.27f + s.radius) - Vector3.up * (.31f * scatter));
                axis = (axis + side * (scatter * s.rate) + radial * (s.tilt * scatter)).normalized;
                Vector3 east = Vector3.Cross(axis, side).normalized;
                Vector3 north = Vector3.Cross(axis, east);
                float radiusScale = length * ((frost ? .105f : .151f) + .048f * s.radius);
                float roll = s.phase * 5 + flow * (frost ? .08f : .93f * s.rate) + scatter * 4;
                Vector3 width = (east * Mathf.Cos(roll) + north * Mathf.Sin(roll)) * radiusScale;
                ice.Shard(pos, axis * length, width, Vector3.Cross(axis, width), s.tilt, 1 - scatter * .51f);
                if (detail > 1)
                {
                    float gleam = Mathf.Max(0, Mathf.Cos(roll * 3.2f + s.height * 7));
                    gleam *= gleam;
                    gleam *= gleam;
                    float flare = Mathf.Min(length * .69f, size * .19f) * (.55f + gleam * .57f);
                    Vector3 tip = pos + .53f * length * axis + width * (.58f * s.tilt) + Vector3.Cross(axis, width) * .27f;
                    front.Sprite(Brush.Star, tip, flare, flare * 1.3f, .16f,
                        Tint(.08f, .92f, .36f, gleam * gleam * (1 - scatter) * .75f));
                }
            }
        }

        private void Glow(float width, float strength)
        {
            back.Sprite(Brush.Halo, Vector3.zero, width, width, 0, Tint(.77f, 0, .23f, strength));
        }

        private void Haze(float radius, float height, float width)
        {
            if (recipe.mist <= 0) return;
            int count = 4 + detail;
            for (int i = 0; i < count; i++)
            {
                float t = i * .618034f + seed;
                float phase = t * Tau + spin * .67f;
                float drift = Mathf.Sin(phase + flow * 1.31f);
                var pos = (Radial(phase) * (radius + drift * .038f)
                    + Vector3.up * (height + .19f * drift)) * size;
                float d = size * (width + .34f * Fract(t * 3.41f));
                back.Sprite(Brush.Mist, pos, d, d * .72f, drift * .29f, Tint(.57f, .08f, .35f,
                    recipe.mist * (.64f + .18f * drift) * (1 - .52f * scatter)), t);
            }
        }

        private void Arc(Vector3 center, Vector3 right, Vector3 up, float radius, float start,
            float span, float width, Vector4 paint, bool closed = false)
        {
            int segments = Mathf.Max(8, Mathf.CeilToInt(steps * Mathf.Abs(span) / Tau));
            for (int i = 0; i <= segments; i++)
            {
                float t = (float)i / segments;
                float angle = start + t * span;
                float sin = Mathf.Sin(angle), cos = Mathf.Cos(angle);
                Vector3 pos = center + radius * (right * cos + up * sin);
                float taper = closed ? 1 : Mathf.Sin(t * Mathf.PI);
                Vector4 tint = paint;
                tint.w *= taper;
                front.Knot(Brush.Ribbon, pos, up * cos - right * sin, width * (.27f + .73f * taper), t, tint, i == 0);
            }
        }

        private void Wake(Vector3 path)
        {
            if (path.sqrMagnitude < 1e-10f) return;
            float length = Mathf.Min(path.magnitude, diameter * (3.4f + .48f * recipe.speed));
            Vector3 axis = path.normalized;
            Vector3 side = Vector3.Cross(axis, Mathf.Abs(axis.y) > .93f ? Vector3.right : Vector3.up).normalized;
            Vector3 up = Vector3.Cross(side, axis);
            float strength = Mathf.Min(1, length / diameter) * (1 - scatter / .65f);
            for (int j = 0; j < (detail > 1 ? 3 : 1); j++)
            {
                for (int i = 0; i <= steps; i++)
                {
                    float t = (float)i / steps;
                    float angle = spin + j * 2.09f + 4.7f * t;
                    float radius = j == 0 ? 0 : size * (.36f + .1f * recipe.turbulence) * (1 - t);
                    Vector3 pos = -axis * (length * t) + radius * (side * Mathf.Cos(angle) + up * Mathf.Sin(angle));
                    float width = size * (j == 0 ? .85f : .088f) * (1 - .94f * t);
                    Vector4 tint = j == 0 ? Tint(.82f, .06f, .24f, .47f) : Tint(.21f, .34f, .6f, .87f);
                    tint.w *= strength * (1 - t) * (1 - t);
                    front.Knot(Brush.Ribbon, pos, axis, width, t, tint, i == 0);
                }
            }
        }

        private void Shock()
        {
            float r = diameter * scatter * (.78f + .45f * recipe.spread);
            float f = Mathf.Sin(Mathf.PI * scatter);
            Arc(Vector3.zero, Vector3.right, Vector3.forward, r, 0, Tau, diameter * .072f * f,
                Tint(.33f, .34f, .53f, f * (1 - scatter)), true);
            front.Sprite(Brush.Flash, Vector3.zero, size * 2.48f, size * 1.38f, .12f,
                Tint(.12f, .78f, .3f, f * (1 - scatter) * .6f));
        }

        private void Specks()
        {
            for (int i = 0; i < data.Motes.Length; i++)
            {
                Mote m = data.Motes[i];
                float u = Fract(m.phase + flow * .37f * m.rate);
                float angle = Tau * m.phase + spin * m.rate;
                Vector3 radial = Radial(angle);
                float drift = Mathf.Sin(flow * 2.8f * m.rate + 8.6f * m.tilt);
                float glow = Mathf.Sin(u * Mathf.PI);
                float d = size * m.size * .067f;
                float h = d, tilt = m.tilt * .34f;
                Brush brush = i % 5 == 0 ? Brush.Star : Brush.Ember;
                Vector3 pos;
                switch (recipe.generator)
                {
                    case "fire":
                    case "smoke":
                    case "aura":
                        float baseRadius = recipe.generator == "aura" ? .48f : .3f * m.radius;
                        pos = radial * (baseRadius + drift * .042f * recipe.turbulence) * recipe.spread;
                        pos.y = recipe.generator == "aura" ? u * (.71f + .32f * m.radius)
                            : -.24f + u * (1.13f + m.radius * .5f);
                        brush = Brush.Ember;
                        d *= .48f;
                        h *= 1.93f;
                        break;
                    case "frost":
                        pos = radial * (.58f * recipe.spread * m.radius + drift * .066f);
                        pos.y = .92f - u * 1.29f;
                        break;
                    case "portal":
                        pos = new Vector3(radial.x, radial.z, 0) * (.44f + m.radius * .22f * recipe.spread);
                        pos.z = .26f * m.height;
                        break;
                    case "vortex":
                        pos = radial * (.61f * recipe.spread * (1 - u));
                        pos.y = .18f * m.height + .22f * (1 - u);
                        break;
                    case "impact":
                        pos = (radial + Vector3.up * m.height).normalized * (.21f + .65f * m.radius * recipe.spread);
                        break;
                    default:
                        float elevation = m.height * 1.1f + .19f * drift * recipe.turbulence;
                        pos = (radial * Mathf.Cos(elevation) + Vector3.up * Mathf.Sin(elevation))
                            * (.52f + .39f * m.radius * recipe.spread);
                        break;
                }
                if (brush == Brush.Star)
                {
                    d *= 1.68f;
                    h *= 2.14f;
                }
                Vector3 exit = (radial + Vector3.up * m.height).normalized * (.62f + m.radius);
                pos = size * pos + diameter * scatter * recipe.spread * (exit - Vector3.up * (scatter * .38f));
                float a = glow * glow * (.62f + .17f * drift);
                front.Sprite(brush, pos, d, h, tilt, Tint(.12f, .82f, .28f, a));
            }
        }
    }
}
