/* ============================================================
   竖列粒子启动动画引擎  ·  4 套皮肤共用
   用法：页面里先设置 window.VARIANT = {...}，再加载本文件
   ============================================================ */
(function () {
  const C = window.VARIANT || {};
  const CFG = Object.assign({
    bg: "radial-gradient(120% 90% at 50% 0%, #141420 0%, #08080c 55%, #040407 100%)",
    textColor: "#f3ece0",
    glow: "rgba(232,215,168,0.55)",
    font: '"Songti SC","Noto Serif SC","Source Han Serif SC","SimSun",serif',
    weight: 600,
    fontSize: 62,
    tracking: 8,
    cols: [
      { text: "喜爱民谣", top: 16, delay: 600 },
      { text: "今生戴花", top: 30, delay: 1750 },
      { text: "世世漂亮", top: 10, delay: 2850 }
    ],
    palette: ["#e8d7a8", "#fff6e2", "#c9a86a", "#8ea7ff"],
    dustCount: 150,
    dustSpeed: 0.22,
    burstCount: 26,
    burstSpeed: 2.6,
    trail: 0,
    grain: true,
    footer: "Q U S H U I Y I N",
    footerDelay: 4200,
    charge: true,
    vignette: 1
  }, C);

  const stage = document.getElementById("stage");
  const colWrap = document.getElementById("cols");
  const bgCanvas = document.getElementById("bgCanvas");
  const fxCanvas = document.getElementById("fxCanvas");
  const foot = document.getElementById("foot");

  stage.style.background = CFG.bg;
  document.documentElement.style.setProperty("--font", CFG.font);
  document.documentElement.style.setProperty("--weight", CFG.weight);
  document.documentElement.style.setProperty("--fsize", CFG.fontSize + "px");
  document.documentElement.style.setProperty("--tracking", CFG.tracking + "px");
  document.documentElement.style.setProperty("--tcolor", CFG.textColor);
  document.documentElement.style.setProperty("--tglow", CFG.glow);
  if (CFG.vignette) {
    const v = document.createElement("div");
    v.className = "vignette";
    stage.appendChild(v);
  }

  const W = () => stage.clientWidth;
  const H = () => stage.clientHeight;

  function fit(c) {
    const dpr = Math.min(window.devicePixelRatio || 1, 3);
    c.width = Math.floor(stage.clientWidth * dpr);
    c.height = Math.floor(stage.clientHeight * dpr);
    c.style.width = stage.clientWidth + "px";
    c.style.height = stage.clientHeight + "px";
    const ctx = c.getContext("2d");
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    return ctx;
  }

  let bgCtx = fit(bgCanvas);
  let fxCtx = fit(fxCanvas);

  /* ---------------- 字列构建 ---------------- */
  const charNodes = [];   // {el, col, index, x, y, revealed}
  colWrap.innerHTML = "";

  CFG.cols.forEach((col, ci) => {
    const colEl = document.createElement("div");
    colEl.className = "col";
    const xs = CFG.cols.map(c => (c.x === undefined ? 50 : c.x));
    colEl.style.left = (xs[ci] === undefined ? 50 : xs[ci]) + "%";
    colEl.style.top = col.top + "px";
    Array.from(col.text).forEach((ch, i) => {
      const span = document.createElement("span");
      span.className = "ch";
      span.textContent = ch;
      span.style.transitionDelay = i * 0.16 + "s";
      colEl.appendChild(span);
      charNodes.push({ el: span, col: ci, index: i, delay: col.delay + i * 160, revealed: false });
    });
    colWrap.appendChild(colEl);
  });

  function measure() {
    charNodes.forEach(n => {
      const r = n.el.getBoundingClientRect();
      const s = stage.getBoundingClientRect();
      n.x = r.left - s.left + r.width / 2;
      n.y = r.top - s.top + r.height / 2;
    });
  }
  measure();
  window.addEventListener("resize", () => {
    bgCtx = fit(bgCanvas); fxCtx = fit(fxCanvas); measure(); buildDust();
  });

  /* ---------------- 粒子 ---------------- */
  const dust = [];
  function rnd(a, b) { return a + Math.random() * (b - a); }
  function pick(arr) { return arr[(Math.random() * arr.length) | 0]; }

  function buildDust() {
    dust.length = 0;
    const n = Math.round(CFG.dustCount * Math.min(1.6, Math.max(0.75, W() / 390)));
    for (let i = 0; i < n; i++) {
      dust.push({
        x: rnd(0, W()),
        y: rnd(0, H()),
        r: rnd(0.5, 1.9),
        vy: -rnd(0.06, CFG.dustSpeed),
        vx: rnd(-0.09, 0.09),
        a: rnd(0.12, 0.62),
        ph: rnd(0, Math.PI * 2),
        sp: rnd(0.4, 1.4),
        c: pick(CFG.palette)
      });
    }
  }
  buildDust();

  const burst = []; // 迸发碎片
  function emit(x, y, count, spread, speed) {
    for (let i = 0; i < count; i++) {
      const ang = rnd(0, Math.PI * 2);
      const sp = rnd(0.3, 1) * (speed || CFG.burstSpeed);
      burst.push({
        x, y,
        vx: Math.cos(ang) * sp,
        vy: Math.sin(ang) * sp - rnd(0, 0.9),
        r: rnd(0.7, 2.6),
        life: 1,
        decay: rnd(0.008, 0.021),
        c: pick(CFG.palette)
      });
    }
  }

  /* 每列文字的升起光柱 */
  const beams = [];
  function emitBeam(colIndex, nodes) {
    const top = nodes[0], bot = nodes[nodes.length - 1];
    beams.push({
      x: top.x,
      y0: bot.y + 30,
      y1: top.y - 26,
      t: 0,
      dur: 1300 + nodes.length * 160,
      alive: true
    });
  }

  /* ---------------- 时间线 ---------------- */
  let startTime = 0;
  let timers = [];
  let revealedCols = new Set();

  function revealChar(n) {
    if (n.revealed) return;
    n.revealed = true;
    n.el.classList.add("on");
    emit(n.x, n.y, CFG.burstCount, 0, CFG.burstSpeed);
    if (CFG.charge) emit(n.x, n.y + 6, 8, 0, 0.9);
  }

  function runTimeline() {
    timers.forEach(clearTimeout); timers = [];
    charNodes.forEach(n => { n.revealed = false; n.el.classList.remove("on"); });
    burst.length = 0; beams.length = 0; revealedCols.clear();
    foot.classList.remove("on");

    startTime = performance.now();
    // 开场中心迸发
    timers.push(setTimeout(() => emit(W() / 2, H() * 0.52, 60, 0, 3.2), 120));

    CFG.cols.forEach((col, ci) => {
      const nodes = charNodes.filter(n => n.col === ci);
      timers.push(setTimeout(() => {
        nodes.forEach((n, i) => {
          timers.push(setTimeout(() => revealChar(n), i * 160));
        });
        emitBeam(ci, nodes);
      }, col.delay));
    });

    // 收束：整体一次大绽放
    timers.push(setTimeout(() => {
      charNodes.forEach(n => emit(n.x, n.y, 10, 0, 2.2));
      timers.push(setTimeout(() => foot.classList.add("on"), 520));
    }, CFG.footerDelay));
  }

  /* ---------------- 渲染循环 ---------------- */
  function frame(now) {
    const t = now - startTime;

    /* 底层：浮尘 */
    bgCtx.clearRect(0, 0, W(), H());
    bgCtx.globalCompositeOperation = "lighter";
    for (const p of dust) {
      p.x += p.vx; p.y += p.vy;
      const sway = Math.sin(t * 0.0013 * p.sp + p.ph) * 0.35;
      if (p.y < -20) { p.y = H() + 12; p.x = rnd(0, W()); }
      if (p.x < -20) p.x = W() + 12;
      if (p.x > W() + 20) p.x = -12;
      const tw = 0.55 + 0.45 * Math.sin(t * 0.0026 * p.sp + p.ph);
      bgCtx.globalAlpha = p.a * tw;
      bgCtx.fillStyle = p.c;
      bgCtx.beginPath();
      bgCtx.arc(p.x + sway, p.y, p.r, 0, Math.PI * 2);
      bgCtx.fill();
      if (p.r > 1.5) {
        bgCtx.globalAlpha = p.a * tw * 0.16;
        bgCtx.beginPath();
        bgCtx.arc(p.x + sway, p.y, p.r * 4.2, 0, Math.PI * 2);
        bgCtx.fill();
      }
    }

    /* 上层：光柱 + 迸发 */
    if (CFG.trail > 0) {
      // 用 destination-out 做残影衰减，保持画布透明，不遮挡 DOM 文字
      fxCtx.globalCompositeOperation = "destination-out";
      fxCtx.fillStyle = "rgba(0,0,0," + CFG.trail + ")";
      fxCtx.fillRect(0, 0, W(), H());
    } else {
      fxCtx.clearRect(0, 0, W(), H());
    }
    fxCtx.globalCompositeOperation = "lighter";

    for (const b of beams) {
      if (!b.alive) continue;
      b.t += 16;
      const k = Math.min(1, b.t / b.dur);
      const head = b.y0 + (b.y1 - b.y0) * k;
      const g = fxCtx.createLinearGradient(b.x, b.y0, b.x, head);
      g.addColorStop(0, "rgba(255,255,255,0)");
      g.addColorStop(0.72, CFG.glow.replace(/[\d.]+\)$/, "0.10)"));
      g.addColorStop(1, CFG.glow.replace(/[\d.]+\)$/, "0.55)"));
      fxCtx.globalAlpha = 1 - k * 0.55;
      fxCtx.fillStyle = g;
      fxCtx.fillRect(b.x - 1.2, head, 2.4, b.y0 - head);
      fxCtx.globalAlpha = (1 - k) * 0.9;
      fxCtx.fillStyle = "#fff";
      fxCtx.beginPath();
      fxCtx.arc(b.x, head, 1.9, 0, Math.PI * 2);
      fxCtx.fill();
      if (k >= 1) b.alive = false;
    }

    for (let i = burst.length - 1; i >= 0; i--) {
      const p = burst[i];
      p.x += p.vx; p.y += p.vy;
      p.vy += 0.014; p.vx *= 0.985; p.vy *= 0.985;
      p.life -= p.decay;
      if (p.life <= 0) { burst.splice(i, 1); continue; }
      fxCtx.globalAlpha = p.life * 0.9;
      fxCtx.fillStyle = p.c;
      fxCtx.beginPath();
      fxCtx.arc(p.x, p.y, p.r * p.life, 0, Math.PI * 2);
      fxCtx.fill();
      fxCtx.globalAlpha = p.life * 0.13;
      fxCtx.beginPath();
      fxCtx.arc(p.x, p.y, p.r * 5 * p.life, 0, Math.PI * 2);
      fxCtx.fill();
    }

    fxCtx.globalAlpha = 1;
    requestAnimationFrame(frame);
  }
  requestAnimationFrame(frame);

  /* ---------------- 尾款 + 纸张颗粒 ---------------- */
  if (CFG.footer) foot.textContent = CFG.footer;
  if (CFG.grain) stage.classList.add("grain");

  /* ---------------- 交互：点击任意处重播 ---------------- */
  stage.addEventListener("click", runTimeline);
  window.__replay = runTimeline;

  runTimeline();
})();
