pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.modules.common

Item {
    id: root

    property color inkColor: Appearance.colors.colOnPrimary
    property color accentColor: Appearance.colors.colPrimary
    property color outlineColor: "transparent"
    property real outlineWidth: 0
    property bool active: true
    property string mode: "sleep" // "sleep" | "dance" | "paused"

    property real phase: 0

    // Weighty exponential deceleration inertia matching DesktopMusicWidget (no overshoot)
    readonly property var easeSwift: [0.08, 0.96, 0.18, 1.0, 1.0, 1.0]

    // Smooth blend weights so mood transitions glide seamlessly (zero snaps)
    property real danceWeight: root.mode === "dance" ? 1.0 : 0.0
    property real pauseWeight: root.mode === "paused" ? 1.0 : 0.0
    property real animSpeed: root.mode === "dance" ? 2.9 : (root.mode === "paused" ? 1.35 : 1.5)
    Behavior on danceWeight {
        NumberAnimation {
            duration: 580
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.easeSwift
        }
    }
    Behavior on pauseWeight {
        NumberAnimation {
            duration: 520
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.easeSwift
        }
    }
    Behavior on animSpeed {
        NumberAnimation {
            duration: 620
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.easeSwift
        }
    }

    // Vsync-locked frame driver (144 Hz on eDP-1) — only runs when visible & active
    FrameAnimation {
        running: root.active && root.visible
        onTriggered: {
            const dt = Math.min(0.05, Math.max(0.0, frameTime));
            root.phase = (root.phase + dt * root.animSpeed) % (Math.PI * 200);
        }
    }

    onPhaseChanged: mascotCanvas.requestPaint()
    onDanceWeightChanged: mascotCanvas.requestPaint()
    onPauseWeightChanged: mascotCanvas.requestPaint()
    onInkColorChanged: mascotCanvas.requestPaint()
    onAccentColorChanged: mascotCanvas.requestPaint()
    onOutlineColorChanged: mascotCanvas.requestPaint()
    onOutlineWidthChanged: mascotCanvas.requestPaint()
    onWidthChanged: mascotCanvas.requestPaint()
    onHeightChanged: mascotCanvas.requestPaint()

    Canvas {
        id: mascotCanvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative

        // Helper for Qt Quick Canvas (avoids HTML5 vs Qt ellipse signature mismatch)
        function drawOval(ctx, cx, cy, rx, ry) {
            ctx.save();
            ctx.translate(cx, cy);
            ctx.scale(rx, ry);
            ctx.beginPath();
            ctx.arc(0, 0, 1, 0, Math.PI * 2, false);
            ctx.restore();
        }

        onPaint: {
            const ctx = getContext("2d");
            const w = width;
            const h = height;
            if (w <= 0 || h <= 0) return;

            ctx.clearRect(0, 0, w, h);

            const s = Math.min(w, h) / 120.0;
            const t = root.phase;
            const dW = root.danceWeight;
            const pW = root.pauseWeight;
            const sW = Math.max(0, 1.0 - dW - pW);

            // Motion blended cleanly by active mood
            const sleepBob = Math.sin(t * 1.4) * 2.2 * s;
            const danceBob = -Math.abs(Math.sin(t * 2.2)) * 8.5 * s;
            const pauseBob = Math.sin(t * 1.1) * 1.2 * s;
            const bob = sleepBob * sW + danceBob * dW + pauseBob * pW;

            const sleepSquish = 1.0 + Math.sin(t * 1.4 - 0.6) * 0.022;
            const danceSquish = 1.0 + Math.cos(t * 4.4) * 0.065;
            const pauseSquish = 1.0 + Math.sin(t * 1.1) * 0.012;
            const squish = sleepSquish * sW + danceSquish * dW + pauseSquish * pW;

            const danceTilt = Math.sin(t * 2.2) * 0.14;
            const pauseTilt = 0.11 + Math.sin(t * 0.65) * 0.018;
            const tilt = danceTilt * dW + pauseTilt * pW;

            const sleepEarTwitch = Math.pow(Math.max(0, Math.sin(t * 0.85)), 16) * 0.14;
            const danceEarBounce = Math.abs(Math.sin(t * 2.2)) * 0.16;
            const pauseEarPerk = Math.sin(t * 0.7) * 0.04 + 0.03;
            const earTwitch = sleepEarTwitch * sW + danceEarBounce * dW + pauseEarPerk * pW;

            const ink = root.inkColor;
            const acc = root.accentColor;
            const hasOutline = root.outlineWidth > 0;
            const ol = root.outlineColor;
            const ow = root.outlineWidth;

            ctx.save();
            ctx.translate(w / 2, h / 2 + 12 * s + bob);
            ctx.rotate(tilt);
            ctx.scale(s * (2 - squish), s * squish);
            ctx.lineCap = "round";
            ctx.lineJoin = "round";

            // ── Headphone headband (behind ears & head) ──────────────────
            if (hasOutline) {
                ctx.beginPath();
                ctx.arc(0, -4, 34, Math.PI * 1.04, Math.PI * 1.96, false);
                ctx.strokeStyle = ol;
                ctx.lineWidth = 4.5 + ow * 1.6;
                ctx.globalAlpha = 0.90;
                ctx.stroke();
            }
            ctx.beginPath();
            ctx.arc(0, -4, 34, Math.PI * 1.04, Math.PI * 1.96, false);
            ctx.strokeStyle = ink;
            ctx.lineWidth = 4.5;
            ctx.globalAlpha = 0.95;
            ctx.stroke();

            // ── Left cat ear ─────────────────────────────────────────────
            ctx.save();
            ctx.translate(-18, -23);
            ctx.rotate(-0.28 - earTwitch);
            ctx.beginPath();
            ctx.moveTo(-10, 9);
            ctx.quadraticCurveTo(-3, -15, 0, -15);
            ctx.quadraticCurveTo(3, -15, 10, 6);
            ctx.closePath();
            ctx.fillStyle = ink;
            ctx.globalAlpha = 1.0;
            ctx.fill();
            if (hasOutline) {
                ctx.strokeStyle = ol;
                ctx.lineWidth = ow;
                ctx.stroke();
            }
            // Inner ear
            ctx.beginPath();
            ctx.moveTo(-5.5, 5);
            ctx.quadraticCurveTo(-1.2, -7, 0, -7);
            ctx.quadraticCurveTo(1.2, -7, 5, 3);
            ctx.closePath();
            ctx.fillStyle = acc;
            ctx.globalAlpha = 0.72;
            ctx.fill();
            ctx.restore();

            // ── Right cat ear ────────────────────────────────────────────
            ctx.save();
            ctx.translate(18, -23);
            ctx.rotate(0.28 + earTwitch * 0.35);
            ctx.beginPath();
            ctx.moveTo(-10, 6);
            ctx.quadraticCurveTo(-3, -15, 0, -15);
            ctx.quadraticCurveTo(3, -15, 10, 9);
            ctx.closePath();
            ctx.fillStyle = ink;
            ctx.globalAlpha = 1.0;
            ctx.fill();
            if (hasOutline) {
                ctx.strokeStyle = ol;
                ctx.lineWidth = ow;
                ctx.stroke();
            }
            // Inner ear
            ctx.beginPath();
            ctx.moveTo(-5, 3);
            ctx.quadraticCurveTo(-1.2, -7, 0, -7);
            ctx.quadraticCurveTo(1.2, -7, 5.5, 5);
            ctx.closePath();
            ctx.fillStyle = acc;
            ctx.globalAlpha = 0.72;
            ctx.fill();
            ctx.restore();

            // ── Chubby rounded cat head ──────────────────────────────────
            drawOval(ctx, 0, -1, 30, 24);
            ctx.fillStyle = ink;
            ctx.globalAlpha = 1.0;
            ctx.fill();
            if (hasOutline) {
                ctx.strokeStyle = ol;
                ctx.lineWidth = ow;
                ctx.stroke();
            }

            // ── Cute rounded headphone ear cups ──────────────────────────
            ctx.fillStyle = hasOutline ? ink : acc;
            ctx.strokeStyle = hasOutline ? ol : ink;
            ctx.lineWidth = hasOutline ? ow : 3;
            ctx.globalAlpha = 1.0;

            ctx.beginPath();
            ctx.roundedRect(-36, -12, 11, 20, 5.5, 5.5);
            ctx.fill();
            ctx.stroke();

            ctx.beginPath();
            ctx.roundedRect(25, -12, 11, 20, 5.5, 5.5);
            ctx.fill();
            ctx.stroke();

            // ── Eyes (smoothly cross-faded between all 3 moods — no snap at 0.5) ──
            ctx.strokeStyle = acc;
            ctx.fillStyle = acc;
            ctx.lineWidth = 2.8;

            if (sW > 0.02) {
                // Sleepy closed happy eyes (︶ ︶)
                ctx.globalAlpha = 0.95 * sW;
                ctx.beginPath();
                ctx.arc(-11, -3, 5.2, Math.PI * 0.14, Math.PI * 0.86, false);
                ctx.stroke();

                ctx.beginPath();
                ctx.arc(11, -3, 5.2, Math.PI * 0.14, Math.PI * 0.86, false);
                ctx.stroke();
            }

            if (dW > 0.02) {
                // Happy energetic dancing arcs (︵ ︵)
                ctx.globalAlpha = 0.95 * dW;
                ctx.beginPath();
                ctx.arc(-11, -1, 5.2, Math.PI * 1.14, Math.PI * 1.86, false);
                ctx.stroke();

                ctx.beginPath();
                ctx.arc(11, -1, 5.2, Math.PI * 1.14, Math.PI * 1.86, false);
                ctx.stroke();
            }

            if (pW > 0.02) {
                // Cute anime-styled curious eyes (layered iris, drifting pupil, thick upper lash, sparkle catchlights)
                const blink = (Math.sin(t * 0.9) > 0.965);
                const lookX = Math.sin(t * 0.55) * 1.15;
                const lookY = -0.35 + Math.cos(t * 0.42) * 0.4;

                // Subtle asymmetric curious brow arcs (left slightly higher = "huh?")
                ctx.strokeStyle = acc;
                ctx.lineWidth = 1.7;
                ctx.globalAlpha = 0.50 * pW;
                ctx.beginPath();
                ctx.arc(-11.5, -10.8, 4.3, Math.PI * 1.18, Math.PI * 1.82, false);
                ctx.stroke();
                ctx.beginPath();
                ctx.arc(11.5, -9.2, 4.1, Math.PI * 1.16, Math.PI * 1.80, false);
                ctx.stroke();

                ctx.globalAlpha = 0.98 * pW;
                if (blink) {
                    // Soft curved anime blink lid
                    ctx.strokeStyle = acc;
                    ctx.lineWidth = 2.6;
                    ctx.beginPath();
                    ctx.arc(-11.5, -2.5, 4.8, Math.PI * 0.16, Math.PI * 0.84, false);
                    ctx.stroke();
                    ctx.beginPath();
                    ctx.arc(11.5, -2.5, 4.8, Math.PI * 0.16, Math.PI * 0.84, false);
                    ctx.stroke();
                } else {
                    const eyeXs = [-11.5, 11.5];
                    for (let i = 0; i < 2; ++i) {
                        const ex = eyeXs[i];
                        const ey = -2.4;

                        // Outer soft anime eye shape (iris fill)
                        drawOval(ctx, ex, ey, 5.2, 5.9);
                        ctx.fillStyle = acc;
                        ctx.globalAlpha = 0.96 * pW;
                        ctx.fill();

                        // Soft glossy lower-iris gradient ring (subtle depth)
                        drawOval(ctx, ex, ey + 1.4, 3.8, 3.6);
                        ctx.fillStyle = ink;
                        ctx.globalAlpha = 0.18 * pW;
                        ctx.fill();

                        // Vertical-oval anime pupil tracking glance direction
                        drawOval(ctx, ex + lookX * 0.65, ey + 0.35 + lookY * 0.45, 2.55, 3.65);
                        ctx.fillStyle = ink;
                        ctx.globalAlpha = 0.98 * pW;
                        ctx.fill();

                        // Primary luminous top-right catchlight
                        drawOval(ctx, ex + 2.0 + lookX * 0.35, ey - 2.3 + lookY * 0.35, 1.8, 2.0);
                        ctx.fillStyle = "#ffffff";
                        ctx.globalAlpha = 0.95 * pW;
                        ctx.fill();

                        // Secondary tiny bottom-left sparkle catchlight
                        drawOval(ctx, ex - 2.1 + lookX * 0.25, ey + 2.2 + lookY * 0.25, 1.0, 1.0);
                        ctx.fillStyle = "#ffffff";
                        ctx.globalAlpha = 0.85 * pW;
                        ctx.fill();
                    }
                }
            }

            // ── Cute blush cheeks ────────────────────────────────────────
            const blushAlpha = 0.42 + dW * 0.30;
            drawOval(ctx, -19, 5, 4.4 + dW * 0.8, 2.4 + dW * 0.4);
            ctx.fillStyle = acc;
            ctx.globalAlpha = blushAlpha;
            ctx.fill();

            drawOval(ctx, 19, 5, 4.4 + dW * 0.8, 2.4 + dW * 0.4);
            ctx.fillStyle = acc;
            ctx.globalAlpha = blushAlpha;
            ctx.fill();

            // ── Mouth (smoothly cross-faded between ω and curious "o") ───
            ctx.strokeStyle = acc;
            ctx.lineWidth = 2.2;
            const smileW = Math.min(1.0, sW + dW);

            if (pW > 0.02) {
                ctx.globalAlpha = 0.92 * pW;
                drawOval(ctx, 0.4, 6.8, 2.1, 2.3);
                ctx.fillStyle = acc;
                ctx.fill();
            }
            if (smileW > 0.02) {
                ctx.globalAlpha = 0.92 * smileW;
                ctx.beginPath();
                ctx.arc(-3.0, 5.5, 3.0, 0.1, Math.PI * 0.94, false);
                ctx.stroke();
                ctx.beginPath();
                ctx.arc(3.0, 5.5, 3.0, 0.06, Math.PI * 0.9, false);
                ctx.stroke();
            }

            // ── Tiny paws (level when sleeping or paused; bouncing alternately when dancing) ──
            const leftPawY = 22 + (dW * Math.sin(t * 4.4) * 5.5);
            const rightPawY = 22 + (dW * -Math.sin(t * 4.4) * 5.5);
            const leftPawX = -11 - dW * 6.5;
            const rightPawX = 11 + dW * 6.5;

            drawOval(ctx, leftPawX, leftPawY, 6.8, 4.2);
            ctx.fillStyle = ink;
            ctx.globalAlpha = 1.0;
            ctx.fill();
            ctx.strokeStyle = hasOutline ? ol : acc;
            ctx.lineWidth = hasOutline ? ow : 1.2;
            ctx.globalAlpha = hasOutline ? 1.0 : 0.35;
            ctx.stroke();

            drawOval(ctx, rightPawX, rightPawY, 6.8, 4.2);
            ctx.fillStyle = ink;
            ctx.globalAlpha = 1.0;
            ctx.fill();
            ctx.strokeStyle = hasOutline ? ol : acc;
            ctx.lineWidth = hasOutline ? ow : 1.2;
            ctx.globalAlpha = hasOutline ? 1.0 : 0.35;
            ctx.stroke();

            ctx.restore();

            // ── Floating mood particles (smoothly cross-faded per mood) ──
            const particleSets = [
                {
                    weight: sW, speed: 0.42, sway: 4.5, rise: 30, baseAlpha: 0.78,
                    items: [
                        { char: "z", offset: 0.0, baseX: 29, size: 12 },
                        { char: "♪", offset: 2.1, baseX: -31, size: 14 },
                        { char: "z", offset: 4.2, baseX: 35, size: 10 }
                    ]
                },
                {
                    weight: dW, speed: 0.62, sway: 7.0, rise: 40, baseAlpha: 0.92,
                    items: [
                        { char: "♪", offset: 0.0, baseX: -34, size: 15 },
                        { char: "♫", offset: 2.1, baseX: 33, size: 15 },
                        { char: "✦", offset: 4.2, baseX: 28, size: 11 }
                    ]
                },
                {
                    weight: pW, speed: 0.30, sway: 4.0, rise: 30, baseAlpha: 0.86,
                    items: [
                        { char: "?", offset: 0.0, baseX: 30, size: 15 },
                        { char: "…", offset: 3.1, baseX: -30, size: 13 }
                    ]
                }
            ];

            ctx.textAlign = "center";
            ctx.textBaseline = "middle";
            for (let g = 0; g < particleSets.length; ++g) {
                const set = particleSets[g];
                if (set.weight <= 0.02) continue;
                for (let i = 0; i < set.items.length; ++i) {
                    const n = set.items[i];
                    const life = ((t * set.speed + n.offset) % (Math.PI * 2)) / (Math.PI * 2);
                    const fade = Math.sin(life * Math.PI);
                    if (fade <= 0.05) continue;
                    const nx = w / 2 + (n.baseX + Math.sin(life * Math.PI * 2 + i) * set.sway) * s;
                    const ny = h / 2 - (14 + life * set.rise) * s;
                    ctx.font = `700 ${Math.round(n.size * s)}px sans-serif`;
                    ctx.fillStyle = hasOutline ? ol : root.inkColor;
                    ctx.globalAlpha = fade * set.baseAlpha * set.weight;
                    ctx.fillText(n.char, nx, ny);
                }
            }
            ctx.globalAlpha = 1.0;
        }
    }
}
