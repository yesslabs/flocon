// « Mon chat » pour Windows : le même chat que sur Mac (mac/chat.swift), avec les mêmes réglages.
// Un chat bleu nuit à écharpe rouge qui vit sur les fenêtres et la barre des tâches. Il est animé pièce par pièce
// (corps, pattes, tête, queue souple) plutôt qu'image par image : chaque mouvement se fond dans le suivant.
// Il compte en points (pixels / échelle de l'écran), y vers le haut depuis le bas de l'écran, comme sur Mac.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Runtime.InteropServices;

struct Pt { public float x, y; public Pt(float x, float y) { this.x = x; this.y = y; } }

/// Un rebord où le chat peut marcher : le dessus d'une fenêtre, ou le sol (clé zéro).
/// Ce n'est pas celui de la neige, qui en retire des morceaux pour ses flocons.
sealed class Walk {
    public IntPtr k;
    public float x0, x1, y;
    public List<Seg> visible;
    public Ledge snow;
    public bool Covers(float x, float m) { return On(x - m) && On(x + m); }
    bool On(float x) { foreach (var s in visible) if (x >= s.a && x <= s.b) return true; return false; }
}

sealed class Cat : IDisposable {
    enum Mode { Air, Stand, Sit, Groom, Sleep, Crouch, Held, Pet, Stretch }
    public const float Gravity = 1900, Size = 1.35f;   // pesanteur de ses sauts, échelle du dessin
    const float PI = (float)Math.PI;

    static float Sin(double a) { return (float)Math.Sin(a); }
    static float Cos(double a) { return (float)Math.Cos(a); }
    static float Exp(double a) { return (float)Math.Exp(a); }
    static float Atan2(double y, double x) { return (float)Math.Atan2(y, x); }
    static float Hyp(float a, float b) { return (float)Math.Sqrt(a * a + b * b); }
    static float Clamp(float v, float lo, float hi) { return Math.Max(lo, Math.Min(hi, v)); }

    /// Vitesse de départ d'un saut parabolique de a à b, qui culmine « lift » au-dessus du plus haut des deux points.
    public static Pt Leap(Pt a, Pt b, float lift, float g) {
        float apex = Math.Max(a.y, b.y) + Math.Max(lift, 1);
        float vy = (float)Math.Sqrt(2 * g * (apex - a.y));
        float t = vy / g + (float)Math.Sqrt(2 * (apex - b.y) / g);
        return new Pt((b.x - a.x) / t, vy);
    }

    // Posture du chat, dans son repère (tourné vers la droite, origine entre les pattes) : une valeur par articulation
    const int BodyX = 0, BodyY = 1, BodyRot = 2, BodySX = 3, BodySY = 4, HeadX = 5, HeadY = 6, HeadRot = 7, RearRot = 8, FrontRot = 9,
        RearFold = 10, FrontFold = 11, Paw = 12, Ears = 13, Lids = 14, Mouth = 15, Pupil = 16, Haunch = 17;
    static float[] Rest() { return new float[] { 0, 17, 0, 1, 1, 19, 28, 0, 0, 0, 1, 1, 0, 0, 0, 0, 1, 0 }; }

    // Formes de la queue : angle de chaque segment (0 = vers l'avant, π/2 = vers le haut, π = vers l'arrière)
    static readonly float[]
        Proud = { 2.25f, 2, 1.75f, 1.55f, 1.4f, 1.25f, 1.05f, 0.85f },        // dressée en point d'interrogation
        Relaxed = { 2.7f, 2.5f, 2.25f, 2.05f, 1.9f, 1.75f, 1.6f, 1.45f },
        OnGround = { 3.25f, 3.2f, 3.12f, 3, 2.8f, 2.4f, 1.95f, 1.6f },        // posée au sol derrière lui, le bout relevé
        Asleep = { 3.3f, 3.22f, 3.15f, 3.1f, 3, 2.85f, 2.65f, 2.45f },        // couchée, le bout à peine levé
        Flat = { 3.05f, 3.1f, 3.1f, 3.05f, 3, 2.9f, 2.75f, 2.6f },            // tendue derrière
        Hang = { -PI / 2, -PI / 2, -PI / 2, -PI / 2, -PI / 2, -PI / 2, -PI / 2, -PI / 2 };

    readonly Scene scene;
    readonly Random rnd = new Random();
    float Rand(float a, float b) { return a + (float)rnd.NextDouble() * (b - a); }

    Mode mode = Mode.Air;
    float modeT, t, leaving = -1;                 // leaving : temps écoulé depuis son départ
    public Pt pos;
    Pt vel;
    bool on; IntPtr onKey; float onDx;            // posé sur ce rebord, à onDx de son bout gauche
    public string Support { get { return !on ? "-" : onKey == IntPtr.Zero ? "sol" : "fenetre"; } }
    public string Mood { get { return mode.ToString(); } }
    public IntPtr? SupportKey { get { return on ? onKey : (IntPtr?)null; } }
    public bool Gone { get { return leaving > 0.25f; } }
    Walk seat;                                    // son rebord à l'image précédente
    float covered, sink;                          // temps passé recouvert par une fenêtre ; pattes enfoncées dans la neige
    float vx, speed = 80, dir = 1, facing = 1, phase;
    float? targetX;
    float[] pose = Rest(), q = Rest();            // posture, puis posture affichée (respiration, pas, chocs)
    readonly float[] sw = new float[4];           // balancement de chaque patte
    float squash, stretch, spin, look, shadowA;
    Pt? jumpTo; float jumpLift = 40, crouchFor = 0.3f; bool pounce;
    Pt lastMouse, gaze; float still = 99, mouseSpeed;
    float cool, nextIdea = 2;                     // repos entre deux sauts vers le curseur ; prochaine envie quand il est seul
    float blink = 3, earTwitch = 4, scared, stroke;
    int pets;
    Pt hand, grabStart; float handVel; bool pressing;
    readonly List<Trail> trail = new List<Trail>();
    float swing, swingVel, zzz, heartT;
    readonly float[] tailRest = (float[])Relaxed.Clone();
    readonly Pt[] tailPts = new Pt[9], scarfPts = new Pt[4];
    bool chained;

    /// Petits signes au-dessus de sa tête : bulle « Rrrrr », cœurs, « z » du sommeil.
    struct Sign { public int kind; public float x, y, age, drift; }
    const int Purr = 0, Heart = 1, Snore = 2;
    readonly List<Sign> signs = new List<Sign>();

    public Cat(Scene scene) { this.scene = scene; }

    /// Le chat tombe du haut de l'écran et se pose sur ce qu'il trouve.
    public void Appear() {
        pos = new Pt(scene.CatW * Rand(0.3f, 0.7f), scene.CatH + 40);
        vel = new Pt(0, -150);
        dir = facing = rnd.Next(2) == 0 ? 1 : -1;
    }
    /// Lâche le chat à cet endroit, immobile et sans envie de jouer (tests).
    public void Start(Pt p) { pos = p; still = 99; Fall(new Pt()); }
    public void Vanish() { if (leaving < 0) { leaving = 0; pressing = false; scene.CatPuff(new Pt(pos.x, pos.y + 18), 12); } }
    public void Return() { leaving = -1; }

    public bool Hit(Pt p) {
        if (leaving >= 0) return false;
        if (mode == Mode.Held) return true;
        return Math.Abs(p.x - pos.x - 6 * facing * Size) < 33 * Size && p.y > pos.y - 3 && p.y < pos.y + (q[HeadY] + 22) * Size;
    }

    // MARK: Main

    public void Grab(Pt p) {
        pressing = true; grabStart = hand = p; handVel = 0;
        trail.Clear(); trail.Add(new Trail { t = t, x = p.x, y = p.y });
    }
    public void Drag(Pt p) {
        hand = p;
        if (mode != Mode.Held && Hyp(p.x - grabStart.x, p.y - grabStart.y) > 5) {   // il a bougé : on soulève le chat
            on = false; sink = swing = swingVel = 0;
            Set(Mode.Held);
        }
    }
    public void Drop() {
        pressing = false;
        if (mode != Mode.Held) {   // simple clic : il se réveille, ou ronronne
            if (mode == Mode.Sleep) Set(Mode.Stretch); else if (mode != Mode.Air) Set(Mode.Pet);
            return;
        }
        // lancé, il ne garde qu'une partie de l'élan de la main : il part beaucoup moins loin qu'une boule
        float span = Math.Max((float)(t - trail[0].t), 0.04f);
        vel = new Pt((hand.x - trail[0].x) / span * 0.4f, (hand.y - trail[0].y) / span * 0.4f);
        float sp = Hyp(vel.x, vel.y);
        if (sp > 900) vel = new Pt(vel.x * 900 / sp, vel.y * 900 / sp);
        Set(Mode.Air);
    }

    // MARK: Boucle

    public void Step(float dt, Pt mouse) {
        t += dt; modeT += dt;
        if (leaving >= 0) leaving += dt;
        cool = Math.Max(0, cool - dt);
        scared = Math.Max(0, scared - dt);
        float moved = Hyp(mouse.x - lastMouse.x, mouse.y - lastMouse.y);
        still = moved > 0.5f ? 0 : still + dt;
        mouseSpeed += (moved / dt - mouseSpeed) * Math.Min(1, dt * 10);
        lastMouse = mouse;
        bool grounded = mode != Mode.Held && mode != Mode.Air;
        // passer le curseur sur lui, c'est le caresser
        if (grounded && !pressing && moved > 1 && Hit(mouse)) stroke += moved; else stroke = Math.Max(0, stroke - dt * 120);
        if (stroke > 260 && grounded && mode != Mode.Pet && mode != Mode.Sleep) { stroke = 0; Set(Mode.Pet); }

        if (mode == Mode.Held) StepHeld(dt);
        else if (mode == Mode.Air) StepAir(dt);
        else if (Follow(dt)) {
            Think(dt, mouse);
            if (mode == Mode.Stand) Stroll(dt); else vx *= Exp(-dt * 8);
        }
        Animate(dt, mouse);
    }

    void Set(Mode m) {
        if (m == mode) return;
        mode = m; modeT = 0;
        if (m == Mode.Pet) { heartT = 0; if (++pets % 3 == 0) Say(Purr, 0, 32 * Size, 0); }
    }

    /// Pose le chat sur son rebord ; faux s'il vient de le quitter.
    bool Follow(float dt) {
        var s = on ? scene.CatWalk(onKey) : null;
        if (s == null) { Fall(new Pt(vx, 0)); return false; }
        if (seat != null) {
            float dx = s.x0 - seat.x0, dy = s.y - seat.y, max = Math.Max(150, 6000 * dt);
            bool resized = Math.Abs(dx - (s.x1 - seat.x1)) > 0.5f;
            if (Math.Abs(dy) > max || (!resized && Math.Abs(dx) > max)) { Fall(new Pt()); return false; }   // la fenêtre a sauté ailleurs : elle ne l'emporte pas
            if (resized) onDx -= dx;   // redimensionnée : il reste en place à l'écran
        }
        seat = s;
        Pt v;
        if (scene.CatShaken(s, out v)) {   // fenêtre secouée : il saute en catastrophe
            scared = 1.2f;
            Fall(new Pt(v.x * 0.6f, Math.Max(v.y, 0) * 0.6f + 420));
            return false;
        }
        float x = s.x0 + onDx;
        if (!s.Covers(x, 6)) {
            var over = scene.CatCover(pos.x, pos.y - sink);
            if (over != null && Math.Abs(over.y - (pos.y - sink)) <= 4) {   // ouverte à la même hauteur : il passe dessus sans bouger
                onKey = over.k; onDx = pos.x - over.x0; seat = over; covered = 0;
                return false;
            }
            if (x > s.x0 + 6 && x < s.x1 - 6 && covered < 0.25f) { covered += dt; vx = 0; return false; }   // il laisse la fenêtre finir de s'ouvrir
            covered = 0;
            // une fenêtre s'est ouverte par-dessus lui : il saute sur elle plutôt que de tomber à travers
            if (over != null && over.y - pos.y < 520) Jump(new Pt(pos.x, over.y), 20);
            else Fall(new Pt(vx, 0));
            return false;
        }
        covered = 0;
        sink += (Math.Min(scene.CatSnow(s, x), 14) * 0.6f - sink) * Math.Min(1, dt * 6);
        pos = new Pt(x, s.y + sink);
        return true;
    }

    void Fall(Pt v) { on = false; sink = 0; vel = v; Set(Mode.Air); }
    void Jump(Pt to, float lift) {
        vel = Leap(new Pt(pos.x, pos.y - sink), to, lift, Gravity);
        on = false; sink = 0; stretch = 1;
        Set(Mode.Air);
    }

    void StepAir(float dt) {
        vel.y -= Gravity * dt;
        float nx = pos.x + vel.x * dt, ny = pos.y + vel.y * dt, W = scene.CatW;
        if (nx < 16) { nx = 16; vel.x = Math.Abs(vel.x) * 0.4f; } else if (nx > W - 16) { nx = W - 16; vel.x = -Math.Abs(vel.x) * 0.4f; }
        if (Math.Abs(vel.x) > 30) dir = vel.x > 0 ? 1 : -1;
        if (vel.y <= 0) {
            var hit = scene.CatLanding(nx, pos.y, ny);
            if (hit == null && ny < 0) hit = scene.CatWalk(IntPtr.Zero);   // filet de sécurité sous l'écran
            if (hit != null) { Land(hit, nx); return; }
        }
        pos = new Pt(nx, ny);
    }

    void Land(Walk s, float x) {
        float impact = -vel.y;
        on = true; onKey = s.k; onDx = x - s.x0; seat = s; covered = 0;
        pos = new Pt(x, s.y);
        squash = Math.Min(1, impact / 1400);
        if (impact > 700) scene.CatPuff(pos, Math.Min(14, impact / 90));
        vx = vel.x * 0.3f;   // il glisse un peu sur son élan
        vel = new Pt(); targetX = null;
        Set(Mode.Stand);
        scene.CatPrint(s, x - 8 * Size); scene.CatPrint(s, x + 8 * Size);
    }

    void StepHeld(float dt) {
        float prev = trail.Count > 0 ? trail[trail.Count - 1].x : hand.x;
        trail.Add(new Trail { t = t, x = hand.x, y = hand.y });
        while (trail.Count > 1 && trail[0].t < t - 0.1) trail.RemoveAt(0);
        handVel += ((hand.x - prev) / dt - handVel) * Math.Min(1, dt * 12);
        // il pend par la peau du cou et se balance quand la main bouge
        swingVel += ((Clamp(-handVel * 0.0008f, -0.9f, 0.9f) - swing) * 90 - swingVel * 5) * dt;
        swing += swingVel * dt;
        spin = 1.3f * dir + swing;
        float nx = 16 * facing * Size, ny = 25 * Size;   // la nuque, dans le repère du chat
        pos = new Pt(hand.x - (nx * Cos(spin) - ny * Sin(spin)), hand.y - (nx * Sin(spin) + ny * Cos(spin)));
    }

    // MARK: Envies

    void Think(float dt, Pt m) {
        // le chasse-neige arrive : il bondit par-dessus
        float px;
        if (onKey == IntPtr.Zero && mode != Mode.Crouch && scene.CatPlough(out px) && px > pos.x - 20 && px - pos.x < 200) {
            scared = 1.5f;
            Prepare(new Pt(Math.Min(px + 110, scene.CatW - 20), pos.y - sink), 0.06f, 110, false);
            return;
        }
        bool near = Math.Abs(m.x - pos.x) < 650 && Math.Abs(m.y - pos.y) < 450, playful = near && still < 3 && !pressing;
        switch (mode) {
            case Mode.Stand: if (playful) Play(m); else Alone(dt); break;
            case Mode.Sit:
                if (playful && (mouseSpeed > 300 || modeT > 1.5f)) Set(Mode.Stand);
                else if (!playful && still > 60 && modeT > 6) Set(Mode.Sleep);
                else if (!playful && modeT > 5 && rnd.Next(400) == 0) Set(Mode.Groom);
                break;
            case Mode.Groom: if (modeT > 2.6f || (playful && mouseSpeed > 200)) Set(Mode.Sit); break;
            case Mode.Sleep:
                if ((zzz -= dt) <= 0) { zzz = 1.4f; Say(Snore, 8 * dir, 10, 14 * dir); }
                if (still < 0.1f && mouseSpeed > 150 && Math.Abs(m.x - pos.x) < 260 && Math.Abs(m.y - pos.y) < 200) Set(Mode.Stretch);
                break;
            case Mode.Stretch: if (modeT > 1.8f) Set(Mode.Stand); break;
            case Mode.Pet: if (modeT > 2.4f) Set(Mode.Stand); break;
            case Mode.Crouch:
                if (modeT <= crouchFor) break;
                if (jumpTo == null) { Set(Mode.Stand); break; }
                Jump(jumpTo.Value, jumpLift); jumpTo = null;
                break;
        }
    }

    /// Le curseur bouge près de lui : il le suit, le guette, bondit dessus ou saute sur la fenêtre où il se trouve.
    void Play(Pt m) {
        float dx = m.x - pos.x, dy = m.y - pos.y;
        if (still > 0.6f && cool == 0) {
            var spot = scene.CatPerch(m.x, m.y + 12, m.y - 120);
            if (spot != null && spot.k != onKey && Hyp(dx, spot.y - pos.y) < 650 && spot.y - pos.y < 360) {
                cool = 1.5f;
                Prepare(new Pt(m.x, spot.y), 0.35f, 35, false);
                return;
            }
        }
        if (Math.Abs(dx) < 70 && dy > -20 && dy < 110 && still > 0.25f && still < 2.5f && cool == 0) {
            cool = 3;
            Prepare(new Pt(m.x, Math.Max(m.y - 6, pos.y)), 0.75f, 22, true);
            return;
        }
        const float gap = 34;
        if (Math.Abs(dx) > gap) {
            targetX = m.x - (dx > 0 ? gap : -gap);
            speed = Math.Abs(dx) < 300 && dy > -120 && dy < 220 ? (Math.Abs(dx) > 140 ? 210 : 110) : 75;
        } else targetX = null;
    }

    /// Personne ne joue avec lui : il se promène, s'assoit, fait sa toilette, explore ou pousse une boule de neige.
    void Alone(float dt) {
        nextIdea -= dt;
        if (still > 40) { targetX = null; Set(Mode.Sit); return; }
        if (nextIdea > 0 || targetX != null) return;
        nextIdea = Rand(3, 8);
        int roll = rnd.Next(10);
        float bx;
        if (roll < 3 && scene.CatBall(pos, out bx)) { targetX = bx; speed = 120; }
        else if (roll < 6) {
            foreach (var g in seat.visible) {
                if (pos.x < g.a - 1 || pos.x > g.b + 1 || g.b - g.a <= 60) continue;
                float lo = Math.Max(g.a + 20, pos.x - 300), hi = Math.Min(g.b - 20, pos.x + 300);
                if (hi > lo) { targetX = Rand(lo, hi); speed = 60; }
                break;
            }
        }
        else if (roll < 8) Set(roll == 6 ? Mode.Sit : Mode.Groom);
        else if (roll == 8) Set(Mode.Stretch);
        else { var spot = scene.CatExplore(pos, onKey, rnd); if (spot != null) Prepare(spot.Value, 0.4f, 40, false); }
    }

    void Stroll(float dt) {
        float want = 0;
        if (targetX != null) {
            float d = targetX.Value - pos.x;
            if (Math.Abs(d) < 4) targetX = null; else want = Math.Sign(d) * Math.Min(speed, Math.Abs(d) * 3);
        }
        vx += (want - vx) * Math.Min(1, dt * (Math.Abs(want) > Math.Abs(vx) ? 4 : 7));   // il accélère en douceur et freine plus vite
        if (Math.Abs(vx) > 5) dir = vx > 0 ? 1 : -1;
        if (Math.Abs(vx) <= 0.5f) return;
        float step = vx * dt, front = dir * 12 * Size;
        if (!seat.Covers(pos.x + step + front, 6)) {   // bout du rebord : il s'arrête, et saute si ce qu'il veut est plus loin
            vx = 0;
            Pt? hop = targetX != null && (targetX.Value - pos.x) * dir > 20 ? scene.CatHop(pos.x + front, dir, pos.y - sink) : null;
            if (hop != null) Prepare(hop.Value, 0.22f, 40, false); else targetX = null;
            return;
        }
        int before = (int)(phase / PI);
        onDx += step; pos.x += step;
        phase += Math.Abs(vx) * dt / (Math.Abs(vx) > 130 ? 30 : 24) * 2 * PI;
        int after = (int)(phase / PI);
        if (after != before) scene.CatPrint(seat, pos.x + dir * (after % 2 == 0 ? 11 : -12) * Size);   // une patte se pose : elle marque la neige
        if (Math.Abs(vx) > 30) scene.CatBat(new Pt(pos.x + dir * 24 * Size, pos.y - sink), vx * 2.2f);
    }

    void Prepare(Pt to, float crouch, float lift, bool pounce) {
        jumpTo = to; jumpLift = lift; crouchFor = crouch; this.pounce = pounce;
        if (Math.Abs(to.x - pos.x) > 2) dir = to.x > pos.x ? 1 : -1;
        targetX = null; vx = 0;
        Set(Mode.Crouch);
    }

    // MARK: Animation

    static Pt Turn(float x, float y, float a) { return new Pt(x * Cos(a) - y * Sin(a), x * Sin(a) + y * Cos(a)); }
    /// Du repère du chat à l'écran.
    Pt Out(float x, float y) { var p = Turn(x * Wide * Size, y * Size, spin); return new Pt(pos.x + p.x, pos.y + p.y); }
    Pt OutHead(float x, float y) { var p = Turn(x, y, q[HeadRot]); return Out(q[HeadX] + p.x, q[HeadY] + p.y); }
    float Wide { get { return Math.Abs(facing) < 0.06f ? (facing < 0 ? -0.06f : 0.06f) : facing; } }

    void Animate(float dt, Pt m) {
        facing += (dir - facing) * Math.Min(1, dt * 11);
        float k = 1 - Exp(-dt * 11), sway = 0.18f, swayRate = 2, stiff = 16;
        var p = Rest();
        var rest = Relaxed;
        float s0 = 4.4f, s1 = 4.5f, s2 = 4.6f;   // bout d'écharpe
        float gait = mode == Mode.Stand ? Math.Min(1, Math.Abs(vx) / 50) : 0;
        bool running = Math.Abs(vx) > 130;
        switch (mode) {
            case Mode.Stand:
                if (running) { p[BodyY] = 15.5f; p[HeadX] = 22; p[HeadY] = 25; rest = Flat; s0 = 3.4f; s1 = 3.3f; s2 = 3.2f; }
                else if (gait > 0.3f) { rest = Proud; sway = 0.12f; }
                break;
            case Mode.Sit: case Mode.Groom:
                p[BodyX] = -5; p[BodyY] = 14; p[BodyRot] = 0.6f; p[HeadX] = 12; p[HeadY] = 38;
                p[RearFold] = 0.2f; p[Haunch] = 1; p[FrontRot] = -0.05f;
                rest = OnGround; sway = 0.1f;
                if (mode == Mode.Groom) { p[Paw] = 1; p[HeadX] = 13; p[HeadY] = 35; p[HeadRot] = -0.35f + Sin(t * 9) * 0.12f; p[Lids] = 0.7f; p[Mouth] = 0.3f; }
                break;
            case Mode.Sleep:
                p[BodyY] = 10; p[BodySY] = 0.82f; p[BodySX] = 1.08f; p[HeadX] = 20; p[HeadY] = 15; p[HeadRot] = -0.18f;
                p[RearFold] = p[FrontFold] = 0.25f; p[Lids] = 1; p[Ears] = 0.15f;
                rest = Asleep; sway = 0.05f; swayRate = 0.8f;
                break;
            case Mode.Crouch:
                p[BodyX] = -2; p[BodyY] = 11.5f; p[BodyRot] = -0.08f; p[HeadX] = 21; p[HeadY] = 21;
                p[RearFold] = 0.72f; p[FrontFold] = 0.78f; p[FrontRot] = 0.25f; p[Pupil] = 1.9f;
                rest = Flat; sway = pounce ? 0.5f : 0.15f; swayRate = 9;
                break;
            case Mode.Air:
                bool up = vel.y > 0;
                p[BodyRot] = Clamp(Atan2(vel.y, Math.Abs(vel.x) + 60) * 0.45f, -0.5f, 0.5f);
                p[FrontRot] = up ? 0.95f : 0.5f; p[RearRot] = up ? -0.85f : 0.25f; p[HeadX] = 21; p[Ears] = 0.15f; p[Pupil] = 1.5f;
                rest = Flat; stiff = 7; sway = 0.06f; s0 = 3.3f; s1 = 3.2f; s2 = 3.1f;
                break;
            case Mode.Held:
                p[BodySX] = 1.08f; p[BodySY] = 0.9f; p[HeadRot] = -1;
                p[RearRot] = p[FrontRot] = -1.3f + swing * 0.4f; p[Ears] = 0.45f; p[Pupil] = 1.7f; p[Mouth] = modeT < 0.6f ? 1 : 0;
                rest = Hang; stiff = 6; sway = 0.08f; s0 = s1 = s2 = -PI / 2;
                break;
            case Mode.Pet:
                p[HeadRot] = 0.22f; p[Lids] = 1; p[Ears] = -0.1f; rest = Proud; sway = 0.08f; swayRate = 14;
                break;
            case Mode.Stretch:
                if (modeT < 0.9f) { p[BodyRot] = -0.28f; p[BodyY] = 12.5f; p[HeadX] = 23; p[HeadY] = 17; p[FrontRot] = 0.95f; p[RearRot] = -0.25f; rest = Proud; }
                else { p[HeadRot] = 0.4f; p[Mouth] = 1; p[Lids] = 0.8f; }
                break;
        }
        if (scared > 0) p[Ears] = 0.6f;
        for (int i = 0; i < pose.Length; i++) { pose[i] += (p[i] - pose[i]) * k; q[i] = pose[i]; }

        if (gait > 0) {   // marche : petit roulis ; course : le dos ondule
            q[BodyY] += (running ? Math.Abs(Cos(phase)) * 2.5f - 1 : Sin(2 * phase) * 0.9f) * gait;
            if (running) { q[BodyRot] += Sin(phase) * 0.07f; q[BodySX] += Sin(phase) * 0.05f; }
            q[HeadY] += Sin(2 * phase + 0.8) * 0.8f * gait;
        }
        q[BodySY] += mode == Mode.Sleep ? Sin(t * 1.6) * 0.035f : Sin(t * 2.6) * 0.012f;   // il respire
        squash *= Exp(-dt * 9); stretch *= Exp(-dt * 7);
        q[BodySY] *= 1 - 0.22f * squash + 0.12f * stretch;
        q[BodySX] *= 1 + 0.16f * squash - 0.06f * stretch;
        q[BodyY] -= 5 * squash; q[HeadY] -= 6 * squash;
        if (mode == Mode.Crouch && pounce) { q[BodyX] += Sin(t * 24) * 1.3f; q[BodyRot] += Sin(t * 24) * 0.03f; }   // il remue le derrière
        if (mode == Mode.Pet) q[BodyX] += Sin(t * 70) * 0.35f;   // il ronronne
        if (mode != Mode.Held) spin *= Exp(-dt * 9);   // il retombe toujours sur ses pattes

        // regard : le curseur s'il est près, sinon droit devant
        bool near = Math.Abs(m.x - pos.x) < 650 && Math.Abs(m.y - pos.y) < 450 && still < 6;
        var hw = Out(q[HeadX], q[HeadY]);
        float gx = near ? (m.x - hw.x) * dir : 120, gy = near ? m.y - hw.y : -5;
        bool calm = mode == Mode.Sleep || mode == Mode.Pet || mode == Mode.Groom;
        look += ((calm ? 0 : Clamp(Atan2(gy, Math.Max(Math.Abs(gx), 30)) * 0.55f, -0.45f, 0.55f)) - look) * k;
        q[HeadRot] += look;
        if (near && gx < -60 && ((mode == Mode.Stand && targetX == null && Math.Abs(vx) < 8) || mode == Mode.Sit)) dir = -dir;   // il se retourne
        float len = Math.Max(1, Hyp(gx, gy));
        gaze = new Pt(gx / len, gy / len);
        if ((blink -= dt) < 0) blink = Rand(2.5f, 6);
        if ((earTwitch -= dt) < -0.25f) earTwitch = Rand(3, 9);

        float amp = (running ? 0.75f : 0.5f) * gait;   // pattes : en diagonale au pas, par paires à la course
        sw[0] = amp * Sin(phase + (running ? 0 : PI)); sw[1] = amp * Sin(phase + (running ? 2.4 : 0));
        sw[2] = amp * Sin(phase + (running ? 0.5 : 0)); sw[3] = amp * Sin(phase + (running ? 2.9 : PI));
        shadowA += ((on ? 1 : 0) - shadowA) * Math.Min(1, dt * 10);

        // queue et bout d'écharpe : des chaînes souples qui suivent avec un temps de retard
        for (int i = 0; i < tailRest.Length; i++) { float d = rest[i] - tailRest[i]; tailRest[i] += Atan2(Sin(d), Cos(d)) * Math.Min(1, dt * 5); }
        float floor = on ? pos.y + 2.5f * Size : float.MinValue;
        var b = Turn(-19.5f * q[BodySX], 3 * q[BodySY], q[BodyRot]);
        Chain(tailPts, Out(q[BodyX] + b.x, q[BodyY] + b.y), tailRest, 5.6f * Size, sway, swayRate, stiff, floor, dt);
        Chain(scarfPts, OutHead(-8, -9.5f), new[] { s0, s1, s2 }, 4.4f * Size, 0.12f, 3, 9, floor, dt);
        chained = true;

        if (mode == Mode.Pet || (mode == Mode.Sleep && stroke > 80))
            if ((heartT -= dt) <= 0) { heartT = 0.32f; Say(Heart, Rand(-6, 6), 14, Rand(-10, 10)); }
        for (int i = signs.Count - 1; i >= 0; i--) {
            var s = signs[i];
            if ((s.age += dt) > Life[s.kind]) signs.RemoveAt(i); else signs[i] = s;
        }
    }
    static readonly float[] Life = { 1.58f, 1.1f, 2 };

    void Chain(Pt[] pts, Pt root, float[] rest, float seg, float sway, float rate, float stiff, float floor, float dt) {
        if (!chained) for (int i = 0; i < pts.Length; i++) pts[i] = root;
        pts[0] = root;
        float k = 1 - Exp(-stiff * dt);
        for (int i = 1; i < pts.Length; i++) {
            Pt a = pts[i - 1], p = pts[i];
            float angle = rest[i - 1] + sway * Sin(t * rate - i * 0.6) * i / rest.Length;
            float dx = p.x + (a.x + Cos(angle) * facing * seg - p.x) * k - a.x, dy = p.y + (a.y + Sin(angle) * seg - p.y) * k - a.y;
            float d = Math.Max(Hyp(dx, dy), 0.001f);
            pts[i] = new Pt(a.x + dx / d * seg, Math.Max(floor, a.y + dy / d * seg));
        }
    }

    void Say(int kind, float dx, float dy, float drift) {
        var h = Out(q[HeadX], q[HeadY]);
        signs.Add(new Sign { kind = kind, x = h.x + dx, y = h.y + dy, drift = drift });
    }

    // MARK: Dessin

    static Color Rgb(double r, double g, double b) { return Color.FromArgb((int)(r * 255), (int)(g * 255), (int)(b * 255)); }
    static readonly Color Fur = Rgb(0.27, 0.29, 0.44), FurFar = Rgb(0.19, 0.2, 0.32), Ink = Rgb(0.09, 0.1, 0.17), Cream = Rgb(0.98, 0.94, 0.86),
        CreamFar = Rgb(0.8, 0.77, 0.74), Blush = Rgb(0.97, 0.6, 0.66), Amber = Rgb(1, 0.78, 0.26), Wool = Rgb(0.91, 0.26, 0.28), Tongue = Rgb(0.55, 0.16, 0.24);

    // Une petite image autour du chat, redessinée à chaque pas puis recopiée dans le calque
    const float Side = 140, Above = 165, Below = 120;
    public uint[] px; public int pw, ph, left, top;
    GCHandle pin; Bitmap bmp; Graphics g; Font purr, snore;
    float S;

    static Color Fade(Color c, float a) { return Color.FromArgb((int)(Clamp(a, 0, 1) * c.A), c); }
    void Fill(GraphicsPath p, Color fill, float ink = 1.2f, float a = 1) {
        using (p) {
            using (var b = new SolidBrush(Fade(fill, a))) g.FillPath(b, p);
            if (ink > 0) using (var pen = new Pen(Fade(Ink, a), ink) { LineJoin = LineJoin.Round }) g.DrawPath(pen, p);
        }
    }
    static GraphicsPath Oval(float x, float y, float w, float h) { var p = new GraphicsPath(); p.AddEllipse(x - w / 2, y - h / 2, w, h); return p; }
    static GraphicsPath Poly(params float[] v) {
        var pts = new PointF[v.Length / 2];
        for (int i = 0; i < pts.Length; i++) pts[i] = new PointF(v[2 * i], v[2 * i + 1]);
        var p = new GraphicsPath(); p.AddPolygon(pts); return p;
    }
    static GraphicsPath Pill(float x, float y, float w, float h) {
        var p = new GraphicsPath(); float d = Math.Min(w, h);
        p.AddArc(x, y, d, d, 180, 90); p.AddArc(x + w - d, y, d, d, 270, 90);
        p.AddArc(x + w - d, y + h - d, d, d, 0, 90); p.AddArc(x, y + h - d, d, d, 90, 90);
        p.CloseFigure(); return p;
    }
    static GraphicsPath HeartShape(float s) {
        var p = new GraphicsPath();
        p.AddBezier(0, -s, -s * 0.6f, -s * 0.5f, -s, -s * 0.1f, -s, s * 0.3f);
        p.AddArc(-s, -s * 0.2f, s, s, 180, -180); p.AddArc(0, -s * 0.2f, s, s, 180, -180);
        p.AddBezier(s, s * 0.3f, s, -s * 0.1f, s * 0.6f, -s * 0.5f, 0, -s);
        p.CloseFigure(); return p;
    }
    /// Courbe lisse passant par le milieu de chaque segment, à partir du point « from ».
    void Line(Pt[] pts, int from, Color c, float width) {
        using (var p = new GraphicsPath()) using (var pen = new Pen(c, width) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round }) {
            Pt a = pts[from];
            for (int i = from + 1; i < pts.Length - 1; i++) {
                Pt c1 = pts[i], e = new Pt((c1.x + pts[i + 1].x) / 2, (c1.y + pts[i + 1].y) / 2);
                p.AddBezier(a.x, a.y, a.x + (c1.x - a.x) * 2 / 3, a.y + (c1.y - a.y) * 2 / 3, e.x + (c1.x - e.x) * 2 / 3, e.y + (c1.y - e.y) * 2 / 3, e.x, e.y);
                a = e;
            }
            var z = pts[pts.Length - 1];
            p.AddLine(a.x, a.y, z.x, z.y);
            g.DrawPath(pen, p);
        }
    }
    GraphicsState Enter(float x, float y, float rot, float sx = 1, float sy = 1) {
        var was = g.Save();
        g.TranslateTransform(x, y); g.RotateTransform(rot * 180 / PI); g.ScaleTransform(sx, sy);
        return was;
    }

    /// Dessine le chat dans px (pw × ph pixels), à recopier en (left, top). « s » : échelle de l'écran ; « H » : sa hauteur en pixels.
    public void Render(float s, int H) {
        if (g == null || S != s) {
            Dispose();
            S = s; pw = (int)(2 * Side * s); ph = (int)((Above + Below) * s);
            px = new uint[pw * ph];
            pin = GCHandle.Alloc(px, GCHandleType.Pinned);
            bmp = new Bitmap(pw, ph, pw * 4, PixelFormat.Format32bppPArgb, pin.AddrOfPinnedObject());
            g = Graphics.FromImage(bmp);
            g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality; g.TextRenderingHint = TextRenderingHint.AntiAlias;
            purr = new Font("Segoe UI", 11 * s, FontStyle.Bold, GraphicsUnit.Pixel);
            snore = new Font("Segoe UI", 10, FontStyle.Bold, GraphicsUnit.Pixel);
        }
        left = (int)Math.Floor((pos.x - Side) * s); top = (int)Math.Floor(H - (pos.y + Above) * s);
        g.ResetTransform();
        g.Clear(Color.Transparent);
        using (var view = new Matrix(s, 0, 0, -s, -left, H - top)) g.Transform = view;   // y vers le haut, comme sur Mac

        var world = Enter(pos.x, pos.y, spin, Wide * Size, Size);
        Fill(Oval(0, 0.5f, 38, 6), Color.FromArgb(41, 0, 0, 0), 0, shadowA);
        g.Restore(world);
        Line(tailPts, 0, Ink, 9 * Size); Line(tailPts, 0, Fur, 6.6f * Size); Line(tailPts, tailPts.Length - 3, Cream, 6.4f * Size);

        world = Enter(pos.x, pos.y, spin, Wide * Size, Size);
        Leg(0, -10, 13); Leg(1, 14, 13);
        var part = Enter(q[BodyX], q[BodyY], q[BodyRot], q[BodySX], q[BodySY]);
        Fill(Oval(0, 0, 42, 23), Fur); Fill(Oval(7, -5.5f, 17, 8.5f), Cream, 0);
        g.Restore(part);
        if (q[Haunch] > 0.01f) {   // assis, les pattes arrière se replient sous lui : une cuisse ronde et le pied à plat devant
            part = Enter(-12, 1, 0, 1, 0.6f + 0.4f * q[Haunch]);
            Fill(Oval(0, 8.5f, 23, 17), Fur, 1.2f, q[Haunch]); Fill(Pill(3, -0.6f, 15, 5), Cream, 1, q[Haunch]);
            g.Restore(part);
        }
        Leg(2, -14, 12.5f); Leg(3, 10, 12.5f);
        g.Restore(world);
        Line(scarfPts, 0, Ink, 6.2f * Size); Line(scarfPts, 0, Wool, 4.2f * Size);

        world = Enter(pos.x, pos.y, spin, Wide * Size, Size);
        Head();
        g.Restore(world);
        foreach (var sign in signs) Draw(sign, s, H);
        g.Flush(FlushIntention.Sync);
        if (leaving >= 0) {   // il s'efface
            uint a = (uint)(Clamp(1 - leaving / 0.25f, 0, 1) * 256);
            for (int i = 0; i < px.Length; i++) {
                uint c = px[i];
                if (c != 0) px[i] = ((c >> 8 & 0xFF00FF) * a & 0xFF00FF00) | ((c & 0xFF00FF) * a >> 8 & 0xFF00FF);
            }
        }
    }

    void Leg(int i, float x, float y) {   // arrière loin, avant loin, arrière près, avant près
        bool front = i % 2 == 1, far = i < 2;
        float fold = q[front ? FrontFold : RearFold], a = Clamp((fold - 0.3f) / 0.3f, 0, 1);
        if (a <= 0) return;
        var was = Enter(x, y, q[front ? FrontRot : RearRot] + sw[i] + (i == 3 ? q[Paw] * 2.5f : 0), 1, fold);
        Fill(Pill(-3.2f, -13.5f, 6.4f, 15.5f), far ? FurFar : Fur, 1.2f, a);
        Fill(Pill(-3.4f, -13.8f, 7.6f, 4.8f), far ? CreamFar : Cream, 1, a);
        g.Restore(was);
    }

    void Head() {
        g.TranslateTransform(q[HeadX], q[HeadY]); g.RotateTransform(q[HeadRot] * 180 / PI);
        var was = Enter(-4, -8.5f, -0.8f);
        Fill(Pill(-7.5f, -3.8f, 15, 7.6f), Wool, 1.1f);
        g.Restore(was);
        was = Enter(-5, 7.5f, q[Ears]);
        Fill(Poly(-4.5f, 0, -0.5f, 11, 4.5f, 0), FurFar);
        g.Restore(was);
        was = Enter(3.5f, 8.5f, q[Ears] + (earTwitch < 0 ? Sin(-earTwitch * 40) * 0.25f : 0));
        Fill(Poly(-4.5f, 0, 1, 12.5f, 6, 0), Fur); Fill(Poly(-2.2f, 1.5f, 1, 9, 3.8f, 1.5f), Blush, 0);
        g.Restore(was);
        Fill(Oval(0, 0, 26, 23), Fur); Fill(Oval(6.5f, -6, 14, 9), Cream, 0);
        Fill(Poly(10.6f, -2.2f, 13.9f, -2.2f, 12.3f, -4.4f), Blush, 0.6f);
        if (q[Mouth] > 0.01f) Fill(Oval(11.2f, -8, 4, 3.6f), Tongue, 0.6f, q[Mouth]);
        using (var pen = new Pen(Fade(Cream, 0.85f), 0.6f)) {   // moustaches
            g.DrawLine(pen, 13, -5, 22, -3.6f); g.DrawLine(pen, 13, -6.6f, 22.5f, -7.2f); g.DrawLine(pen, 12.5f, -8, 21, -10.6f);
        }
        float open = 1 - q[Lids];
        if (open > 0.01f) { Eye(2.6f, 2.8f, 0.8f, open); Eye(9.2f, 3.4f, 1.1f, open); }
        if (q[Lids] > 0.01f) using (var pen = new Pen(Fade(Ink, q[Lids]), 1.3f) { StartCap = LineCap.Round, EndCap = LineCap.Round }) {   // yeux fermés, en croissant
            g.DrawBezier(pen, 0, 2.8f, 1.73f, 1.2f, 3.47f, 1.2f, 5.2f, 2.8f);
            g.DrawBezier(pen, 6.2f, 2.8f, 8.2f, 1.07f, 10.2f, 1.07f, 12.2f, 2.8f);
        }
    }
    void Eye(float x, float r, float reach, float a) {
        bool shut = blink < 0.13f;
        var was = Enter(x, shut ? 0.3f : 2.4f, 0, 1, shut ? 0.12f : 1);
        Fill(Oval(0, 0, r * 1.9f, r * 2.1f), Amber, 0.9f, a);
        g.TranslateTransform(gaze.x * reach, gaze.y); g.ScaleTransform(q[Pupil], 1);
        Fill(Oval(0, 0, r * 0.62f, r * 1.6f), Ink, 0, a); Fill(Oval(r * 0.3f, r * 0.5f, r * 0.5f, r * 0.5f), Color.White, 0, a);
        g.Restore(was);
    }

    void Draw(Sign n, float s, int H) {
        float a = n.age;
        if (n.kind == Heart) {
            float u = a / 1.1f, z = 0.5f + 0.6f * Math.Min(1, a / 0.3f);
            var was = Enter(n.x + n.drift * u, n.y + 34 * u, 0, z, z);
            Fill(HeartShape(4), Blush, 0.8f, 1 - (a - 0.6f) / 0.5f);
            g.Restore(was);
            return;
        }
        // du texte : dessiné dans le sens de l'écran, sinon il serait à l'envers
        var state = g.Save();
        g.ResetTransform();
        if (n.kind == Snore) {
            float u = a / 2, z = (0.9f + 0.54f * u) * s;
            g.TranslateTransform((n.x + n.drift * u) * s - left, H - (n.y + 26 * u) * s - top); g.ScaleTransform(z, z);
            using (var b = new SolidBrush(Fade(Rgb(0.5, 0.58, 0.86), 1 - (a - 1.2f) / 0.8f))) g.DrawString("z", snore, b, -5, -12);
        } else {
            float grow = Math.Min(1, a / 0.18f), fade = Clamp((a - 1.28f) / 0.3f, 0, 1), z = 0.3f + 0.7f * grow;
            g.TranslateTransform(n.x * s - left, H - (n.y + 6 * grow + 8 * fade) * s - top); g.ScaleTransform(z, z);
            float tw = g.MeasureString("Rrrrr", purr).Width, w = tw + 22 * s;
            using (var p = Pill(-w / 2, -9 * s, w, 18 * s)) using (var b = new SolidBrush(Fade(Color.White, 1 - fade))) using (var pen = new Pen(Fade(Ink, 1 - fade), s)) { g.FillPath(b, p); g.DrawPath(pen, p); }
            using (var b = new SolidBrush(Fade(Ink, 1 - fade))) g.DrawString("Rrrrr", purr, b, -w / 2 + 4 * s, -purr.GetHeight(g) / 2);
            g.TranslateTransform(w / 2 - 12 * s, 0); g.ScaleTransform(s, -s);
            Fill(HeartShape(4), Blush, 0.8f, 1 - fade);
        }
        g.Restore(state);
    }

    public void Dispose() {
        if (g == null) return;
        g.Dispose(); bmp.Dispose(); purr.Dispose(); snore.Dispose(); pin.Free();
        g = null;
    }
}
