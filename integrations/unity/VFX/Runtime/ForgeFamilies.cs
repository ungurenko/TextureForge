using UnityEngine;
using Brush = TextureForge.VFX.ForgeBatch.Brush;

namespace TextureForge.VFX
{
    internal sealed partial class ForgeRenderer
    {
        private void Fire()
        {
            Glow(size * 1.73f, .46f);
            Haze(.23f, .48f, .86f);
            // The broad tongue carries the base. Narrower tongues detach
            // farther from the axis, each with a separate advection phase.
            int count = 4 + detail;
            for (int i = 0; i < count; i++)
            {
                float a = i * 2.4f + spin;
                float sway = Mathf.Sin(flow * 3.65f + a) * recipe.turbulence;
                Vector3 p = i == 0 ? Vector3.zero : .26f * recipe.spread * Radial(a);
                float h = (i == 0 ? 1.63f : 1.08f + .24f * Mathf.Cos(a + flow * 2.6f)) * size;
                p.y = -.48f;
                Vector3 center = size * p + .5f * h * Vector3.up;
                float w = i == 0 ? size * 1.09f : size * (.51f + .1f * Mathf.Sin(a + flow));
                back.Sprite(Brush.Flame, center, w, h, .13f * sway, Tint(.93f, 0, .07f, .89f), seed + i * .38197f);
            }
            Specks();
        }

        private void Frost()
        {
            Glow(size * 1.44f, .34f);
            Haze(.24f, -.22f, .69f);
            Crystals(true);
            // Six-fold growth of ice along the ground.
            Vector3 foot = -.32f * size * Vector3.up;
            for (int i = 0; i < 6; i++)
            {
                Vector3 ray = Radial(i * Tau / 6 + spin * .18f);
                Vector3 branch = Vector3.Cross(ray, Vector3.up);
                Line(foot, foot + .63f * size * ray, size * .046f, Tint(.35f, .24f, .49f, .79f));
                for (int j = -1; j <= 1; j += 2)
                {
                    Vector3 p = foot + .32f * size * ray;
                    Line(p, p + size * (.18f * ray + .12f * j * branch), size * .024f, Tint(.29f, .18f, .51f, .64f));
                }
            }
            Specks();
        }

        private void Lightning()
        {
            Glow(size * 1.3f, .29f);
            Haze(.21f, 0, .42f);
            Vector3 a = size * (Vector3.up * .59f - Radial(spin) * .13f);
            Vector3 b = -a;
            int count = 16 + 2 * detail;
            Bolt(a, b, seed * 9, count, 1);
            // Branches are anchored on an actual moving knot of the main bolt.
            for (int i = 0; i < 3 + detail; i++)
            {
                float phase = Fract(seed + i * .618034f);
                float angle = phase * Tau + spin * .93f;
                int knot = 2 + Mathf.RoundToInt((count - 7) * Fract(i * .317f + seed));
                Vector3 start = BoltPoint(a, b, seed * 9, knot, count);
                Vector3 end = start + size * (.38f * recipe.spread * Radial(angle)
                    - Vector3.up * (.35f + .18f * Mathf.Cos(flow * 3.7f + phase)));
                Bolt(start, end, phase * 7, 7 + detail, .41f);
            }
            front.Sprite(Brush.Flash, b, size * .72f, size * .31f, .01f, Tint(.19f, .53f, .44f, .55f));
            front.Sprite(Brush.Star, a, size * .21f, size * .31f, .18f, Tint(.13f, .64f, .42f, .8f));
            Specks();
        }

        private Vector3 BoltPoint(Vector3 a, Vector3 b, float phase, int i, int count)
        {
            float tick = flow * 8;
            float beat = Mathf.Floor(tick);
            float fade = Mathf.SmoothStep(0, 1, Fract(tick));
            float u = (float)i / count;
            float h = phase * 4 + 17.73f * i;
            Vector3 noise = Vector3.LerpUnclamped(Radial(h + beat * h), Radial(h + (beat + 1) * h), fade);
            float bend = (.019f + .034f * recipe.turbulence) * (b - a).magnitude;
            Vector3 wander = Radial(7 * u + spin + phase) * 1.29f + Radial(17 * u + .56f * spin) * .86f;
            return Vector3.Lerp(a, b, u) + bend * Mathf.Sin(Mathf.PI * u) * (noise + wander);
        }

        private void Bolt(Vector3 a, Vector3 b, float phase, int count, float strength)
        {
            Vector3 axis = b - a;
            for (int i = 0; i <= count; i++)
            {
                float u = (float)i / count;
                float branch = strength < .8f ? 1 - u : 1;
                Vector3 p = BoltPoint(a, b, phase, i, count);
                float w = size * strength * (.059f + .041f * Mathf.Sin(Mathf.PI * u)) * (.56f + .44f * branch);
                front.Knot(Brush.Bolt, p, axis, w, u, Tint(.38f, .22f, .64f, .86f * branch), i == 0);
            }
        }

        private void Vortex()
        {
            float radius = size * .62f;
            back.Disc(Brush.Funnel, Vector3.zero, radius * Vector3.right, radius * Vector3.forward,
                Tint(.72f, .06f, .37f, .94f));
            Haze(.48f, .08f, .59f);
            for (int j = 0; j < 3; j++)
            {
                float start = spin + j * Tau / 3;
                for (int i = 0; i <= steps; i++)
                {
                    float u = (float)i / steps;
                    float a = start + 5.3f * u;
                    Vector3 p = Radial(a) * ((1 - .91f * u) * radius);
                    p.y = size * (.27f - .49f * u + .054f * Mathf.Cos(flow + 2 * a));
                    float taper = Mathf.Sin(Mathf.PI * u);
                    front.Knot(Brush.Ribbon, p, Radial(a + .5f * Mathf.PI), size * (.064f + .112f * taper),
                        u, Tint(.42f, .11f, .66f, taper * .68f), i == 0);
                }
            }
            Specks();
        }

        private void Smoke()
        {
            int count = 8 + detail * 3;
            for (int i = 0; i < count; i++)
            {
                float phase = Fract(seed + i * .618034f);
                float u = Fract(phase + flow * .33f);
                float a = spin + i * 2.38f + .9f * u;
                Vector3 p = Radial(a) * (.13f + .19f * u) * recipe.spread;
                p.y = -.29f + 1.19f * u;
                p.x += recipe.turbulence * u * u * .36f;
                float d = size * (.62f + .69f * u);
                float opacity = Mathf.Sin(Mathf.PI * u) * (.49f + .5f * recipe.mist);
                back.Sprite(Brush.Smoke, size * p, d, d * 1.18f, .41f * Mathf.Cos(a) + .27f * u,
                    Tint(.81f, .11f, .08f, opacity), phase);
            }
            Specks();
        }

        private void Aura()
        {
            Vector3 y = Vector3.up * size;
            for (int i = 0; i < 3; i++)
            {
                float u = Fract(flow * .38f + i / 3f);
                Arc(y * (.24f * u - .036f), Vector3.right, Vector3.forward, size * (.49f + .061f * u),
                    spin, Tau, size * (.032f + i * .009f), Tint(.29f, .26f, .63f, Mathf.Sin(Mathf.PI * u)), true);
            }
            for (int i = 0; i < 12 + detail * 2; i++)
            {
                float a = 2.4f * i + spin;
                Vector3 foot = size * .49f * Radial(a) - .041f * y;
                float h = .47f + .22f * Mathf.Sin(3.92f * a + flow * 2.5f);
                for (int j = 0; j <= 6; j++)
                {
                    float t = j / 6f;
                    Vector3 drift = Radial(a + 1.41f + .73f * t) * (size * .14f * t * t);
                    Vector3 p = foot + h * t * y + drift;
                    float opacity = Mathf.Sin(Mathf.PI * Mathf.Sqrt(t)) * .39f;
                    front.Knot(Brush.Beam, p, Vector3.up, size * (.17f - .11f * t),
                        t, Tint(.6f, .12f, .31f, opacity), j == 0);
                }
            }
            Haze(.38f, .05f, .49f);
            Specks();
        }

        private void Shield()
        {
            Vector3 right = Radial(spin), side = Radial(spin + Mathf.PI / 2);
            Arc(Vector3.zero, right, side, size * .505f, 0, Tau, size * .018f, Tint(.38f, .32f, .46f, .61f), true);
            Arc(Vector3.zero, right, (.5f * side + Vector3.up).normalized, size * .51f, spin,
                4.36f, size * .027f, Tint(.23f, .32f, .56f, .87f));
            Haze(.42f, -.23f, .27f);
            Specks();
        }

        private void Portal()
        {
            back.Disc(Brush.Portal, Vector3.zero, size * .53f * Vector3.right, size * .53f * Vector3.up,
                Tint(.77f, .05f, .32f, 1));
            Arc(Vector3.zero, Vector3.right, Vector3.up, size * .48f, spin, Tau, size * .072f,
                Tint(.21f, .44f, .58f, .93f), true);
            for (int i = 0; i < 7; i++)
            {
                float a = -spin * .74f + i * Tau / 7;
                Arc(Vector3.zero, Vector3.right, Vector3.up, size * .56f, a, .65f,
                    size * .046f, Tint(.26f, .17f, .61f, .88f));
                Vector3 radial = new Vector3(Mathf.Cos(a), Mathf.Sin(a), 0);
                Vector3 tangent = new Vector3(-radial.y, radial.x, 0);
                Line(.51f * size * radial, size * (.61f * radial + .02f * tangent),
                    size * .019f, Tint(.22f, .34f, .46f, .96f));
            }
            Haze(.43f, -.08f, .55f);
            Specks();
        }

        private void Impact()
        {
            Glow(1.37f * size, .31f);
            front.Sprite(Brush.Flash, Vector3.zero, 1.64f * size, .76f * size, -.19f, Tint(.17f, .64f, .36f, .76f));
            for (int i = 0; i < 16 + 4 * detail; i++)
            {
                float u = Fract(seed + i * .414214f);
                float a = seed * Tau + spin * .26f + i * 2.4f;
                Vector3 direction = (Radial(a) + Vector3.up * (1.72f * u - .71f)).normalized;
                float length = (.3f + .48f * Fract(i * .317f) + .064f * pulse) * size * recipe.spread;
                Line(.06f * size * direction, length * direction, size * (.018f + .051f * u),
                    Tint(.34f, .37f, .32f, .71f));
            }
            Arc(Vector3.zero, Vector3.right, Vector3.forward, size * (.53f + pulse * .13f), spin, Tau,
                size * .056f, Tint(.41f, .22f, .48f, .84f), true);
            Haze(.33f, .07f, .63f);
            Specks();
        }

        private void Line(Vector3 start, Vector3 end, float width, Vector4 paint)
        {
            Vector3 axis = end - start;
            Vector4 dim = paint;
            dim.w = 0;
            front.Knot(Brush.Beam, start, axis, width * .74f, 0, dim, true);
            front.Knot(Brush.Beam, start + .14f * axis, axis, width, .14f, paint, false);
            paint.w *= .72f;
            front.Knot(Brush.Beam, Vector3.Lerp(start, end, .56f), axis, width * .59f, .56f, paint, false);
            paint.w = 0;
            front.Knot(Brush.Beam, end, axis, width * .05f, 1, paint, false);
        }
    }
}
