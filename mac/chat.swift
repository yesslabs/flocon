import AppKit
import SpriteKit

// MARK: - Mon chat
//
// Un chat bleu nuit à écharpe rouge qui vit sur les rebords de la neige (fenêtres, Dock, sol). Il est animé pièce
// par pièce (corps, pattes, tête, queue souple) plutôt qu'image par image : chaque mouvement se fond dans le suivant.

/// Vitesse de départ d'un saut parabolique de `a` à `b`, qui culmine `lift` au-dessus du plus haut des deux points.
func leap(from a: CGPoint, to b: CGPoint, lift: CGFloat, g: CGFloat) -> CGVector {
    let apex = max(a.y, b.y) + max(lift, 1)
    let vy = (2 * g * (apex - a.y)).squareRoot()
    let t = vy / g + (2 * (apex - b.y) / g).squareRoot()
    return CGVector(dx: (b.x - a.x) / t, dy: vy)
}

let catGravity: CGFloat = 1900
let catSize: CGFloat = 1.35   // échelle du dessin

private enum Art {
    static let fur = rgb(0.27, 0.29, 0.44), furFar = rgb(0.19, 0.2, 0.32), ink = rgb(0.09, 0.1, 0.17)
    static let cream = rgb(0.98, 0.94, 0.86), creamFar = rgb(0.8, 0.77, 0.74), blush = rgb(0.97, 0.6, 0.66)
    static let amber = rgb(1, 0.78, 0.26), wool = rgb(0.91, 0.26, 0.28)

    static func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    static func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), transform: nil)
    }
    static func poly(_ pts: [CGPoint]) -> CGPath {
        let p = CGMutablePath()
        p.addLines(between: pts)
        p.closeSubpath()
        return p
    }
    static func pill(_ r: CGRect) -> CGPath {
        let c = min(r.width, r.height) / 2
        return CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil)
    }
    static func heart(_ s: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: pt(0, -s))
        p.addCurve(to: pt(-s, s * 0.3), control1: pt(-s * 0.6, -s * 0.5), control2: pt(-s, -s * 0.1))
        p.addArc(center: pt(-s * 0.5, s * 0.3), radius: s * 0.5, startAngle: .pi, endAngle: 0, clockwise: true)
        p.addArc(center: pt(s * 0.5, s * 0.3), radius: s * 0.5, startAngle: .pi, endAngle: 0, clockwise: true)
        p.addCurve(to: pt(0, -s), control1: pt(s, -s * 0.1), control2: pt(s * 0.6, -s * 0.5))
        p.closeSubpath()
        return p
    }
    static func shape(_ path: CGPath, _ fill: NSColor, _ stroke: NSColor? = ink, _ width: CGFloat = 1.2, z: CGFloat = 0) -> SKShapeNode {
        let n = SKShapeNode(path: path)
        n.fillColor = fill
        n.strokeColor = stroke ?? .clear
        n.lineWidth = stroke == nil ? 0 : width
        n.lineJoin = .round
        n.lineCap = .round
        n.zPosition = z
        return n
    }
    static func line(_ color: NSColor, _ width: CGFloat, z: CGFloat) -> SKShapeNode {
        let n = SKShapeNode()
        n.fillColor = .clear
        n.strokeColor = color
        n.lineWidth = width
        n.lineCap = .round
        n.lineJoin = .round
        n.zPosition = z
        return n
    }
    /// Courbe lisse passant par le milieu de chaque segment.
    static func smooth(_ pts: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard pts.count > 1 else { return path }
        path.move(to: pts[0])
        for i in 1..<pts.count - 1 {
            path.addQuadCurve(to: pt((pts[i].x + pts[i + 1].x) / 2, (pts[i].y + pts[i + 1].y) / 2), control: pts[i])
        }
        path.addLine(to: pts[pts.count - 1])
        return path
    }
}

/// Posture du chat, dans son repère (tourné vers la droite, origine entre les pattes).
private struct Pose {
    var bodyX: CGFloat = 0, bodyY: CGFloat = 17, bodyRot: CGFloat = 0, bodySX: CGFloat = 1, bodySY: CGFloat = 1
    var headX: CGFloat = 19, headY: CGFloat = 28, headRot: CGFloat = 0
    var rearRot: CGFloat = 0, frontRot: CGFloat = 0, rearFold: CGFloat = 1, frontFold: CGFloat = 1, paw: CGFloat = 0
    var ears: CGFloat = 0, lids: CGFloat = 0, mouth: CGFloat = 0, pupil: CGFloat = 1, haunch: CGFloat = 0
    static let keys: [WritableKeyPath<Pose, CGFloat>] = [\.bodyX, \.bodyY, \.bodyRot, \.bodySX, \.bodySY, \.headX, \.headY,
        \.headRot, \.rearRot, \.frontRot, \.rearFold, \.frontFold, \.paw, \.ears, \.lids, \.mouth, \.pupil, \.haunch]
    mutating func ease(to t: Pose, _ k: CGFloat) {
        for key in Pose.keys { self[keyPath: key] += (t[keyPath: key] - self[keyPath: key]) * k }
    }
}

/// Formes de la queue : angle de chaque segment (0 = vers l'avant, π/2 = vers le haut, π = vers l'arrière).
private enum Tail {
    static let proud: [CGFloat] = [2.25, 2.0, 1.75, 1.55, 1.4, 1.25, 1.05, 0.85]   // dressée en point d'interrogation
    static let relaxed: [CGFloat] = [2.7, 2.5, 2.25, 2.05, 1.9, 1.75, 1.6, 1.45]
    static let ground: [CGFloat] = [3.25, 3.2, 3.12, 3.0, 2.8, 2.4, 1.95, 1.6]   // posée au sol derrière lui, le bout relevé
    static let asleep: [CGFloat] = [3.3, 3.22, 3.15, 3.1, 3.0, 2.85, 2.65, 2.45]  // couchée, le bout à peine levé
    static let flat: [CGFloat] = [3.05, 3.1, 3.1, 3.05, 3.0, 2.9, 2.75, 2.6]        // tendue derrière
    static let hang: [CGFloat] = Array(repeating: -.pi / 2, count: 8)
}

final class Cat {
    private enum Mode { case air, stand, sit, groom, sleep, crouch, held, pet, stretch }
    private unowned let scene: SnowScene
    private let root = SKNode(), body = SKNode(), head = SKNode(), eyes = SKNode(), haunch = SKNode()
    private let shadow: SKShapeNode, lids: SKShapeNode, mouth: SKShapeNode
    private var legs: [SKNode] = []      // arrière loin, avant loin, arrière près, avant près
    private var ears: [SKNode] = []
    private var pupils: [SKNode] = []
    private let tailInk = Art.line(Art.ink, 9 * catSize, z: 21.55), tailFur = Art.line(Art.fur, 6.6 * catSize, z: 21.6)
    private let tailTip = Art.line(Art.cream, 6.4 * catSize, z: 21.62)
    private let scarfInk = Art.line(Art.ink, 6.2 * catSize, z: 22.33), scarfWool = Art.line(Art.wool, 4.2 * catSize, z: 22.34)
    private var tailPts: [CGPoint] = [], scarfPts: [CGPoint] = []
    private var tailRest = Tail.relaxed

    private var mode = Mode.air, modeT: CGFloat = 0, t: CGFloat = 0
    private(set) var pos = CGPoint.zero
    private var vel = CGVector.zero
    private var on: (k: Int, dx: CGFloat)?
    var support: Int? { on?.k }
    private var seat: Surface?                       // son rebord à l'image précédente
    private var covered: CGFloat = 0                 // temps passé recouvert par une fenêtre
    private var sink: CGFloat = 0                    // pattes enfoncées dans la neige
    private var vx: CGFloat = 0, speed: CGFloat = 80, dir: CGFloat = 1, facing: CGFloat = 1
    private var targetX: CGFloat?
    private var phase: CGFloat = 0
    private var pose = Pose()
    private var squash: CGFloat = 0, stretch: CGFloat = 0, spin: CGFloat = 0, look: CGFloat = 0, shadowA: CGFloat = 0
    private var jumpTo: CGPoint?, jumpLift: CGFloat = 40, crouchFor: CGFloat = 0.3, pounce = false
    private var lastMouse = CGPoint.zero, still: CGFloat = 99, mouseSpeed: CGFloat = 0
    private var cool: CGFloat = 0                    // repos entre deux sauts vers le curseur
    private var nextIdea: CGFloat = 2                // prochaine envie quand on ne joue pas avec lui
    private var blink: CGFloat = 3, earTwitch: CGFloat = 4, scared: CGFloat = 0
    private var stroke: CGFloat = 0                  // caresses du curseur
    private var pets = 0
    private var hand = CGPoint.zero, handVel: CGFloat = 0, grabStart = CGPoint.zero, pressing = false
    private var trail: [(t: CGFloat, p: CGPoint)] = []
    private var swing: CGFloat = 0, swingVel: CGFloat = 0
    private var zzz: CGFloat = 0, heartT: CGFloat = 0

    init(scene: SnowScene) {
        self.scene = scene
        root.zPosition = 22
        shadow = Art.shape(Art.oval(0, 0.5, 38, 6), NSColor(white: 0, alpha: 0.16), nil, z: -0.5)
        root.addChild(shadow)
        for (i, hip) in [Art.pt(-10, 13), Art.pt(14, 13), Art.pt(-14, 12.5), Art.pt(10, 12.5)].enumerated() {
            let far = i < 2
            let leg = SKNode()
            leg.position = hip
            leg.zPosition = far ? -0.3 : 0.2
            leg.addChild(Art.shape(Art.pill(CGRect(x: -3.2, y: -13.5, width: 6.4, height: 15.5)), far ? Art.furFar : Art.fur))
            leg.addChild(Art.shape(Art.pill(CGRect(x: -3.4, y: -13.8, width: 7.6, height: 4.8)), far ? Art.creamFar : Art.cream, Art.ink, 1, z: 0.01))
            root.addChild(leg)
            legs.append(leg)
        }
        // assis, les pattes arrière se replient sous lui : une cuisse ronde et le pied à plat devant
        haunch.position = Art.pt(-12, 1)
        haunch.zPosition = 0.15
        haunch.addChild(Art.shape(Art.oval(0, 8.5, 23, 17), Art.fur))
        haunch.addChild(Art.shape(Art.pill(CGRect(x: 3, y: -0.6, width: 15, height: 5)), Art.cream, Art.ink, 1, z: 0.01))
        haunch.alpha = 0
        root.addChild(haunch)
        body.position = Art.pt(0, 17)
        body.addChild(Art.shape(Art.oval(0, 0, 42, 23), Art.fur))
        body.addChild(Art.shape(Art.oval(7, -5.5, 17, 8.5), Art.cream, nil, z: 0.01))
        root.addChild(body)

        head.position = Art.pt(19, 28)
        head.zPosition = 0.4
        for (i, base) in [Art.pt(-5, 7.5), Art.pt(3.5, 8.5)].enumerated() {
            let near = i == 1
            let ear = SKNode()
            ear.position = base
            ear.zPosition = -0.05
            ear.addChild(Art.shape(Art.poly([Art.pt(-4.5, 0), Art.pt(near ? 1 : -0.5, near ? 12.5 : 11), Art.pt(near ? 6 : 4.5, 0)]),
                                   near ? Art.fur : Art.furFar))
            if near { ear.addChild(Art.shape(Art.poly([Art.pt(-2.2, 1.5), Art.pt(1, 9), Art.pt(3.8, 1.5)]), Art.blush, nil, z: 0.01)) }
            head.addChild(ear)
            ears.append(ear)
        }
        head.addChild(Art.shape(Art.oval(0, 0, 26, 23), Art.fur))
        head.addChild(Art.shape(Art.oval(6.5, -6, 14, 9), Art.cream, nil, z: 0.01))
        head.addChild(Art.shape(Art.poly([Art.pt(10.6, -2.2), Art.pt(13.9, -2.2), Art.pt(12.3, -4.4)]), Art.blush, Art.ink, 0.6, z: 0.03))
        mouth = Art.shape(Art.oval(11.2, -8, 4, 3.6), rgb(0.55, 0.16, 0.24), Art.ink, 0.6, z: 0.03)
        mouth.alpha = 0
        head.addChild(mouth)
        eyes.zPosition = 0.04
        for (c, r) in [(Art.pt(2.6, 2.4), CGFloat(2.8)), (Art.pt(9.2, 2.4), CGFloat(3.4))] {
            let eye = SKNode()
            eye.position = c
            eye.addChild(Art.shape(Art.oval(0, 0, r * 1.9, r * 2.1), Art.amber, Art.ink, 0.9))
            let pupil = SKNode()
            pupil.zPosition = 0.01
            pupil.addChild(Art.shape(Art.oval(0, 0, r * 0.62, r * 1.6), Art.ink, nil))
            pupil.addChild(Art.shape(Art.oval(r * 0.3, r * 0.5, r * 0.5, r * 0.5), .white, nil, z: 0.01))
            eye.addChild(pupil)
            pupils.append(pupil)
            eyes.addChild(eye)
        }
        head.addChild(eyes)
        let lid = CGMutablePath()   // yeux fermés, en croissant
        lid.move(to: Art.pt(0, 2.8)); lid.addQuadCurve(to: Art.pt(5.2, 2.8), control: Art.pt(2.6, 0.4))
        lid.move(to: Art.pt(6.2, 2.8)); lid.addQuadCurve(to: Art.pt(12.2, 2.8), control: Art.pt(9.2, 0.2))
        lids = Art.shape(lid, .clear, Art.ink, 1.3, z: 0.05)
        lids.alpha = 0
        head.addChild(lids)
        let w = CGMutablePath()
        for (a, b) in [(Art.pt(13, -5), Art.pt(22, -3.6)), (Art.pt(13, -6.6), Art.pt(22.5, -7.2)), (Art.pt(12.5, -8), Art.pt(21, -10.6))] {
            w.move(to: a); w.addLine(to: b)
        }
        head.addChild(Art.shape(w, .clear, Art.cream.withAlphaComponent(0.85), 0.6, z: 0.04))
        let band = Art.shape(Art.pill(CGRect(x: -7.5, y: -3.8, width: 15, height: 7.6)), Art.wool, Art.ink, 1.1, z: -0.06)
        band.position = Art.pt(-4, -8.5)
        band.zRotation = -0.8
        head.addChild(band)
        root.addChild(head)
    }

    private var nodes: [SKNode] { [root, tailInk, tailFur, tailTip, scarfInk, scarfWool] }

    /// Le chat tombe du haut de l'écran et se pose sur ce qu'il trouve.
    func appear() {
        let W = scene.size.width, H = scene.size.height
        pos = CGPoint(x: W * .random(in: 0.3...0.7), y: H + 40)
        vel = CGVector(dx: 0, dy: -150)
        mode = .air
        dir = Bool.random() ? 1 : -1
        facing = dir
        for n in nodes { n.alpha = 1; scene.addChild(n) }
    }

    /// Lâche le chat à cet endroit, immobile (tests internes).
    func start(at p: CGPoint) {
        pos = p
        fall(.zero)
    }

    func vanish() {
        scene.catPuff(CGPoint(x: pos.x, y: pos.y + 18), 12)
        for n in nodes { n.run(.sequence([.fadeOut(withDuration: 0.25), .removeFromParent()])) }
    }

    func hit(_ p: CGPoint) -> Bool {
        root.parent != nil && root.calculateAccumulatedFrame().insetBy(dx: -3, dy: -3).contains(p)
    }

    // MARK: Main

    func grab(_ p: CGPoint) {
        pressing = true
        grabStart = p
        hand = p
        trail = [(t, p)]
    }

    func drag(_ p: CGPoint) {
        hand = p
        if mode != .held, hypot(p.x - grabStart.x, p.y - grabStart.y) > 5 {   // il a bougé : on soulève le chat
            on = nil
            sink = 0
            swing = 0
            swingVel = 0
            set(.held)
        }
    }

    func drop() {
        pressing = false
        guard mode == .held else {   // simple clic : il se réveille, ou ronronne
            if mode == .sleep { set(.stretch) } else if mode != .air { set(.pet) }
            return
        }
        let first = trail.first ?? (t, hand)
        let span = max(t - first.t, 0.04)
        // lancé, il ne garde qu'une partie de l'élan de la main : il part beaucoup moins loin qu'une boule
        var v = CGVector(dx: (hand.x - first.p.x) / span * 0.4, dy: (hand.y - first.p.y) / span * 0.4)
        let sp = hypot(v.dx, v.dy)
        if sp > 900 { v = CGVector(dx: v.dx * 900 / sp, dy: v.dy * 900 / sp) }
        vel = v
        set(.air)
    }

    // MARK: Boucle

    func step(_ dt: CGFloat, mouse: CGPoint) {
        t += dt
        modeT += dt
        cool = max(0, cool - dt)
        scared = max(0, scared - dt)
        let moved = hypot(mouse.x - lastMouse.x, mouse.y - lastMouse.y)
        still = moved > 0.5 ? 0 : still + dt
        mouseSpeed += (moved / dt - mouseSpeed) * min(1, dt * 10)
        lastMouse = mouse
        let grounded = mode != .held && mode != .air
        // passer le curseur sur lui, c'est le caresser
        if grounded && !pressing && hit(mouse) && moved > 1 { stroke += moved } else { stroke = max(0, stroke - dt * 120) }
        if stroke > 260 && grounded && mode != .pet && mode != .sleep { stroke = 0; set(.pet) }

        switch mode {
        case .held: stepHeld(dt)
        case .air: stepAir(dt)
        default:
            guard follow(dt) else { break }
            think(dt, mouse)
            if mode == .stand { walk(dt) } else { vx *= exp(-dt * 8) }
        }
        animate(dt, mouse)
    }

    private func set(_ m: Mode) {
        guard m != mode else { return }
        mode = m
        modeT = 0
        switch m {
        case .pet:
            pets += 1
            heartT = 0
            if pets % 3 == 0 { say("Rrrrr ♥") }
        default: break
        }
    }

    /// Pose le chat sur son rebord, là où celui-ci est affiché ; faux s'il vient de tomber.
    private func follow(_ dt: CGFloat) -> Bool {
        guard var o = on, let s = scene.catSurfaces[o.k] else { fall(CGVector(dx: vx, dy: 0)); return false }
        if let old = seat {
            let d = s.x0 - old.x0
            if abs(d - (s.x1 - old.x1)) > 0.5 {   // le Dock s'élargit, une fenêtre est redimensionnée : il reste en place
                o.dx -= d
                on = o
            } else if hypot(d, s.y - old.y) > max(150, 6000 * dt) {   // la fenêtre a sauté ailleurs : elle ne l'emporte pas
                fall(.zero)
                return false
            }
        }
        seat = s
        if let v = scene.catShaken(o.k) {   // fenêtre secouée : il saute en catastrophe
            scared = 1.2
            fall(CGVector(dx: v.dx * 0.6, dy: max(v.dy, 0) * 0.6 + 420))
            return false
        }
        guard let f = scene.catFloor(o.k, s.x0 + o.dx) else {
            let x = s.x0 + o.dx, over = scene.catCover(pos.x, above: pos.y - sink)
            if let over, abs(over.y - (pos.y - sink)) <= 4, let top = scene.catSurfaces[over.k] {   // ouverte à la même hauteur
                on = (over.k, pos.x - top.x0)
                seat = top
                covered = 0
                return false
            }
            if x > s.x0 + 6, x < s.x1 - 6, covered < 0.25 {   // recouvert : il laisse la fenêtre finir de s'ouvrir
                covered += dt
                vx = 0
                return false
            }
            covered = 0
            // une fenêtre s'est ouverte par-dessus lui : il saute sur elle plutôt que de tomber à travers
            if let up = over, up.y - pos.y < 520 {
                on = nil
                vel = leap(from: CGPoint(x: pos.x, y: pos.y - sink), to: CGPoint(x: pos.x, y: up.y), lift: 20, g: catGravity)
                sink = 0
                stretch = 1
                set(.air)
            } else {
                fall(CGVector(dx: vx, dy: 0))
            }
            return false
        }
        covered = 0
        sink += (min(f.snow, 14) * 0.6 - sink) * min(1, dt * 6)
        pos = CGPoint(x: f.p.x, y: f.p.y + sink)
        return true
    }

    private func fall(_ v: CGVector) {
        on = nil
        sink = 0
        vel = v
        set(.air)
    }

    private func stepAir(_ dt: CGFloat) {
        let W = scene.size.width
        vel.dy -= catGravity * dt
        var n = CGPoint(x: pos.x + vel.dx * dt, y: pos.y + vel.dy * dt)
        if n.x < 16 { n.x = 16; vel.dx = abs(vel.dx) * 0.4 } else if n.x > W - 16 { n.x = W - 16; vel.dx = -abs(vel.dx) * 0.4 }
        if abs(vel.dx) > 30 { dir = vel.dx > 0 ? 1 : -1 }
        if vel.dy <= 0, let hit = scene.catLanding(n.x, from: pos.y, to: n.y) ?? (n.y < 0 ? scene.catLowest(n.x) : nil) {
            land(hit.k, x: n.x, y: hit.y)
            return
        }
        pos = n
    }

    private func land(_ k: Int, x: CGFloat, y: CGFloat) {
        guard let s = scene.catSurfaces[k] else { return }
        let impact = -vel.dy
        on = (k, x - s.x0)
        seat = s
        pos = CGPoint(x: x, y: y)
        squash = min(1, impact / 1400)
        if impact > 700 { scene.catPuff(pos, min(14, impact / 90)) }
        vx = vel.dx * 0.3   // il glisse un peu sur son élan
        vel = .zero
        targetX = nil
        set(.stand)
        scene.catPrint(k, x - 8 * catSize)
        scene.catPrint(k, x + 8 * catSize)
    }

    private func stepHeld(_ dt: CGFloat) {
        trail.append((t, hand))
        trail.removeAll { $0.t < t - 0.1 }
        let prev = trail.count > 1 ? trail[trail.count - 2].p.x : hand.x
        handVel += ((hand.x - prev) / dt - handVel) * min(1, dt * 12)
        // il pend par la peau du cou et se balance quand la main bouge
        let target = min(max(-handVel * 0.0008, -0.9), 0.9)
        swingVel += ((target - swing) * 90 - swingVel * 5) * dt
        swing += swingVel * dt
        spin = 1.3 * dir + swing
        let q = CGPoint(x: 16 * facing * catSize, y: 25 * catSize)   // la nuque, dans le repère du chat
        pos = CGPoint(x: hand.x - (q.x * cos(spin) - q.y * sin(spin)), y: hand.y - (q.x * sin(spin) + q.y * cos(spin)))
    }

    // MARK: Envies

    private func think(_ dt: CGFloat, _ m: CGPoint) {
        let W = scene.size.width
        // le chasse-neige arrive : il bondit par-dessus
        if on?.k == groundKey, let px = scene.catPlough, px > pos.x - 20, px - pos.x < 200, mode != .crouch {
            scared = 1.5
            prepare(CGPoint(x: min(px + 110, W - 20), y: pos.y - sink), crouch: 0.06, lift: 110)
            return
        }
        let near = abs(m.x - pos.x) < 650 && abs(m.y - pos.y) < 450
        let playful = near && still < 3 && !pressing
        switch mode {
        case .stand:
            if playful { play(m) } else { alone(dt) }
        case .sit:
            if playful && (mouseSpeed > 300 || modeT > 1.5) { set(.stand) }
            else if !playful && still > 60 && modeT > 6 { set(.sleep) }
            else if !playful && modeT > 5 && Int.random(in: 0..<400) == 0 { set(.groom) }
        case .groom:
            if modeT > 2.6 || (playful && mouseSpeed > 200) { set(.sit) }
        case .sleep:
            zzz -= dt
            if zzz <= 0 { zzz = 1.4; snore() }
            if still < 0.1 && mouseSpeed > 150 && abs(m.x - pos.x) < 260 && abs(m.y - pos.y) < 200 { set(.stretch) }
        case .stretch:
            if modeT > 1.8 { set(.stand) }
        case .pet:
            if modeT > 2.4 { set(.stand) }
        case .crouch:
            if modeT > crouchFor { launch() }
        default: break
        }
    }

    /// Le curseur bouge près de lui : il le suit, le guette, bondit dessus ou saute sur la fenêtre où il se trouve.
    private func play(_ m: CGPoint) {
        let dx = m.x - pos.x, dy = m.y - pos.y
        if still > 0.6, cool == 0, let spot = scene.catPerch(m.x, below: m.y + 12, minY: m.y - 120),
           spot.k != on?.k, hypot(m.x - pos.x, spot.y - pos.y) < 650, spot.y - pos.y < 360 {
            cool = 1.5
            prepare(CGPoint(x: m.x, y: spot.y), crouch: 0.35, lift: 35)
            return
        }
        if abs(dx) < 70 && dy > -20 && dy < 110 && still > 0.25 && still < 2.5 && cool == 0 {
            cool = 3
            prepare(CGPoint(x: m.x, y: max(m.y - 6, pos.y)), crouch: 0.75, lift: 22, pounce: true)
            return
        }
        let gap: CGFloat = 34
        if abs(dx) > gap {
            targetX = m.x - (dx > 0 ? gap : -gap)
            speed = abs(dx) < 300 && dy > -120 && dy < 220 ? (abs(dx) > 140 ? 210 : 110) : 75
        } else {
            targetX = nil
        }
    }

    /// Personne ne joue avec lui : il se promène, s'assoit, fait sa toilette, explore ou pousse une boule de neige.
    private func alone(_ dt: CGFloat) {
        nextIdea -= dt
        if still > 40 { targetX = nil; set(.sit); return }
        guard nextIdea <= 0, targetX == nil, let o = on, let s = scene.catSurfaces[o.k] else { return }
        nextIdea = .random(in: 3...8)
        let roll = Int.random(in: 0..<10)
        if roll < 3, let bx = scene.catBall(near: pos) {
            targetX = bx
            speed = 120
        } else if roll < 6 {
            if let span = s.visible.first(where: { pos.x >= $0.0 - 1 && pos.x <= $0.1 + 1 }), span.1 - span.0 > 60 {
                let lo = max(span.0 + 20, pos.x - 300), hi = min(span.1 - 20, pos.x + 300)
                if hi > lo { targetX = .random(in: lo...hi); speed = 60 }
            }
        } else if roll < 8 {
            set(roll == 6 ? .sit : .groom)
        } else if roll == 8 {
            set(.stretch)
        } else if let spot = scene.catExplore(from: pos, not: o.k) {
            prepare(spot, crouch: 0.4, lift: 40)
        }
    }

    private func walk(_ dt: CGFloat) {
        guard let o = on else { return }
        var want: CGFloat = 0
        if let tx = targetX {
            let d = tx - pos.x
            if abs(d) < 4 { targetX = nil } else { want = (d > 0 ? 1 : -1) * min(speed, abs(d) * 3) }
        }
        vx += (want - vx) * min(1, dt * (abs(want) > abs(vx) ? 4 : 7))   // il accélère en douceur et freine plus vite
        if abs(vx) > 5 { dir = vx > 0 ? 1 : -1 }
        guard abs(vx) > 0.5 else { return }
        let nx = pos.x + vx * dt
        if scene.catFloor(o.k, (scene.catSurfaces[o.k]?.x0 ?? 0) + o.dx + (nx - pos.x) + dir * 12 * catSize) == nil {
            // bord du rebord : il s'arrête, et saute si ce qu'il veut est plus loin
            vx = 0
            if let tx = targetX, (tx - pos.x) * dir > 20, let hop = scene.catHop(beyond: pos.x + dir * 12 * catSize, dir: dir, y: pos.y - sink) {
                prepare(hop, crouch: 0.22, lift: 40)
            } else {
                targetX = nil
            }
            return
        }
        let before = phase
        on = (o.k, o.dx + (nx - pos.x))
        pos.x = nx
        phase += abs(vx) * dt / (abs(vx) > 130 ? 30 : 24) * 2 * .pi
        if Int(phase / .pi) != Int(before / .pi) {   // une patte se pose : elle marque la neige
            scene.catPrint(o.k, pos.x + dir * (Int(phase / .pi) % 2 == 0 ? 11 : -12) * catSize)
        }
        if abs(vx) > 30 { _ = scene.catBat(CGPoint(x: pos.x + dir * 24 * catSize, y: pos.y - sink), vx * 2.2) }
    }

    private func prepare(_ to: CGPoint, crouch: CGFloat, lift: CGFloat, pounce: Bool = false) {
        jumpTo = to
        jumpLift = lift
        crouchFor = crouch
        self.pounce = pounce
        if abs(to.x - pos.x) > 2 { dir = to.x > pos.x ? 1 : -1 }
        targetX = nil
        vx = 0
        set(.crouch)
    }

    private func launch() {
        guard let to = jumpTo else { set(.stand); return }
        jumpTo = nil
        vel = leap(from: CGPoint(x: pos.x, y: pos.y - sink), to: to, lift: jumpLift, g: catGravity)
        on = nil
        sink = 0
        stretch = 1
        set(.air)
    }

    // MARK: Animation

    private func animate(_ dt: CGFloat, _ m: CGPoint) {
        facing += (dir - facing) * min(1, dt * 11)
        let k = 1 - exp(-dt * 11)
        var p = Pose()
        var rest = Tail.relaxed, sway: CGFloat = 0.18, swayRate: CGFloat = 2, stiff: CGFloat = 16
        var scarf: [CGFloat] = [4.4, 4.5, 4.6]
        let gait = mode == .stand ? min(1, abs(vx) / 50) : 0, running = abs(vx) > 130
        switch mode {
        case .stand:
            if running { p.bodyY = 15.5; p.headX = 22; p.headY = 25; rest = Tail.flat; scarf = [3.4, 3.3, 3.2] }
            else if gait > 0.3 { rest = Tail.proud; sway = 0.12 }
        case .sit, .groom:
            p.bodyX = -5; p.bodyY = 14; p.bodyRot = 0.6; p.headX = 12; p.headY = 38
            p.rearFold = 0.2; p.haunch = 1; p.frontRot = -0.05
            rest = Tail.ground; sway = 0.1
            if mode == .groom {
                p.paw = 1; p.headX = 13; p.headY = 35; p.headRot = -0.35 + sin(t * 9) * 0.12; p.lids = 0.7; p.mouth = 0.3
            }
        case .sleep:
            p.bodyY = 10; p.bodySY = 0.82; p.bodySX = 1.08; p.headX = 20; p.headY = 15; p.headRot = -0.18
            p.rearFold = 0.25; p.frontFold = 0.25; p.lids = 1; p.ears = 0.15
            rest = Tail.asleep; sway = 0.05; swayRate = 0.8
        case .crouch:
            p.bodyX = -2; p.bodyY = 11.5; p.bodyRot = -0.08; p.headX = 21; p.headY = 21
            p.rearFold = 0.72; p.frontFold = 0.78; p.frontRot = 0.25; p.pupil = 1.9
            rest = Tail.flat; sway = pounce ? 0.5 : 0.15; swayRate = 9
        case .air:
            let up = vel.dy > 0
            p.bodyRot = max(-0.5, min(0.5, atan2(vel.dy, abs(vel.dx) + 60) * 0.45))
            p.frontRot = up ? 0.95 : 0.5; p.rearRot = up ? -0.85 : 0.25; p.headX = 21
            p.ears = 0.15; p.pupil = 1.5
            rest = Tail.flat; stiff = 7; sway = 0.06; scarf = [3.3, 3.2, 3.1]
        case .held:
            p.bodySX = 1.08; p.bodySY = 0.9; p.headRot = -1.0
            p.rearRot = -1.3 + swing * 0.4; p.frontRot = -1.3 + swing * 0.4; p.ears = 0.45; p.pupil = 1.7
            p.mouth = modeT < 0.6 ? 1 : 0
            rest = Tail.hang; stiff = 6; sway = 0.08; scarf = [-.pi / 2, -.pi / 2, -.pi / 2]
        case .pet:
            p.headRot = 0.22; p.lids = 1; p.ears = -0.1; rest = Tail.proud; sway = 0.08; swayRate = 14
        case .stretch:
            if modeT < 0.9 { p.bodyRot = -0.28; p.bodyY = 12.5; p.headX = 23; p.headY = 17; p.frontRot = 0.95; p.rearRot = -0.25; rest = Tail.proud }
            else { p.headRot = 0.4; p.mouth = 1; p.lids = 0.8 }
        }
        if scared > 0 { p.ears = 0.6 }
        pose.ease(to: p, k)

        var q = pose
        if gait > 0 {   // marche : petit roulis ; course : le dos ondule
            q.bodyY += (running ? abs(cos(phase)) * 2.5 - 1 : sin(2 * phase) * 0.9) * gait
            if running { q.bodyRot += sin(phase) * 0.07; q.bodySX += sin(phase) * 0.05 }
            q.headY += sin(2 * phase + 0.8) * 0.8 * gait
        }
        q.bodySY += sin(t * (mode == .sleep ? 1.6 : 2.6)) * (mode == .sleep ? 0.035 : 0.012)   // il respire
        squash *= exp(-dt * 9)
        stretch *= exp(-dt * 7)
        q.bodySY *= 1 - 0.22 * squash + 0.12 * stretch
        q.bodySX *= 1 + 0.16 * squash - 0.06 * stretch
        q.bodyY -= 5 * squash
        q.headY -= 6 * squash
        if mode == .crouch && pounce { q.bodyX += sin(t * 24) * 1.3; q.bodyRot += sin(t * 24) * 0.03 }   // il remue le derrière
        if mode == .pet { q.bodyX += sin(t * 70) * 0.35 }   // il ronronne

        body.position = CGPoint(x: q.bodyX, y: q.bodyY)
        body.zRotation = q.bodyRot
        body.xScale = q.bodySX
        body.yScale = q.bodySY
        head.position = CGPoint(x: q.headX, y: q.headY)

        // regard : le curseur s'il est près, sinon droit devant
        let near = abs(m.x - pos.x) < 650 && abs(m.y - pos.y) < 450 && still < 6
        let hw = head.convert(CGPoint.zero, to: scene)
        let gaze = near ? m : CGPoint(x: hw.x + dir * 120, y: hw.y - 5)
        let gx = (gaze.x - hw.x) * dir, gy = gaze.y - hw.y
        let calm = mode == .sleep || mode == .pet || mode == .groom
        look += ((calm ? 0 : max(-0.45, min(0.55, atan2(gy, max(abs(gx), 30)) * 0.55))) - look) * k
        head.zRotation = q.headRot + look
        if near && gx < -60 && ((mode == .stand && targetX == nil && abs(vx) < 8) || mode == .sit) { dir = -dir }   // il se retourne
        let len = max(1, hypot(gx, gy))
        for (i, pu) in pupils.enumerated() {
            pu.position = CGPoint(x: gx / len * (i == 0 ? 0.8 : 1.1), y: gy / len)
            pu.xScale = q.pupil
        }
        blink -= dt
        if blink < 0 { blink = .random(in: 2.5...6) }
        eyes.yScale = blink < 0.13 ? 0.12 : 1
        eyes.alpha = 1 - q.lids
        lids.alpha = q.lids
        mouth.alpha = q.mouth
        haunch.alpha = q.haunch
        haunch.yScale = 0.6 + 0.4 * q.haunch
        earTwitch -= dt
        if earTwitch < -0.25 { earTwitch = .random(in: 3...9) }
        ears[0].zRotation = q.ears
        ears[1].zRotation = q.ears + (earTwitch < 0 ? sin(-earTwitch * 40) * 0.25 : 0)

        let amp = (running ? 0.75 : 0.5) * gait
        let sw: [CGFloat] = running ? [sin(phase), sin(phase + 2.4), sin(phase + 0.5), sin(phase + 2.9)]
                                    : [sin(phase + .pi), sin(phase), sin(phase), sin(phase + .pi)]   // pattes en diagonale
        for (i, leg) in legs.enumerated() {
            let front = i % 2 == 1
            let fold = front ? q.frontFold : q.rearFold
            leg.zRotation = (front ? q.frontRot : q.rearRot) + sw[i] * amp + (i == 3 ? q.paw * 2.5 : 0)
            leg.yScale = fold
            leg.alpha = min(1, max(0, (fold - 0.3) / 0.3))
        }

        if mode != .held { spin *= exp(-dt * 9) }   // il retombe toujours sur ses pattes
        root.position = pos
        root.zRotation = spin
        root.xScale = (abs(facing) < 0.06 ? (facing < 0 ? -0.06 : 0.06) : facing) * catSize
        root.yScale = catSize
        shadowA += ((on != nil ? 1 : 0) - shadowA) * min(1, dt * 10)
        shadow.alpha = shadowA

        // queue et bout d'écharpe : des chaînes souples qui suivent avec un temps de retard
        for i in 0..<tailRest.count {
            let d = rest[i] - tailRest[i]
            tailRest[i] += atan2(sin(d), cos(d)) * min(1, dt * 5)
        }
        let floorY: CGFloat? = on != nil ? pos.y + 2.5 * catSize : nil
        chain(&tailPts, base: body.convert(CGPoint(x: -19.5, y: 3), to: scene), rest: tailRest, seg: 5.6 * catSize,
              sway: sway, rate: swayRate, stiff: stiff, floorY: floorY, dt: dt)
        chain(&scarfPts, base: head.convert(CGPoint(x: -8, y: -9.5), to: scene), rest: scarf, seg: 4.4 * catSize,
              sway: 0.12, rate: 3, stiff: 9, floorY: floorY, dt: dt)
        let tail = Art.smooth(tailPts)
        tailInk.path = tail
        tailFur.path = tail
        tailTip.path = Art.smooth(Array(tailPts.suffix(3)))
        let end = Art.smooth(scarfPts)
        scarfInk.path = end
        scarfWool.path = end

        if mode == .pet || (mode == .sleep && stroke > 80) {
            heartT -= dt
            if heartT <= 0 { heartT = 0.32; heart() }
        }
    }

    private func chain(_ pts: inout [CGPoint], base: CGPoint, rest: [CGFloat], seg: CGFloat, sway: CGFloat, rate: CGFloat,
                       stiff: CGFloat, floorY: CGFloat?, dt: CGFloat) {
        if pts.count != rest.count + 1 { pts = Array(repeating: base, count: rest.count + 1) }
        pts[0] = base
        let k = 1 - exp(-stiff * dt), n = CGFloat(rest.count)
        for i in 1..<pts.count {
            let a = rest[i - 1] + sway * sin(t * rate - CGFloat(i) * 0.6) * CGFloat(i) / n
            let want = CGPoint(x: pts[i - 1].x + cos(a) * facing * seg, y: pts[i - 1].y + sin(a) * seg)
            var p = CGPoint(x: pts[i].x + (want.x - pts[i].x) * k, y: pts[i].y + (want.y - pts[i].y) * k)
            let dx = p.x - pts[i - 1].x, dy = p.y - pts[i - 1].y, d = max(hypot(dx, dy), 0.001)
            p = CGPoint(x: pts[i - 1].x + dx / d * seg, y: pts[i - 1].y + dy / d * seg)
            if let f = floorY, p.y < f { p.y = f }
            pts[i] = p
        }
    }

    // MARK: Petites bulles

    private func say(_ text: String) {
        let label = SKLabelNode(text: text)
        label.fontName = "AvenirNext-DemiBold"
        label.fontSize = 11
        label.fontColor = Art.ink
        label.verticalAlignmentMode = .center
        label.zPosition = 0.01
        let w = label.frame.width + 14
        let bubble = SKShapeNode(rect: CGRect(x: -w / 2, y: -9, width: w, height: 18), cornerRadius: 9)
        bubble.fillColor = .white
        bubble.strokeColor = Art.ink
        bubble.lineWidth = 1
        bubble.addChild(label)
        let hw = head.convert(CGPoint.zero, to: scene)
        bubble.position = CGPoint(x: hw.x, y: hw.y + 32 * catSize)
        bubble.zPosition = 24
        bubble.setScale(0.3)
        scene.addChild(bubble)
        bubble.run(.sequence([.group([.scale(to: 1, duration: 0.18), .moveBy(x: 0, y: 6, duration: 0.18)]), .wait(forDuration: 1.1),
                              .group([.fadeOut(withDuration: 0.3), .moveBy(x: 0, y: 8, duration: 0.3)]), .removeFromParent()]))
    }

    private func heart() {
        let h = Art.shape(Art.heart(4), Art.blush, Art.ink, 0.8)
        let hw = head.convert(CGPoint.zero, to: scene)
        h.position = CGPoint(x: hw.x + .random(in: -6...6), y: hw.y + 14)
        h.zPosition = 24
        h.setScale(0.5)
        scene.addChild(h)
        h.run(.sequence([.group([.moveBy(x: .random(in: -10...10), y: 34, duration: 1.1), .scale(to: 1.1, duration: 0.3),
                                 .sequence([.wait(forDuration: 0.6), .fadeOut(withDuration: 0.5)])]), .removeFromParent()]))
    }

    private func snore() {
        let z = SKLabelNode(text: "z")
        z.fontName = "AvenirNext-Bold"
        z.fontSize = 9
        z.fontColor = rgb(0.5, 0.58, 0.86)
        let hw = head.convert(CGPoint.zero, to: scene)
        z.position = CGPoint(x: hw.x + 8 * dir, y: hw.y + 10)
        z.zPosition = 24
        scene.addChild(z)
        z.run(.sequence([.group([.moveBy(x: 14 * dir, y: 26, duration: 2), .scale(to: 1.6, duration: 2),
                                 .sequence([.wait(forDuration: 1.2), .fadeOut(withDuration: 0.8)])]), .removeFromParent()]))
    }
}
