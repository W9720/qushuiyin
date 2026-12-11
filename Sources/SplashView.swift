import SwiftUI
import UIKit
import Foundation

// MARK: - 启动画主题
// 换皮肤只改这一行：.gold / .neon / .paper / .meteor
enum SplashSkin {
    case gold, neon, paper, meteor

    static let active: SplashSkin = .neon

    var theme: SplashTheme {
        switch self {
        case .gold:
            return SplashTheme(
                bg: [Color(red: 0.11, green: 0.09, blue: 0.06),
                     Color(red: 0.05, green: 0.043, blue: 0.035),
                     Color(red: 0.02, green: 0.016, blue: 0.016)],
                glowCenter: Color(red: 0.24, green: 0.20, blue: 0.13),
                text: Color(red: 0.96, green: 0.93, blue: 0.83),
                glow: Color(red: 0.89, green: 0.75, blue: 0.45),
                fontCandidates: ["SongtiSC-Bold", "STSongti-SC-Bold", "Songti SC", "STSongti-SC-Regular"],
                fontSize: 58,
                palette: [Color(red: 0.91, green: 0.81, blue: 0.57),
                          Color(red: 1.00, green: 0.97, blue: 0.89),
                          Color(red: 0.79, green: 0.64, blue: 0.39)],
                dust: 120,
                dustSpeed: 9,
                burst: 22,
                burstSpeed: 150,
                footer: "Q I N G   D A I   H U A",
                gradientText: true,
                streak: 0,
                pulse: false
            )
        case .neon:
            return SplashTheme(
                bg: [Color(red: 0.05, green: 0.09, blue: 0.22),
                     Color(red: 0.03, green: 0.04, blue: 0.10),
                     Color(red: 0.015, green: 0.02, blue: 0.05)],
                glowCenter: Color(red: 0.10, green: 0.16, blue: 0.34),
                text: Color(red: 0.92, green: 0.95, blue: 1.00),
                glow: Color(red: 0.51, green: 0.67, blue: 1.00),
                fontCandidates: ["PingFangSC-Ultralight", "PingFangSC-Thin", "PingFang SC"],
                fontSize: 56,
                palette: [Color(red: 0.62, green: 0.77, blue: 1.00),
                          .white,
                          Color(red: 0.44, green: 0.55, blue: 1.00)],
                dust: 170,
                dustSpeed: 14,
                burst: 28,
                burstSpeed: 175,
                footer: "E V E R B L O O M",
                gradientText: false,
                streak: 16,
                pulse: true
            )
        case .paper:
            return SplashTheme(
                bg: [Color(red: 0.96, green: 0.95, blue: 0.90),
                     Color(red: 0.94, green: 0.91, blue: 0.85),
                     Color(red: 0.89, green: 0.85, blue: 0.77)],
                glowCenter: Color(red: 0.98, green: 0.96, blue: 0.91),
                text: Color(red: 0.07, green: 0.06, blue: 0.05),
                glow: Color(red: 0.27, green: 0.20, blue: 0.12),
                fontCandidates: ["KaitiSC-Regular", "STKaiti-SC-Regular", "Kaiti SC", "SongtiSC-Regular"],
                fontSize: 62,
                palette: [Color(red: 0.55, green: 0.48, blue: 0.36),
                          Color(red: 0.36, green: 0.30, blue: 0.21)],
                dust: 85,
                dustSpeed: 5,
                burst: 12,
                burstSpeed: 90,
                footer: "M I N   Y A O",
                gradientText: false,
                streak: 0,
                pulse: false
            )
        case .meteor:
            return SplashTheme(
                bg: [Color(red: 0.06, green: 0.08, blue: 0.15),
                     Color(red: 0.03, green: 0.04, blue: 0.08),
                     Color(red: 0.012, green: 0.016, blue: 0.03)],
                glowCenter: Color(red: 0.08, green: 0.11, blue: 0.22),
                text: Color(red: 0.95, green: 0.96, blue: 1.00),
                glow: Color(red: 0.75, green: 0.84, blue: 1.00),
                fontCandidates: ["SongtiSC-Regular", "STSongti-SC-Regular", "Songti SC"],
                fontSize: 60,
                palette: [Color(red: 0.87, green: 0.91, blue: 1.00),
                          .white,
                          Color(red: 0.62, green: 0.71, blue: 1.00)],
                dust: 190,
                dustSpeed: 17,
                burst: 32,
                burstSpeed: 195,
                footer: "S T A R D U S T",
                gradientText: false,
                streak: 22,
                pulse: false
            )
        }
    }
}

struct SplashTheme {
    var bg: [Color]
    var glowCenter: Color
    var text: Color
    var glow: Color
    var fontCandidates: [String]   // PostScript 名候选，逐个尝试
    var fontSize: CGFloat
    var palette: [Color]
    var dust: Int
    var dustSpeed: CGFloat
    var burst: Int
    var burstSpeed: CGFloat
    var footer: String
    var gradientText: Bool
    var streak: CGFloat    // 粒子拖尾长度（0 = 无拖尾）
    var pulse: Bool        // 文字呼吸辉光

    /// 构建字体：按候选 PostScript 名逐个探测，取第一个真实存在的字面
    func font(size: CGFloat) -> Font {
        SplashFontStore.font(candidates: fontCandidates, size: size)
    }
}

/// 字体解析缓存：UIFont(name:size:) 在每帧 × 每字上调用代价很高，
/// 命中缓存后不再重复探测，也不会因字体缺失而崩
private enum SplashFontStore {
    private static var cache: [String: Font] = [:]
    private static let lock = NSLock()

    static func font(candidates: [String], size: CGFloat) -> Font {
        let key = candidates.joined(separator: "|") + "#" + String(Int(size.rounded()))
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[key] { return cached }

        let resolved: Font
        if let name = candidates.first(where: { UIFont(name: $0, size: size) != nil }) {
            resolved = Font.custom(name, size: size)
        } else {
            let serif = candidates.contains { $0.contains("Songti") || $0.contains("Kaiti") }
            resolved = Font.system(size: size, weight: .regular, design: serif ? .serif : .default)
        }
        cache[key] = resolved
        return resolved
    }
}

// MARK: - 列定义

struct SplashColumn: Identifiable {
    let id: Int
    let text: String
    let x: CGFloat       // 水平位置（占屏宽比）
    let top: CGFloat     // 列首字顶部（占屏高比）
    let delay: Double    // 起播延迟（秒）
}

// MARK: - 粒子场

struct Dust {
    var x: CGFloat
    var y: CGFloat
    var r: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var phase: CGFloat
    var twinkle: CGFloat
    var alpha: CGFloat
    var color: Color
}

struct Spark {
    var x: CGFloat
    var y: CGFloat
    var px: CGFloat      // 上一帧位置，用于拖尾
    var py: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var r: CGFloat
    var life: CGFloat
    var decay: CGFloat
    var color: Color
}

/// 每列起播时从列尾向列首升起的光柱
struct Beam {
    var x: CGFloat
    var y0: CGFloat      // 起点（列尾）
    var y1: CGFloat      // 终点（列首）
    var t: CGFloat
    var dur: CGFloat
    var alive: Bool
}

final class ParticleField: ObservableObject {
    var dust: [Dust] = []
    var sparks: [Spark] = []
    var beams: [Beam] = []
    /// 动画已收尾，时间线任务据此提前退出，避免在视图销毁后继续跑
    var finished = false
    private(set) var size: CGSize = .zero
    private(set) var elapsed: TimeInterval = 0
    private var theme: SplashTheme = SplashSkin.active.theme

    func configure(size: CGSize, theme: SplashTheme) {
        guard size.width > 1 else { return }
        self.theme = theme
        guard size != self.size else { return }
        self.size = size
        dust.removeAll()
        let count = Int(CGFloat(theme.dust) * min(1.6, max(0.78, size.width / 390)))
        for _ in 0..<count {
            dust.append(Dust(
                x: .random(in: 0...size.width),
                y: .random(in: 0...size.height),
                r: .random(in: 0.5...1.9),
                vx: .random(in: -3.5...3.5),
                vy: -CGFloat.random(in: 2...max(3, theme.dustSpeed)),
                phase: .random(in: 0...(2 * .pi)),
                twinkle: .random(in: 0.4...1.4),
                alpha: .random(in: 0.12...0.60),
                color: theme.palette.randomElement() ?? .white
            ))
        }
    }

    /// 按真实时间推进，避免 Canvas 重复绘制导致速度翻倍
    func advance(to now: TimeInterval) {
        let dt = min(0.05, max(0.0, now - elapsed))
        elapsed = now
        guard dt > 0 else { return }
        step(dt: CGFloat(dt))
    }

    func step(dt: CGFloat) {
        for i in dust.indices {
            dust[i].x += dust[i].vx * dt
            dust[i].y += dust[i].vy * dt
            if dust[i].y < -20 {
                dust[i].y = size.height + 12
                dust[i].x = .random(in: 0...max(1, size.width))
            }
            if dust[i].x < -20 { dust[i].x = size.width + 12 }
            if dust[i].x > size.width + 20 { dust[i].x = -12 }
        }
        for i in sparks.indices {
            sparks[i].px = sparks[i].x
            sparks[i].py = sparks[i].y
            sparks[i].x += sparks[i].vx * dt
            sparks[i].y += sparks[i].vy * dt
            sparks[i].vy += 26 * dt
            sparks[i].vx *= 0.985
            sparks[i].vy *= 0.985
            sparks[i].life -= sparks[i].decay * dt * 60
        }
        for i in beams.indices {
            beams[i].t += dt * 1000
            if beams[i].t >= beams[i].dur { beams[i].alive = false }
        }
        beams.removeAll { !$0.alive }
        sparks.removeAll { $0.life <= 0 }
    }

    /// 列升起光柱：从列尾向列首扫过
    func beam(x: CGFloat, from y0: CGFloat, to y1: CGFloat, duration: CGFloat) {
        guard size.width > 1 else { return }
        beams.append(Beam(x: x, y0: y0, y1: y1, t: 0, dur: max(1, duration), alive: true))
    }

    func burst(at p: CGPoint, count: Int, speed: CGFloat, upward: CGFloat = 0) {
        guard size.width > 1 else { return }
        for _ in 0..<count {
            let ang = CGFloat.random(in: 0...(2 * .pi))
            let sp = CGFloat.random(in: 0.25...1) * speed
            sparks.append(Spark(
                x: p.x, y: p.y,
                px: p.x, py: p.y,
                vx: cos(ang) * sp,
                vy: sin(ang) * sp - upward,
                r: .random(in: 0.7...2.6),
                life: 1,
                decay: .random(in: 0.012...0.030),
                color: theme.palette.randomElement() ?? .white
            ))
        }
    }

    func clear() {
        sparks.removeAll()
        beams.removeAll()
        elapsed = 0
    }
}

// MARK: - 启动页

struct SplashView: View {
    var onFinish: () -> Void

    // 显式构造器：结构体含大量私有存储属性，显式声明可避免跨文件构造被降级
    init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
    }

    // 主题只求值一次（原来写成计算属性，会让每个字每帧重新构造整套 Color 数组）
    private let theme: SplashTheme = SplashSkin.active.theme

    // 三列文案：左 / 中 / 右，高度错落（非齐平）
    private let columns: [SplashColumn] = [
        SplashColumn(id: 0, text: "喜爱民谣", x: 0.275, top: 0.190, delay: 0.45),
        SplashColumn(id: 1, text: "今生戴花", x: 0.500, top: 0.320, delay: 1.35),
        SplashColumn(id: 2, text: "世世漂亮", x: 0.725, top: 0.155, delay: 2.15)
    ]

    private let charStagger: Double = 0.105
    private let footerDelay: Double = 3.05
    private let endDelay: Double = 4.05

    // 用 StateObject 持有引用类型，view 重建时粒子场不会被重置
    @StateObject private var field = ParticleField()
    @State private var revealed: Set<Int> = []
    @State private var footerOn = false
    @State private var exiting = false
    @State private var startAt = Date()
    @State private var pulseLevel: CGFloat = 1
    /// 时间线只允许启动一次（onAppear 与尺寸回调可能错序，尤其在 iOS 15 上）
    @State private var kicked = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack {
                backgroundView

                particlesView()

                columnsView(w: w, h: h)

                footerStack
            }
            .opacity(exiting ? 0 : 1)
            .scaleEffect(exiting ? 1.05 : 1)
            .contentShape(Rectangle())
            .onTapGesture { finish() }
            .onAppear {
                kick(geo.size)
            }
            .onChange(of: geo.size) { newSize in
                field.configure(size: newSize, theme: theme)
                kick(newSize)
            }
        }
        .ignoresSafeArea()
        .background(Color.black)
    }

    /// 拿到有效尺寸后才真正开跑：尺寸为 0 时先挂起，等 onChange 补一次
    private func kick(_ size: CGSize) {
        field.configure(size: size, theme: theme)
        guard !kicked, size.width > 1, size.height > 1 else { return }
        kicked = true
        if theme.pulse {
            pulseLevel = 1
            withAnimation(.easeInOut(duration: 1.7).repeatForever(autoreverses: true)) {
                pulseLevel = 1.24
            }
        }
        start()
    }

    // MARK: 背景

    private var backgroundView: some View {
        ZStack {
            LinearGradient(colors: theme.bg, startPoint: .top, endPoint: .bottom)

            RadialGradient(
                colors: [theme.glowCenter.opacity(0.95), theme.glowCenter.opacity(0.0)],
                center: UnitPoint(x: 0.5, y: 0.12),
                startRadius: 0,
                endRadius: 520
            )

            RadialGradient(
                colors: [Color.black.opacity(0.0),
                         Color.black.opacity(0.30),
                         Color.black.opacity(0.72)],
                center: .center,
                startRadius: 160,
                endRadius: 620
            )
        }
        .ignoresSafeArea()
    }

    // MARK: 粒子

    private func particlesView() -> some View {
        TimelineView(.animation) { timeline in
            Canvas(opaque: false, rendersAsynchronously: false) { ctx, _ in
                let now = timeline.date.timeIntervalSince(startAt)
                field.advance(to: now)
                drawParticles(ctx)
            }
        }
        .allowsHitTesting(false)
    }

    private func drawParticles(_ context: GraphicsContext) {
        var ctx = context
        ctx.blendMode = .plusLighter
        let t = CGFloat(field.elapsed)

        for d in field.dust {
            let sway = sin(t * 1.3 * d.twinkle + d.phase) * 2.4
            let tw = 0.55 + 0.45 * sin(t * 2.6 * d.twinkle + d.phase)
            ctx.opacity = Double(d.alpha * tw)
            ctx.fill(
                Path(ellipseIn: CGRect(x: d.x + sway - d.r, y: d.y - d.r,
                                       width: d.r * 2, height: d.r * 2)),
                with: .color(d.color)
            )
            if d.r > 1.5 {
                ctx.opacity = Double(d.alpha * tw * 0.16)
                let halo = d.r * 8.4
                ctx.fill(
                    Path(ellipseIn: CGRect(x: d.x + sway - halo / 2, y: d.y - halo / 2,
                                           width: halo, height: halo)),
                    with: .color(d.color)
                )
            }
        }

        // 列升起光柱：一道亮头从列尾向列首扫过，尾部带渐隐
        for b in field.beams {
            let k = min(1, b.t / b.dur)
            let head = b.y0 + (b.y1 - b.y0) * k
            var path = Path()
            path.move(to: CGPoint(x: b.x, y: b.y0))
            path.addLine(to: CGPoint(x: b.x, y: head))
            ctx.opacity = Double((1 - k * 0.55) * 0.55)
            ctx.stroke(
                path,
                with: .linearGradient(
                    Gradient(colors: [theme.glow.opacity(0.0),
                                      theme.glow.opacity(0.10),
                                      theme.glow.opacity(0.55)]),
                    startPoint: CGPoint(x: b.x, y: b.y0),
                    endPoint: CGPoint(x: b.x, y: head)
                ),
                style: StrokeStyle(lineWidth: 2.4, lineCap: .round)
            )
            ctx.opacity = Double((1 - k) * 0.9)
            ctx.fill(
                Path(ellipseIn: CGRect(x: b.x - 2, y: head - 2, width: 4, height: 4)),
                with: .color(.white)
            )
        }

        for s in field.sparks {
            // 拖尾：上一帧到当前帧画一条渐隐线段
            if theme.streak > 0 {
                let dx = s.x - s.px
                let dy = s.y - s.py
                let len = (dx * dx + dy * dy).squareRoot()
                if len > 0.2 {
                    let k = min(theme.streak, len)
                    let tx = s.x - dx / len * k
                    let ty = s.y - dy / len * k
                    var path = Path()
                    path.move(to: CGPoint(x: tx, y: ty))
                    path.addLine(to: CGPoint(x: s.x, y: s.y))
                    ctx.opacity = Double(s.life * 0.55)
                    ctx.stroke(
                        path,
                        with: .color(s.color),
                        style: StrokeStyle(lineWidth: s.r * 1.5 * s.life, lineCap: .round)
                    )
                }
            }
            ctx.opacity = Double(s.life * 0.9)
            ctx.fill(
                Path(ellipseIn: CGRect(x: s.x - s.r * s.life, y: s.y - s.r * s.life,
                                       width: s.r * 2 * s.life, height: s.r * 2 * s.life)),
                with: .color(s.color)
            )
            ctx.opacity = Double(s.life * 0.13)
            let halo = s.r * 10 * s.life
            ctx.fill(
                Path(ellipseIn: CGRect(x: s.x - halo / 2, y: s.y - halo / 2,
                                       width: halo, height: halo)),
                with: .color(s.color)
            )
        }
    }

    // MARK: 三列文字

    private func columnsView(w: CGFloat, h: CGFloat) -> some View {
        let fs = min(theme.fontSize, w * 0.150)
        let lineH = fs * 1.16
        let gap = lineH * 0.16

        return ZStack {
            ForEach(columns) { col in
                let total = CGFloat(col.text.count) * lineH + CGFloat(max(0, col.text.count - 1)) * gap
                VStack(spacing: gap) {
                    ForEach(0..<col.text.count, id: \.self) { i in
                        charView(
                            char: char(of: col.text, at: i),
                            fs: fs,
                            idx: col.id * 10 + i
                        )
                        .frame(height: lineH)
                    }
                }
                .position(x: w * col.x, y: h * col.top + total / 2)
            }
        }
    }

    private func char(of text: String, at index: Int) -> String {
        let chars = Array(text)
        guard index >= 0 && index < chars.count else { return "" }
        return String(chars[index])
    }

    @ViewBuilder
    private func charView(char: String, fs: CGFloat, idx: Int) -> some View {
        let on = revealed.contains(idx)
        // 统一先算成 Double，避免 CGFloat / Double 隐式转换在旧编译器上出错
        let lv = Double(pulseLevel)
        let glowA: Double = on ? (theme.pulse ? 0.55 * lv : 0.55) : 0.0
        let glowB: Double = on ? (theme.pulse ? 0.26 * lv : 0.26) : 0.0
        let bright: Double = (theme.pulse && on) ? (lv - 1) * 0.28 : 0.0

        Group {
            if theme.gradientText {
                // iOS 15 安全写法：solid 文字 + 渐变 mask 覆盖，
                // 不用 Text.foregroundStyle(ShapeStyle)（该重载 iOS 17 才有）
                ZStack {
                    Text(char)
                        .font(theme.font(size: fs))
                        .foregroundColor(theme.text)
                    LinearGradient(
                        colors: [Color(red: 1.00, green: 0.98, blue: 0.94),
                                 Color(red: 0.91, green: 0.84, blue: 0.65),
                                 Color(red: 0.72, green: 0.59, blue: 0.35),
                                 Color(red: 0.95, green: 0.90, blue: 0.77)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .mask(
                        Text(char)
                            .font(theme.font(size: fs))
                    )
                }
            } else {
                Text(char)
                    .font(theme.font(size: fs))
                    .foregroundColor(theme.text)
            }
        }
        .shadow(color: theme.glow.opacity(glowA), radius: on ? 16 : 0)
        .shadow(color: theme.glow.opacity(glowB), radius: on ? 46 : 0)
        .opacity(on ? 1 : 0)
        .offset(y: on ? 0 : 20)
        .scaleEffect(on ? 1 : 0.94)
        .blur(radius: on ? 0 : 9)
        .brightness(bright)
        .animation(.spring(response: 0.62, dampingFraction: 0.78), value: on)
    }

    // MARK: 页脚

    private var footerStack: some View {
        VStack {
            Spacer()
            // 不用 .kerning（该修饰器在旧 SDK 上可用性标注不一致），
            // 字间距直接写在文案里，全系统版本渲染一致
            Text(theme.footer)
                .font(.system(size: 10, weight: .regular))
                .foregroundColor(theme.text.opacity(0.42))
                .opacity(footerOn ? 1 : 0)
                .offset(y: footerOn ? 0 : 8)
                .padding(.bottom, 68)
        }
    }

    // MARK: 时间线

    private func start() {
        revealed = []
        footerOn = false
        exiting = false
        field.finished = false
        startAt = Date()
        field.clear()

        Task { @MainActor in
            guard await pause(0.12), !field.finished else { return }

            field.burst(
                at: CGPoint(x: field.size.width / 2, y: field.size.height * 0.52),
                count: 52,
                speed: theme.burstSpeed * 1.2
            )

            var previousDelay: Double = 0
            for col in columns {
                let wait = col.delay - previousDelay
                previousDelay = col.delay
                guard await pause(wait), !exiting, !field.finished else { return }
                // 空列直接跳过，避免下面 count-1 取到 -1
                guard !col.text.isEmpty else { continue }

                // 整列升起光柱：从列尾扫向列首
                let first = point(of: col, char: 0)
                let last = point(of: col, char: max(0, col.text.count - 1))
                field.beam(
                    x: first.x,
                    from: last.y + 30,
                    to: first.y - 26,
                    duration: CGFloat(col.text.count) * 160 + 700
                )

                for i in 0..<col.text.count {
                    guard !exiting, !field.finished else { return }
                    revealed.insert(col.id * 10 + i)
                    field.burst(at: point(of: col, char: i), count: theme.burst,
                                speed: theme.burstSpeed, upward: 12)
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.45)
                    guard await pause(charStagger) else { return }
                }
            }

            guard !exiting, !field.finished else { return }
            // 用真实末列字数算，避免文案改长后节奏错位
            let lastCount = Double(columns.last?.text.count ?? 0)
            let used = (columns.last?.delay ?? 0) + max(0, lastCount - 1) * charStagger
            guard await pause(footerDelay - used), !exiting, !field.finished else { return }

            for col in columns {
                for i in 0..<col.text.count {
                    field.burst(at: point(of: col, char: i), count: 8,
                                speed: theme.burstSpeed * 0.9, upward: 20)
                }
            }
            withAnimation(.easeOut(duration: 0.9)) { footerOn = true }

            guard await pause(endDelay - footerDelay) else { return }
            finish()
        }
    }

    /// 安全等待：负数 / 超大值一律夹住，绝不因 UInt64(负 Double) 触发 trap 闪退
    @discardableResult
    private func pause(_ seconds: Double) async -> Bool {
        guard seconds > 0 else { return !Task.isCancelled }
        let clamped = min(seconds, 30)
        try? await Task.sleep(nanoseconds: UInt64(clamped * 1_000_000_000))
        return !Task.isCancelled
    }

    private func point(of col: SplashColumn, char index: Int) -> CGPoint {
        let size = field.size
        guard size.width > 1, size.height > 1 else { return .zero }
        let fs = min(theme.fontSize, size.width * 0.150)
        let lineH = fs * 1.16
        let gap = lineH * 0.16
        return CGPoint(
            x: size.width * col.x,
            y: size.height * col.top + CGFloat(index) * (lineH + gap) + lineH / 2
        )
    }

    private func finish() {
        guard !exiting else { return }
        field.finished = true
        withAnimation(.easeInOut(duration: 0.62)) { exiting = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.66) { onFinish() }
    }
}
