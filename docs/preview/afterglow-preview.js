/* Afterglow — visual preview of the Flutter widget in
   frontend/lib/core/motion/afterglow.dart.
 *
 * This is not the app. It is the same sweep, drawn with the same numbers
 * (1100ms of travel inside a 2s light, the same exponential front, 7px grain cells,
 * warm/rose/blue band) on a canvas, so the effect can be judged in a browser
 * before a Flutter build is cut. The screen it draws is a mock of the loan
 * balance card and the POS receipt dialog, using the app's real palette.
 */
(function () {
  'use strict';

  // ---------------------------------------------------------------- constants
  var TOTAL = 2000;
  var SWEEP = 1100;
  var BAND = 0.17;
  var CELL = 7;
  var GLINT = 820;
  var GLINT_STEP = 40;

  var WARM = '#ffb347';
  var ROSE = '#ff4f8b';
  var BLUE = '#3d8bff';

  var reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  var dark = false;

  // The front leaves fast and keeps slowing: two thirds of the distance in the
  // first 320ms, the rest over the following 800ms, so the dissolve has time to
  // read instead of flashing past.
  function frontAt(p) {
    var t = Math.min(1, p / (SWEEP / TOTAL));
    return 1.14 * (1 - Math.exp(-3.2 * t));
  }

  function envelopeAt(p) {
    var rise = Math.min(1, p / 0.05);
    var fall = Math.max(0, Math.min(1, (0.86 - p) / 0.30));
    return Math.max(0, Math.min(1, rise * fall));
  }

  function noise(x, y) {
    var h = (x * 374761393 + y * 668265263) | 0;
    h = (h ^ (h >> 13)) * 1274126177;
    h = h ^ (h >> 16);
    return (h & 0x7fffffff) / 0x7fffffff;
  }

  function roundRect(ctx, x, y, w, h, r) {
    var radius = Math.min(r, w / 2, h / 2);
    ctx.beginPath();
    ctx.moveTo(x + radius, y);
    ctx.arcTo(x + w, y, x + w, y + h, radius);
    ctx.arcTo(x + w, y + h, x, y + h, radius);
    ctx.arcTo(x, y + h, x, y, radius);
    ctx.arcTo(x, y, x + w, y, radius);
    ctx.closePath();
  }

  function palette() {
    return dark
      ? {
          card: '#0b1220',
          border: '#22304a',
          ink: '#e8eefb',
          muted: '#93a4bf',
          box: '#111a2c',
          track: '#1b2942',
          brand: '#5b9efa',
          green: '#34d399',
          red: '#fb7185',
          chip: '#13233d'
        }
      : {
          card: '#ffffff',
          border: '#e2e8f0',
          ink: '#0d1b34',
          muted: '#68758c',
          box: '#f8fafc',
          track: '#e9f2ff',
          brand: '#1b6ef3',
          green: '#12b76a',
          red: '#f43f5e',
          chip: '#f1f5f9'
        };
  }

  // ------------------------------------------------------------------- paints
  function text(ctx, value, x, y, font, color, align, capture, key, store) {
    ctx.font = font;
    ctx.fillStyle = color;
    ctx.textAlign = align || 'left';
    ctx.textBaseline = 'alphabetic';
    ctx.fillText(value, x, y);
    if (capture && store) {
      var width = ctx.measureText(value).width;
      var left = align === 'right' ? x - width : align === 'center' ? x - width / 2 : x;
      var size = parseFloat(/(\d+(\.\d+)?)px/.exec(font)[1]);
      store[key] = {
        left: left,
        top: y - size,
        width: width,
        height: size * 1.35,
        value: value,
        font: font,
        color: color
      };
    }
  }

  function metricBox(ctx, x, y, w, h, label, value, color, store, key) {
    var c = palette();
    roundRect(ctx, x, y, w, h, 12);
    ctx.fillStyle = c.box;
    ctx.fill();
    ctx.strokeStyle = c.border;
    ctx.lineWidth = 1;
    ctx.stroke();
    text(ctx, label, x + 10, y + 17, '500 10.5px system-ui, -apple-system, "Segoe UI", Roboto, sans-serif', c.muted);
    text(
      ctx,
      value,
      x + 10,
      y + 35,
      '800 13px system-ui, -apple-system, "Segoe UI", Roboto, sans-serif',
      color,
      'left',
      true,
      key,
      store
    );
  }

  function drawLoanCard(ctx, w, h, state, store) {
    var c = palette();
    ctx.clearRect(0, 0, w, h);

    // the card itself
    roundRect(ctx, 0.5, 0.5, w - 1, h - 1, 20);
    ctx.fillStyle = c.card;
    ctx.fill();
    ctx.strokeStyle = c.border;
    ctx.lineWidth = 1;
    ctx.stroke();

    var pad = 16;
    var inner = w - pad * 2;

    text(
      ctx,
      'Repayment Status & Balance',
      pad,
      pad + 14,
      '800 13.5px system-ui, -apple-system, "Segoe UI", Roboto, sans-serif',
      c.ink
    );
    text(
      ctx,
      state.percent + '% Repaid',
      w - pad,
      pad + 14,
      '800 12.5px system-ui, -apple-system, "Segoe UI", Roboto, sans-serif',
      c.brand,
      'right',
      true,
      'percent',
      store
    );

    // progress track
    var trackY = pad + 26;
    roundRect(ctx, pad, trackY, inner, 8, 4);
    ctx.fillStyle = c.track;
    ctx.fill();
    var filled = Math.max(0, Math.min(1, state.percent / 100)) * inner;
    if (filled > 0) {
      roundRect(ctx, pad, trackY, filled, 8, 4);
      ctx.fillStyle = c.brand;
      ctx.fill();
    }

    var gridTop = trackY + 22;
    var gap = 8;
    var boxW = (inner - gap) / 2;
    var boxH = 52;
    metricBox(ctx, pad, gridTop, boxW, boxH, 'Total Loan Price', state.price, c.ink);
    metricBox(ctx, pad + boxW + gap, gridTop, boxW, boxH, 'Initial Deposit', state.deposit, c.green);
    metricBox(ctx, pad, gridTop + boxH + gap, boxW, boxH, 'Total Repaid', state.repaid, c.brand, store, 'repaid');
    metricBox(
      ctx,
      pad + boxW + gap,
      gridTop + boxH + gap,
      boxW,
      boxH,
      'Remaining Balance',
      state.remaining,
      c.red,
      store,
      'remaining'
    );

    // weekly due strip
    var stripY = gridTop + (boxH + gap) * 2 + 10;
    roundRect(ctx, pad, stripY, inner, 34, 12);
    ctx.fillStyle = c.box;
    ctx.fill();
    ctx.strokeStyle = c.border;
    ctx.stroke();
    text(
      ctx,
      'Weekly Due',
      pad + 12,
      stripY + 21,
      '600 11.5px system-ui, -apple-system, "Segoe UI", Roboto, sans-serif',
      c.muted
    );
    text(
      ctx,
      'TZS 120,000 / week (Jumatatu)',
      w - pad - 12,
      stripY + 21,
      '800 11.5px system-ui, -apple-system, "Segoe UI", Roboto, sans-serif',
      c.brand,
      'right'
    );

    // the button the light leaves from
    var buttonY = stripY + 44;
    roundRect(ctx, pad, buttonY, inner, 42, 14);
    ctx.fillStyle = c.brand;
    ctx.fill();
    text(
      ctx,
      'Rekodi Malipo · TZS 120,000',
      w / 2,
      buttonY + 26,
      '800 13px system-ui, -apple-system, "Segoe UI", Roboto, sans-serif',
      '#ffffff',
      'center'
    );

  }

  function drawReceiptCard(ctx, w, h, state, store) {
    var c = palette();
    ctx.clearRect(0, 0, w, h);

    roundRect(ctx, 0.5, 0.5, w - 1, h - 1, 24);
    ctx.fillStyle = c.card;
    ctx.fill();
    ctx.strokeStyle = c.border;
    ctx.lineWidth = 1;
    ctx.stroke();

    var cx = w / 2;

    // the check mark bed
    ctx.beginPath();
    ctx.arc(cx, 62, 32, 0, Math.PI * 2);
    ctx.fillStyle = dark ? '#10331f' : '#e7f8f0';
    ctx.fill();
    ctx.strokeStyle = c.green;
    ctx.lineWidth = 3.5;
    ctx.lineCap = 'round';
    ctx.beginPath();
    ctx.moveTo(cx - 13, 63);
    ctx.lineTo(cx - 4, 72);
    ctx.lineTo(cx + 14, 52);
    ctx.stroke();

    text(
      ctx,
      'Mauzo yamekamilika',
      cx,
      122,
      '800 17px system-ui, -apple-system, "Segoe UI", Roboto, sans-serif',
      c.ink,
      'center'
    );
    text(
      ctx,
      'Malipo ya TZS ' + state.amount + ' kwa M-Pesa yamekamilika.',
      cx,
      144,
      '500 11.5px system-ui, -apple-system, "Segoe UI", Roboto, sans-serif',
      c.muted,
      'center'
    );

    roundRect(ctx, 24, 162, w - 48, 62, 10);
    ctx.fillStyle = c.chip;
    ctx.fill();
    text(
      ctx,
      'Receipt ID: ' + state.receipt,
      cx,
      186,
      '800 12px system-ui, -apple-system, "Segoe UI", Roboto, sans-serif',
      c.ink,
      'center',
      true,
      'receipt',
      store
    );
    text(
      ctx,
      'Handset IMEI: ' + state.imei,
      cx,
      204,
      '600 10.5px system-ui, -apple-system, "Segoe UI", Roboto, sans-serif',
      c.muted,
      'center'
    );

    roundRect(ctx, 24, 240, w - 48, 42, 12);
    ctx.fillStyle = c.brand;
    ctx.fill();
    text(
      ctx,
      'Chapisha risiti',
      cx,
      266,
      '800 12.5px system-ui, -apple-system, "Segoe UI", Roboto, sans-serif',
      '#ffffff',
      'center'
    );
    return {};
  }

  // ------------------------------------------------------------------- engine
  function Afterglow(canvas, draw, before, after, radius) {
    this.canvas = canvas;
    this.radius = radius || 20;
    this.draw = draw;
    this.before = before;
    this.after = after;
    this.state = Object.assign({}, before);
    this.store = {};
    this.running = false;
    this.raf = 0;
    this.setup();
  }

  Afterglow.prototype.setup = function () {
    var dpr = Math.min(window.devicePixelRatio || 1, 2);
    this.dpr = dpr;
    // Logical size is fixed and the CSS scales the bitmap, so the drawing code
    // never has to re-measure and the type never lands on a fractional pixel.
    this.w = 348;
    this.h = 296;
    this.canvas.width = Math.round(this.w * dpr);
    this.canvas.height = Math.round(this.h * dpr);
    this.ctx = this.canvas.getContext('2d');
    this.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    this.draw(this.ctx, this.w, this.h, this.state, this.store);
  };

  Afterglow.prototype.paint = function (ctx, state) {
    ctx.save();
    ctx.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);
    this.draw(ctx, this.w, this.h, state, {});
    ctx.restore();
  };

  Afterglow.prototype.offscreen = function () {
    var c = document.createElement('canvas');
    c.width = Math.round(this.w * this.dpr);
    c.height = Math.round(this.h * this.dpr);
    return c;
  };

  Afterglow.prototype.play = function (origin) {
    if (this.running) {
      cancelAnimationFrame(this.raf);
      this.running = false;
    }
    var self = this;

    if (reducedMotion) {
      this.state = Object.assign({}, this.after);
      this.draw(this.ctx, this.w, this.h, this.state, this.store);
      this.startedAt = null;
      return;
    }

    // The copy of the old content, taken before the update.
    var old = this.offscreen();
    var oldCtx = old.getContext('2d');
    this.paint(oldCtx, this.before);

    // The update lands immediately, under the copy.
    this.state = Object.assign({}, this.after);
    this.draw(this.ctx, this.w, this.h, this.state, this.store);

    var layer = this.offscreen();
    var layerCtx = layer.getContext('2d');
    var start = performance.now();
    var startPoint = origin || { x: 0.5, y: 1 };
    var glintStart = {};

    this.running = true;

    function frame(now) {
      var p = Math.min(1, (now - start) / TOTAL);
      self.ctx.setTransform(self.dpr, 0, 0, self.dpr, 0, 0);
      self.draw(self.ctx, self.w, self.h, self.state, self.store);

      var front = frontAt(p);
      var geo = geometry(self.w, self.h, startPoint);

      // 1. the old content, punched away behind the front
      if (p < SWEEP / TOTAL + 0.02) {
        layerCtx.setTransform(self.dpr, 0, 0, self.dpr, 0, 0);
        layerCtx.clearRect(0, 0, self.w, self.h);
        layerCtx.drawImage(old, 0, 0, self.w, self.h);
        layerCtx.globalCompositeOperation = 'destination-out';
        punchSolid(layerCtx, self.w, self.h, geo, Math.max(0, front - BAND));
        punchGrain(layerCtx, self.w, self.h, geo, front);
        layerCtx.globalCompositeOperation = 'source-over';
        self.ctx.drawImage(layer, 0, 0, self.w, self.h);
      }

      // 2. the light
      paintLight(self.ctx, self.w, self.h, geo, front, envelopeAt(p), p, self.radius);

      // 3. the glint on what changed
      var glintKeys = Object.keys(self.store);
      for (var i = 0; i < glintKeys.length; i++) {
        var key = glintKeys[i];
        var box = self.store[key];
        var distance = geo.distance(box.left + box.width / 2, box.top + box.height / 2);
        var delay = Math.round(Math.max(0, Math.min(1, distance)) * 4) * GLINT_STEP;
        if (glintStart[key] === undefined) glintStart[key] = start + p * TOTAL + delay;
        var g = (now - glintStart[key]) / GLINT;
        if (g > 0 && g < 1) paintGlint(self.ctx, box, g);
      }

      if (p < 1) {
        self.raf = requestAnimationFrame(frame);
      } else {
        self.running = false;
        self.draw(self.ctx, self.w, self.h, self.state, self.store);
      }
    }

    this.raf = requestAnimationFrame(frame);
  };

  // ---------------------------------------------------------------- geometry
  function geometry(w, h, origin) {
    var ox = origin.x * w;
    var oy = origin.y * h;
    var maxR = Math.max(
      Math.hypot(ox, oy),
      Math.hypot(w - ox, oy),
      Math.hypot(ox, h - oy),
      Math.hypot(w - ox, h - oy)
    );
    // A press in the middle of the card reads as a ring; a press near an edge
    // reads as a horizon from that edge, which is what the Flutter widget does
    // with its explicit origins.
    var radial = ox > w * 0.12 && ox < w * 0.88 && oy > h * 0.12 && oy < h * 0.88;
    return {
      ox: ox,
      oy: oy,
      maxR: Math.max(1, maxR),
      radial: radial,
      distance: function (x, y) {
        if (radial) {
          return Math.hypot(x - ox, y - oy) / Math.max(1, maxR);
        }
        return (h - y) / h;
      }
    };
  }

  function punchSolid(ctx, w, h, geo, reach) {
    if (reach <= 0) return;
    if (geo.radial) {
      ctx.beginPath();
      ctx.arc(geo.ox, geo.oy, reach * geo.maxR, 0, Math.PI * 2);
      ctx.fill();
      return;
    }
    ctx.fillRect(0, h * (1 - reach), w, h * reach);
  }

  function punchGrain(ctx, w, h, geo, front) {
    var from = Math.max(0, front - BAND);
    var top;
    var bottom;
    if (geo.radial) {
      var radius = Math.min(1.14, front) * geo.maxR;
      top = geo.oy - radius;
      bottom = geo.oy + radius;
    } else {
      top = h * (1 - Math.min(1.14, front));
      bottom = h * (1 - from);
    }
    var firstRow = Math.floor(Math.max(0, top) / CELL);
    var lastRow = Math.ceil(Math.min(h, bottom) / CELL);
    var firstCol = 0;
    var lastCol = Math.ceil(w / CELL);

    for (var row = firstRow; row <= lastRow; row++) {
      for (var col = firstCol; col <= lastCol; col++) {
        var x = col * CELL;
        var y = row * CELL;
        if (!geo.radial && (y < top - CELL || y > bottom + CELL)) continue;
        var along = (front - geo.distance(x + CELL / 2, y + CELL / 2)) / BAND;
        if (along <= 0 || along >= 1) continue;
        if (noise(col, row) < along) ctx.fillRect(x, y, CELL + 0.5, CELL + 0.5);
      }
    }
  }

  function colorWithAlpha(hex, alpha) {
    var n = parseInt(hex.slice(1), 16);
    var r = (n >> 16) & 255;
    var g = (n >> 8) & 255;
    var b = n & 255;
    return 'rgba(' + r + ',' + g + ',' + b + ',' + Math.max(0, Math.min(1, alpha)) + ')';
  }

  function paintLight(ctx, w, h, geo, front, envelope, p, radius) {
    if (envelope <= 0.002) return;
    ctx.save();
    // The light takes the element's own shape: it must not square off the
    // rounded corners of the card it is running through.
    roundRect(ctx, 0, 0, w, h, radius);
    ctx.clip();
    ctx.globalCompositeOperation = dark ? 'lighter' : 'source-over';

    // A ring is a band seen end-on, so it is narrower than a horizon; both
    // are measured back from the front so the white line always lands on it.
    var behind = geo.radial ? 0.18 : 0.28;
    var ahead = geo.radial ? 0.09 : 0.12;
    var from = Math.max(0, front - behind);
    var to = Math.min(1.2, front + ahead);
    var span = Math.max(0.0001, to - from);
    // Where each colour sits, as a distance along the sweep. Every offset is
    // measured from the front, so the white line cannot drift off it.
    var edges = [from, front - 0.6 * behind, front - 0.2 * behind, front, front + 0.35 * ahead, to];
    var stops = edges.map(function (edge) {
      return Math.max(0, Math.min(1, (edge - from) / span));
    });
    var gradient;
    var ringStops;
    if (geo.radial) {
      // A ring is measured from its centre, so the stops are the distances
      // themselves.
      ringStops = edges.map(function (edge) {
        return Math.max(0, Math.min(1, edge));
      });
      gradient = ctx.createRadialGradient(geo.ox, geo.oy, 0, geo.ox, geo.oy, geo.maxR);
    } else {
      // An upward horizon: the gradient runs from the distance already passed
      // to the distance still ahead, which is the top of the card.
      gradient = ctx.createLinearGradient(0, h * (1 - from), 0, h * (1 - to));
    }
    var gStops = geo.radial ? ringStops : stops;
    gradient.addColorStop(gStops[0], colorWithAlpha(BLUE, 0));
    gradient.addColorStop(gStops[1], colorWithAlpha(BLUE, 0.22 * envelope));
    gradient.addColorStop(gStops[2], colorWithAlpha(ROSE, 0.45 * envelope));
    gradient.addColorStop(gStops[3], 'rgba(255,255,255,' + 0.9 * envelope + ')');
    gradient.addColorStop(gStops[4], colorWithAlpha(WARM, 0.38 * envelope));
    gradient.addColorStop(1, colorWithAlpha(WARM, 0));
    ctx.fillStyle = gradient;
    ctx.fillRect(0, 0, w, h);

    // the white-hot front
    ctx.save();
    ctx.filter = 'blur(7px)';
    ctx.strokeStyle = 'rgba(255,255,255,' + 0.55 * envelope + ')';
    ctx.lineWidth = 3;
    ctx.beginPath();
    if (geo.radial) {
      ctx.arc(geo.ox, geo.oy, Math.min(1.14, front) * geo.maxR, 0, Math.PI * 2);
    } else {
      var y = h * (1 - Math.min(1.14, front));
      ctx.moveTo(0, y);
      ctx.lineTo(w, y);
    }
    ctx.stroke();
    ctx.restore();

    // dust in the wake
    for (var i = 0; i < 34; i++) {
      var x = noise(i, 7) * w;
      var y2 = noise(i, 13) * h;
      var since = front - geo.distance(x, y2);
      if (since <= 0 || since > 0.4) continue;
      var life = 1 - since / 0.4;
      var twinkle = 0.55 + 0.45 * Math.sin(p * 9 + i * 1.7);
      var alpha = Math.max(0, Math.min(1, envelope * life * twinkle * (dark ? 0.9 : 0.5)));
      if (alpha <= 0.01) continue;
      ctx.fillStyle = colorWithAlpha(i % 2 === 0 ? WARM : BLUE, alpha);
      ctx.beginPath();
      ctx.arc(x, y2, 0.7 + noise(i, 29) * 1.5, 0, Math.PI * 2);
      ctx.fill();
    }

    ctx.restore();

    // the element's edge, lit as the front reaches it
    var reach = Math.max(0, Math.min(1, (front - 0.3) / 0.75));
    var edgeAlpha = Math.max(0, Math.min(1, 0.5 * envelope * reach));
    if (edgeAlpha > 0.004) {
      ctx.save();
      ctx.globalCompositeOperation = dark ? 'lighter' : 'source-over';
      ctx.strokeStyle = colorWithAlpha(ROSE, edgeAlpha);
      ctx.lineWidth = 1.4;
      ctx.filter = 'blur(2.5px)';
      roundRect(ctx, 1, 1, w - 2, h - 2, Math.max(1, radius - 1));
      ctx.stroke();
      ctx.restore();
    }
  }

  function paintGlint(ctx, box, t) {
    var progress = t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2;
    var envelope = Math.sin(Math.PI * t);
    if (envelope <= 0.01) return;

    var pad = 6;
    var w = Math.ceil(box.width + pad * 2);
    var h = Math.ceil(box.height + pad * 2);
    if (w <= 0 || h <= 0) return;

    var scratch = document.createElement('canvas');
    scratch.width = w;
    scratch.height = h;
    var sctx = scratch.getContext('2d');
    sctx.font = box.font;
    sctx.textBaseline = 'alphabetic';
    sctx.fillStyle = box.color;
    sctx.fillText(box.value, pad, pad + (box.height * 0.75));

    sctx.globalCompositeOperation = 'source-atop';
    var gradient = sctx.createLinearGradient(0, 0, w, 0);
    var band = 0.42;
    var front = -band + (1 + band * 2) * progress;
    var raw = [
      front - band,
      front - band * 0.55,
      front - band * 0.12,
      front + band * 0.18,
      front + band
    ];
    var previous = 0;
    var stops = raw.map(function (stop) {
      var value = Math.max(previous, Math.min(1, stop));
      previous = value;
      return value;
    });
    gradient.addColorStop(stops[0], colorWithAlpha(BLUE, 0));
    gradient.addColorStop(stops[1], colorWithAlpha(BLUE, 0.72 * envelope));
    gradient.addColorStop(stops[2], colorWithAlpha(ROSE, 0.9 * envelope));
    gradient.addColorStop(stops[3], colorWithAlpha(WARM, 0.85 * envelope));
    gradient.addColorStop(stops[4], colorWithAlpha(WARM, 0));
    sctx.fillStyle = gradient;
    sctx.fillRect(0, 0, w, h);

    ctx.drawImage(scratch, box.left - pad, box.top - pad);
  }

  // -------------------------------------------------------------------- page
  var loanBefore = {
    price: 'TZS 1,800,000',
    deposit: 'TZS 560,000',
    repaid: 'TZS 680,000',
    remaining: 'TZS 1,120,000',
    percent: 42
  };
  var loanAfter = {
    price: 'TZS 1,800,000',
    deposit: 'TZS 560,000',
    repaid: 'TZS 800,000',
    remaining: 'TZS 1,000,000',
    percent: 52
  };
  var receipt = {
    amount: '685,000',
    receipt: 'RCP-TZ-48213',
    imei: '356938035643809'
  };

  var loanCanvas = document.getElementById('loan-card');
  var receiptCanvas = document.getElementById('receipt-card');
  var loan = new Afterglow(loanCanvas, drawLoanCard, loanBefore, loanAfter, 20);
  var receiptDemo = new Afterglow(receiptCanvas, drawReceiptCard, receipt, receipt, 24);
  // The receipt is a reveal: the old and the new content are the same, so the
  // dissolve is invisible and only the light and the glint show.
  receiptDemo.play({ x: 0.5, y: 0.5 });

  loanCanvas.addEventListener('click', function (event) {
    var rect = loanCanvas.getBoundingClientRect();
    loan.play({
      x: (event.clientX - rect.left) / rect.width,
      y: (event.clientY - rect.top) / rect.height
    });
  });

  document.getElementById('replay-loan').addEventListener('click', function () {
    loan.play({ x: 0.5, y: 1 });
  });
  document.getElementById('replay-receipt').addEventListener('click', function () {
    receiptDemo.play({ x: 0.5, y: 0.5 });
  });

  var reducedToggle = document.getElementById('reduced');
  reducedToggle.checked = reducedMotion;
  reducedToggle.addEventListener('change', function () {
    reducedMotion = reducedToggle.checked;
  });

  var darkToggle = document.getElementById('dark');
  darkToggle.addEventListener('change', function () {
    dark = darkToggle.checked;
    document.body.classList.toggle('dark', dark);
    loan.setup();
    receiptDemo.setup();
  });

})();
