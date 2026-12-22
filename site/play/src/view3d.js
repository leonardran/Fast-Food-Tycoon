window.FF = window.FF || {};

FF.view3d = (function () {
  'use strict';

  function sub(a, b) { return [a[0] - b[0], a[1] - b[1], a[2] - b[2]]; }
  function dot(a, b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }
  function cross(a, b) {
    return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
  }
  function norm(a) {
    const l = Math.sqrt(dot(a, a)) || 1;
    return [a[0] / l, a[1] / l, a[2] / l];
  }

  function makeCamera(eye, target, fovDeg, w, h) {
    const dir = norm(sub(target, eye));
    let right = cross(dir, [0, 1, 0]);
    if (dot(right, right) < 0.000001) right = [1, 0, 0];
    right = norm(right);
    const up = cross(right, dir);
    return {
      eye: eye,
      dir: dir,
      right: right,
      up: up,
      f: (w / 2) / Math.tan(fovDeg * Math.PI / 360),
      cx: w / 2,
      cy: h / 2,
      near: 0.16,
      w: w,
      h: h
    };
  }

  function depth(cam, p) {
    const v = sub(p, cam.eye);
    return dot(v, cam.dir);
  }

  function project(cam, p) {
    const v = sub(p, cam.eye);
    const z = dot(v, cam.dir);
    if (z <= cam.near) return null;
    const k = cam.f / z;
    return {
      x: cam.cx + dot(v, cam.right) * k,
      y: cam.cy - dot(v, cam.up) * k,
      z: z,
      s: k
    };
  }

  function clipNear(cam, pts) {
    const out = [];
    const n = pts.length;
    for (let i = 0; i < n; i++) {
      const a = pts[i];
      const b = pts[(i + 1) % n];
      const az = depth(cam, a) - cam.near;
      const bz = depth(cam, b) - cam.near;
      const aIn = az >= 0;
      const bIn = bz >= 0;
      if (aIn) out.push(a);
      if (aIn !== bIn) {
        const t = az / (az - bz);
        out.push([
          a[0] + (b[0] - a[0]) * t,
          a[1] + (b[1] - a[1]) * t,
          a[2] + (b[2] - a[2]) * t
        ]);
      }
    }
    return out;
  }

  function path3d(ctx, cam, pts) {
    const clipped = clipNear(cam, pts);
    if (clipped.length < 3) return false;
    ctx.beginPath();
    for (let i = 0; i < clipped.length; i++) {
      const p = project(cam, clipped[i]);
      if (!p) return false;
      if (i === 0) ctx.moveTo(p.x, p.y);
      else ctx.lineTo(p.x, p.y);
    }
    ctx.closePath();
    return true;
  }

  function fill3d(ctx, cam, pts, fill) {
    if (!path3d(ctx, cam, pts)) return;
    ctx.fillStyle = fill;
    ctx.fill();
  }

  function outline3d(ctx, cam, pts, color, width) {
    if (!path3d(ctx, cam, pts)) return;
    ctx.strokeStyle = color;
    ctx.lineWidth = width || 1;
    ctx.stroke();
  }

  function line3d(ctx, cam, a, b, color, width) {
    const pa = project(cam, a);
    const pb = project(cam, b);
    if (!pa || !pb) return;
    ctx.strokeStyle = color;
    ctx.lineWidth = width || 1;
    ctx.beginPath();
    ctx.moveTo(pa.x, pa.y);
    ctx.lineTo(pb.x, pb.y);
    ctx.stroke();
  }

  function box3d(ctx, cam, b, pal) {
    const faces = [
      {
        n: [0, 1, 0],
        p: [[b.x0, b.y1, b.z0], [b.x1, b.y1, b.z0], [b.x1, b.y1, b.z1], [b.x0, b.y1, b.z1]],
        c: pal.top
      },
      {
        n: [0, 0, 1],
        p: [[b.x0, b.y0, b.z1], [b.x1, b.y0, b.z1], [b.x1, b.y1, b.z1], [b.x0, b.y1, b.z1]],
        c: pal.front
      },
      {
        n: [0, 0, -1],
        p: [[b.x1, b.y0, b.z0], [b.x0, b.y0, b.z0], [b.x0, b.y1, b.z0], [b.x1, b.y1, b.z0]],
        c: pal.back || pal.side
      },
      {
        n: [1, 0, 0],
        p: [[b.x1, b.y0, b.z1], [b.x1, b.y0, b.z0], [b.x1, b.y1, b.z0], [b.x1, b.y1, b.z1]],
        c: pal.right || pal.side
      },
      {
        n: [-1, 0, 0],
        p: [[b.x0, b.y0, b.z0], [b.x0, b.y0, b.z1], [b.x0, b.y1, b.z1], [b.x0, b.y1, b.z0]],
        c: pal.left || pal.side
      }
    ];

    for (let i = 0; i < faces.length; i++) {
      const f = faces[i];
      if (dot(f.n, sub(cam.eye, f.p[0])) <= 0) continue;
      fill3d(ctx, cam, f.p, f.c);
    }
  }

  function text3d(ctx, cam, p, text, color, sizeWorld, align, baseline, weight) {
    const sp = project(cam, p);
    if (!sp) return;
    const px = Math.max(7, sizeWorld * sp.s);
    ctx.font = (weight || 800) + ' ' + Math.round(px) + 'px ui-rounded, system-ui, sans-serif';
    ctx.fillStyle = color;
    ctx.textAlign = align || 'center';
    ctx.textBaseline = baseline || 'middle';
    ctx.fillText(text, sp.x, sp.y);
  }

  function bounds3d(cam, pts) {
    let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
    for (let i = 0; i < pts.length; i++) {
      const p = project(cam, pts[i]);
      if (!p) continue;
      if (p.x < x0) x0 = p.x;
      if (p.x > x1) x1 = p.x;
      if (p.y < y0) y0 = p.y;
      if (p.y > y1) y1 = p.y;
    }
    if (x0 === Infinity) return null;
    return { x0: x0, y0: y0, x1: x1, y1: y1 };
  }

  return {
    makeCamera: makeCamera,
    project: project,
    depth: depth,
    clipNear: clipNear,
    fill3d: fill3d,
    outline3d: outline3d,
    line3d: line3d,
    box3d: box3d,
    text3d: text3d,
    bounds3d: bounds3d
  };
})();
