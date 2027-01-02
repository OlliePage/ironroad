'use strict'
// Item surfaces are authored around a local centreline. Registration and both
// grips live in rig-config.json. The same transform is applied to the whole
// rigid weapon. Hanging ornaments are rotated back into portrait space.
function makeRig(config) {
  function gradients(tag) {
    const bars = {
      sail: '63462d c7a87a f9dfb4 e2b778 be9567 a37345 62422d 452e23 886042',
      silk: '32202e 704466 994e7c 512d51 40203d 93608a 472139',
      walnut: '210f09 b07a4d 945d34 774529 52351e 3d1e12 27150c 7f4a26',
      fire: 'e7440e f79516 ffba37 ff7708 d74400',
      light: 'ffcb26 fff184 fffff1 ffff9d',
      horn: '3a2927 e2c6a1 fff0ca f4d798 6b4b2f 442b1a f6d690',
      chalk: '402f20 f3e8d7 fffef9 dacdbb b4a38f 635448',
      barStock:
        '201d1b 394152 778aa3 bdcdd9 f4fbff e2effc 9baec3 7893aa 677d93 4b6176 37475b 2b3748 212935 161a22 10131d 302f37 59555a 19181d',
      cast: '2e271e c9bca8 827468 63574b 817267 564d48 48423e 3f3633 302725 251e1d 181516 39302f 100d0c',
      patina: 'c9b39a 988276 61534a 453731 362a26 362b27 181211 110f0d 483c35',
      shaft: '15141a 232432 3a5064 869db3 d8e7ec 819eb6 48627e 33455a 203043 182130 0c111c 09101d 445469',
      plate: '09090e 8b8891 4e4e58 24242d 45444b 2f2f35 212127 14141b 0f1118 08080c 171820 0e0c10',
      blue: '0b0e19 c8d7e0 526e90 293554 475779 23384a 16273a 0f1520 142034 182540 0f1020',
      edge: '453e39 f9dfbb c0ac91 787070 4c4a54 292737 877766 31231b',
      bronze: '623714 f3d08e c48643 8b4e27 764724 3f231a 2e1b14 b68048',
      leather: '2d170e be7540 935933 744222 442412 2c170d 160e09 3d2216',
      wood: '492714 cf9051 ffca75 b37033 8f4e24 67351b 45210e 5b2f12',
      blade: '1f202a a4adb0 f5edda 6f747f 353843 1e212a 585865 171419',
      face: '777374 343640 29292f 0e0e13 171820 0b0b11',
    }
    const hammered =
      '<pattern id="' +
      tag +
      'hammer" patternUnits="userSpaceOnUse" width="66" height="87">' +
      Array.from({ length: 40 }, (_, j) => {
        const u = (j * 53 + 7) % 66,
          v = (j * 257 + 7 * j * j + 23) % 87,
          l = 1 + (j % 4)
        return (
          '<path d="M' +
          u +
          ' ' +
          v +
          'l' +
          l +
          ' ' +
          -l * 0.45 +
          ' 2 3 -3 4 -4 -2Z" fill="' +
          (j % 5 === 0 ? '#f3d9bc2f' : '#10090754') +
          '"/><path d="M' +
          u +
          ' ' +
          (v + 4) +
          'l' +
          l +
          ' -1.4" stroke="#e8c8a43d" stroke-width="1.3"/>'
        )
      }).join('') +
      '</pattern>'
    return (
      '<defs><radialGradient id="' +
      tag +
      'orb" cx=".34" cy=".25" r=".8"><stop stop-color="#e5d8c5"/><stop offset=".25" stop-color="#897c75"/><stop offset=".69" stop-color="#343034"/><stop offset=".95" stop-color="#171418"/><stop offset="1" stop-color="#756254"/></radialGradient>' +
      hammered +
      Object.entries(bars)
        .map(([id, s]) => {
          let c = s.split(' ')
          return (
            '<linearGradient id="' +
            tag +
            id +
            '" x2="' +
            (id === 'face' ? 0.47 : 0) +
            '" y2="1">' +
            c.map((v, i) => '<stop offset="' + i / (c.length - 1) + '" stop-color="#' + v + '"/>').join('') +
            '</linearGradient>'
          )
        })
        .join('') +
      '</defs>'
    )
  }
  function metalwork(id, tag) {
    const r = config.two.weapons[id] || config.one.weapons[id],
      p = r.style,
      brass = p === 'blue' || p === 'star' || p === 'wheel',
      edge = brass ? 'bronze' : 'edge',
      iron = p === 'blue' || p === 'magnet' ? 'blue' : 'plate'
    const g = (k) => (!k ? 'none' : k[0] === '#' ? k : 'url(#' + tag + k + ')')
    const path = (d, f, s = '#160f0b', w = 2, more = '') =>
      '<path d="' +
      d +
      '" fill="' +
      (f ? g(f) : 'none') +
      '" stroke="' +
      g(s) +
      '" stroke-width="' +
      w +
      '" stroke-linejoin="round" ' +
      more +
      '/>'
    const line = (a, b, c, d, f, w) => path('M' + a + ' ' + b + 'L' + c + ' ' + d, null, f, w)
    const oval = (x, y, w, h, fill, s = '#111015', sw = 2, more = '') =>
      '<ellipse cx="' +
      x +
      '" cy="' +
      y +
      '" rx="' +
      w +
      '" ry="' +
      h +
      '" fill="' +
      (fill ? g(fill) : 'none') +
      '" stroke="' +
      g(s) +
      '" stroke-width="' +
      sw +
      '" ' +
      more +
      '/>'
    function rod(a, b, r, f) {
      return path(
        'M' +
          a +
          ' ' +
          -r +
          'H' +
          b +
          'a' +
          r * 0.31 +
          ' ' +
          r +
          ' 0 1 1 0 ' +
          2 * r +
          'H' +
          a +
          'a' +
          r * 0.31 +
          ' ' +
          r +
          ' 0 1 1 0 ' +
          -2 * r +
          'Z',
        f,
      )
    }
    const leather = (a, b, w) => {
      let s = rod(a, b, w, 'leather')
      for (let i = a + 10; i < b - 5; i += 17)
        s +=
          path('M' + i + ' ' + -w + ' q-14 ' + w + ' 0 ' + 2 * w, null, '#271308', 3) +
          path('M' + (i + 3) + ' ' + (-w + 3) + 'q-9 9 -6 22', null, '#e0a767', 2)
      return s
    }
    const stud = (x, y, f = 'edge') => oval(x, y, 4, 5, f, '#151116', 1.2)
    function disc(x, r, d, k) {
      let skew = r * 0.405,
        hammer = p === 'iron'
      let s = path(
        'M' + x + ' ' + -r + ' h' + d + ' a' + skew + ' ' + r + ' 0 0 1 0 ' + 2 * r + ' h-' + d + 'Z',
        hammer ? 'cast' : iron,
        '#0e0e12',
        3,
      )
      if (hammer)
        s += path(
          'M' + x + ' ' + -r + ' h' + d + ' a' + skew + ' ' + r + ' 0 0 1 0 ' + 2 * r + ' h-' + d + 'Z',
          'hammer',
          null,
        )
      s +=
        oval(x, 0, skew, r, hammer ? 'patina' : 'face', edge, 4) + oval(x, 0, skew - 3, r - 6, null, '#110e13', 2)
      s += path(
        'M' + (x + d * 0.33) + ' ' + (-r + 2) + 'a' + skew + ' ' + (r - 2) + ' 0 0 1 ' + skew + ' ' + (r - 2),
        null,
        '#eedbc873',
        2.6,
      )
      for (let j = 0; j < 41; j++) {
        const v = j * 3.883 + k * 0.21,
          t = 0.92 * Math.sin(v),
          z = x + Math.sqrt(1 - t * t) * skew + d * (0.15 + (0.67 * ((j * 47) % 53)) / 53)
        s += line(
          z,
          t * r,
          z + Math.sin(v) * 3.6,
          t * r + 1 + (j % 6),
          j % 3 ? '#02020863' : '#fff1da65',
          1.5 + (j % 3),
        )
      }
      if (hammer) s += oval(x, 0, skew - 2, r - 4, 'hammer', null)
      if (hammer && k === 0)
        s +=
          oval(x, 0, skew - 9, r - 21, null, '#160f0e', 7) +
          oval(x, 0, skew - 10, r - 24, null, 'edge', 2.8) +
          oval(x, 0, skew - 18, r - 45, null, '#150f0e', 5)
      if (k === 0 || brass || p === 'magnet') s += oval(x, 0, skew - 8, r - 18, null, edge, 5)
      if (p === 'star' || p === 'magnet')
        for (let j = 0; j < 9; j++)
          s += stud(x + (skew - 10) * Math.cos((j * 6.28) / 9), (r - 21) * Math.sin((j * 6.28) / 9))
      return s
    }
    const collar = (a, r) =>
      rod(a, a + 15, r, edge) +
      oval(a, 0, r * 0.39, r, 'face', edge, 3) +
      oval(a - 1, 0, r * 0.28, r * 0.73, iron, edge, 2)
    if (r.heading != null) {
      const [a, z] = r.shaft,
        rad = r.radius
      const band = (x, w, d, m = 'bronze') =>
        rod(x, x + w, d, m) +
        oval(x, 0, d * 0.31, d, null, '#21150f', 1.5) +
        oval(x + 2, 0, d * 0.31, d - 0.8, null, '#e4c6a260', 1.2)
      const knot = (x, y = 0) =>
        oval(x, y, 10, 6, 'bronze', '#482517', 2) + oval(x - 1, y, 4, 3, 'leather', '#3b1c10', 1)
      const fitted = (at, art) =>
        '<g transform="translate(' + at + ' 0) rotate(' + -r.heading + ')">' + art + '</g>'
      const point = (x, y, l) =>
        path('M' + x + ' ' + y + 'l' + -l / 2 + ' -' + l + ' ' + l + ' ' + l / 2 + 'Z', 'bronze', '#221312', 1.4)
      const wrap = (start, end, w) => leather(start, end, w) + band(start - 2, 6, w + 2) + band(end - 5, 5, w + 2)
      const metal = (outline, m = 'blade') => path(outline, m, '#191416', 3) + path(outline, 'hammer', null)
      const wood = (start, end, w) => {
        let h = rod(start, end, w, 'wood')
        for (let j = -3; j <= 3; j++) {
          const t = j * w * 0.24
          h += path(
            'M' +
              start +
              ' ' +
              t +
              'q' +
              (end - start) * 0.25 +
              ' ' +
              Math.sin(j * 1.74) * 4 +
              ' ' +
              (end - start) * 0.5 +
              ' 0t' +
              (end - start) * 0.5 +
              ' 0',
            null,
            j % 2 ? '#4e220f99' : '#ffdf9680',
            1,
          )
        }
        return h
      }
      const pommel = (m) =>
        oval(a, 0, 19, 23, m, '#211615', 2.5) + oval(a - 5, 0, 12, 19, 'face', m, 2.4) + stud(a - 6, 0, 'bronze')
      const ring = (x, y, w, d, m = 'edge') =>
        oval(x, y, w, d, null, '#170f0c', 12) +
        oval(x, y, w, d, null, m, 8) +
        oval(x, y, w - 2, d - 2, null, '#fff3d45e', 1)
      const tip = (t, w) =>
        path(
          'M' + t + ' ' + -w + 'H' + (z - w * 2.5) + 'L' + z + ' 0 ' + (z - w * 2.5) + ' ' + w + 'H' + t + 'Z',
          'blade',
          'edge',
          2,
        )
      let art = ''
      if (['pin', 'dirk', 'quarry', 'crown', 'ember', 'abbot'].includes(p)) {
        const fin = p === 'abbot' || p === 'pin',
          gold = ['crown', 'abbot', 'ember'].includes(p),
          metalType = gold ? 'bronze' : 'edge'
        const w = { pin: 11, dirk: 30, quarry: 51, abbot: 28, ember: 36, crown: 44 }[p],
          g = 83
        // Clear even the thickest gauntlet and keep the guard off the wrist.
        const clearance = 20
        art = wrap(a + 6, g + clearance + 3, rad) + (fin ? ring(a - 11, 0, 21, 21, metalType) : pommel(metalType))
        art += '<g transform="translate(' + clearance + ' 0)">'
        if (p === 'pin') {
          art += rod(g, z - 42, w, 'shaft') + tip(z - 46, w) + line(g, -5, z - 35, -5, '#fff4d9', 2)
        } else {
          const taper = p === 'quarry' ? 43 : p === 'dirk' ? 90 : p === 'abbot' ? 112 : 75
          const outline = 'M81 -' + w + ' H' + (z - taper) + ' L' + z + ' 0 ' + (z - taper) + ' ' + w + ' H81Z'
          const face = p === 'ember' ? '#374053' : p === 'crown' ? '#352328' : p === 'dirk' ? '#8d7360' : '#52606b'
          art +=
            path(outline, 'blade', '#22191a', 3) +
            path(
              'M87 -' +
                w * 0.65 +
                ' L' +
                (z - taper - 6) +
                ' -' +
                w * 0.65 +
                ' ' +
                (z - 8) +
                ' 0 ' +
                (z - taper - 6) +
                ' ' +
                w * 0.65 +
                'H87Z',
              face,
              null,
            )
          art +=
            path('M88 0H' + (z - 7) + 'L' + (z - taper - 7) + ' ' + w * 0.63 + 'H88Z', '#130f1b6f', null) +
            line(104, 0, z - 17, 0, '#fff4c58c', 1.8)
          if (p === 'crown' || p === 'dirk' || p === 'quarry') art += path(outline, 'hammer', null)
          if (p === 'ember' || p === 'crown') {
            const crack =
              p === 'crown'
                ? 'M98 2L161 -7 195 5 225 -5 255 12 304 -16 329 -6 357 -13 389 14 415 3 460 -9 501 -1'
                : 'M109 -26L440 -26 524 -2 M109 26L440 26 524 2'
            art +=
              path(crack, null, '#bf3d14a8', 9) +
              path(crack, null, '#ff8638', 3.6) +
              path(crack, null, '#ffeab0', 1.5)
            if (p === 'crown')
              art += path('M255 12l16 21 23 6 M389 14l12 28 M183 1l-11 -37 M304 -16l18 -23', null, '#f58238', 2)
          }
          if (p === 'abbot') art += path('M104 0L153 -8 411 -3 497 0 411 3 153 8Z', 'edge', '#251812', 1.2)
          if (p === 'quarry')
            for (let j = 0; j < 5; j++) art += line(156 + 64 * j, 27, 177 + 64 * j, 49, '#2c202266', 2)
        }
        const guard =
          p === 'crown'
            ? 'M67 -76 L115 -85 99 -52 124 -38 101 -22 133 0 101 22 124 38 99 52 115 85 67 76 Q89 0 67 -76Z'
            : p === 'pin'
              ? 'M72 -35Q88 -47 100 -34V34Q88 47 72 35Z'
              : 'M62 -66L91 -75Q105 -32 98 0Q105 32 91 75L62 66Q86 0 62 -66Z'
        art +=
          path(guard, metalType, '#201614', 3) +
          oval(87, 0, 17, 20, metalType, '#211517', 2) +
          oval(87, 0, 10, 13, p === 'ember' ? '#fb7228' : p === 'abbot' ? '#438775' : 'face', '#160e0e', 2) +
          stud(84, -3, metalType)
        if (p === 'abbot' || p === 'crown') for (const t of [-56, -36, 36, 56]) art += stud(88, t)
        art += '</g>'
      } else if (['spear', 'antler', 'pennant'].includes(p)) {
        const m = p === 'antler' ? 'bronze' : 'edge',
          t = z - 189
        art =
          (p === 'antler' ? rod(a, t + 43, rad, 'shaft') : wood(a, t + 43, rad)) +
          band(a, 23, rad + 3, m) +
          wrap(-89, 116, rad + 3) +
          wrap(t - 75, t + 12, rad + 2)
        art += path(
          'M' +
            t +
            ' -17L' +
            (t + 58) +
            ' -42Q' +
            (z - 67) +
            ' -30 ' +
            z +
            ' 0 Q' +
            (z - 67) +
            ' 30 ' +
            (t + 58) +
            ' 42L' +
            t +
            ' 17Z',
          p === 'antler' ? 'horn' : 'blade',
          '#251b17',
          3,
        )
        art +=
          path(
            'M' + t + ' 0 L' + (t + 54) + ' -24 ' + (z - 8) + ' 0 ' + (t + 54) + ' 24Z',
            p === 'antler' ? '#926341' : '#354153',
            null,
          ) + line(t + 4, 0, z - 6, 0, '#fff6d9', 2.2)
        if (p === 'antler')
          for (let j of [-1, 1])
            art +=
              '<g transform="translate(' +
              t +
              ' 0) scale(1 ' +
              j +
              ')">' +
              path('M-14 9Q19 38 68 42Q24 42 31 88Q16 65 -46 62Q5 56 -38 17Z', 'horn', '#322012', 2) +
              '</g>'
        if (p === 'pennant')
          art += fitted(
            t - 22,
            path('M0 0 Q-68 28 -110 8T-184 34L-142 46 -169 92 Q-131 60 -84 63T0 0Z', 'silk', '#271624', 3) +
              path('M-9 16Q-50 58 -115 40L-165 62 M-25 16Q-65 32 -93 23', null, '#daae81', 2) +
              path('M-76 27l9 11 -12 9 -9 -12Z', 'bronze', '#512b36', 1),
          )
        art += band(t - 16, 23, rad + 7, m) + stud(t - 7, 0)
      } else if (['maul', 'reeve', 'ball', 'hatchet'].includes(p)) {
        const axe = p === 'hatchet',
          t = z - (p === 'ball' ? 9 : axe ? 58 : 104),
          head = p === 'hatchet' ? 0.89 : 1
        art = wood(a, z, p === 'ball' ? 14 : rad - 2) + wrap(a + 5, 114, rad + 1) + band(a - 2, 13, rad + 3)
        if (p === 'hatchet')
          art +=
            rod(116, 199, rad, 'chalk') +
            path('M110 -16L164 -12 187 -18 206 -2 168 4 198 14 145 10 121 18Z', '#e5dac159', null)
        if (p === 'ball')
          art +=
            band(t - 55, 26, 21, 'edge') +
            oval(t, 0, 58, 58, 'orb', '#1e1515', 3) +
            oval(t, 0, 57, 57, 'hammer', null) +
            oval(t, 0, 52, 52, null, '#e3d3b35a', 2)
        else {
          art +=
            band(t - 60, 19, rad + 4, 'edge') +
            '<g data-stack="" transform="translate(' +
            t +
            ' 0) scale(' +
            head +
            ')">'
          if (axe) {
            art +=
              metal('M-42 -59H40V22Q38 88 64 132Q-24 148 -119 94Q-35 79 -42 11Z') +
              path('M-118 94Q-15 120 62 107L63 132Q-24 148 -118 94Z', 'edge', '#201715', 2)
            art += path('M-38 14Q-21 80 -78 93 Q-19 106 41 96Q22 79 32 15Z', '#4f5a61aa', '#373537', 1.8)
          } else if (p === 'maul') {
            art += metal('M-52 -88L-38 -112H38L52 -91 V91 L38 112H-38L-52 91Z', 'patina')
            for (const h of [-1, 1])
              art +=
                '<g transform="scale(1 ' +
                h +
                ')">' +
                path('M-49 69H50V90L36 110H-36L-50 89Z', 'edge', '#211511', 2) +
                line(-48, 74, 49, 74, '#fff5db9f', 2) +
                '</g>'
          } else {
            art +=
              metal('M-37 -21L-51 -65V-110H51V-65L37 -21Z') +
              metal('M-32 20Q-7 96 -84 152Q16 128 34 17Z') +
              line(-44, -86, 44, -86, '#e9d6ae', 4)
          }
          art +=
            rod(-45, 46, 36, p === 'reeve' ? 'bronze' : 'plate') +
            band(-44, 9, 37) +
            band(36, 8, 37) +
            oval(0, 0, 14, 13, 'edge', '#1b120d', 2) +
            stud(0, 0, 'bronze') +
            '</g>'
        }
      } else if (p === 'torch') {
        art = wood(a, z, rad) + wrap(a + 4, 83, rad + 1) + band(z - 86, 18, 25)
        art +=
          '<g data-stack="">' +
          fitted(
            z - 20,
            path(
              'M-38 4Q-112 -68 -52 -135Q-54 -93 -31 -75Q-52 -152 19 -217Q6 -128 54 -129Q89 -118 54 -78Q81 -76 86 -120Q114 -6 23 25Z',
              'fire',
              '#9e390e',
              2,
            ) +
              path(
                'M-34 7Q-58 -25 -34 -70Q-25 -37 -13 -41Q-17 -110 21 -129Q9 -62 54 -55Q46 10 3 28Z',
                'light',
                null,
              ) +
              path('M-11 4Q-25 -28 16 -63L22 -28 43 -36 29 0Z', '#ffffcd', null),
          )
        for (let j = 0; j < 5; j++) art += band(z - 74 + j * 16, 15, 34 + Math.sin(j * 0.78) * 18, 'patina')
        art += '</g>'
      } else if (p === 'thorn') {
        art =
          wood(a, z, rad) +
          wrap(a + 3, 92, rad + 3) +
          path('M88 -21Q224 -32 384 -41L414 -29V29L384 41Q224 32 88 21Z', 'walnut', '#291512', 3)
        for (let j = -3; j <= 3; j++)
          art += path('M96 ' + j * 6 + 'q60 10 118 0T387 ' + j * 11, null, j % 2 ? '#22100899' : '#ffc8848c', 3)
        for (let j = 0; j < 7; j++) {
          let x = 148 + 39 * j,
            d = j % 2 === 0 ? 1 : -1
          art +=
            path(
              'M' + (x - 22) + ' ' + d * (18 + j * 1.6) + 'l44 ' + d * (27 + j * 1.3) + ' -7 ' + -d * 30 + 'Z',
              'walnut',
              '#190d07',
              2,
            ) + knot(x, d * 9)
        }
        art += oval(405, 0, 15, 34, 'wood', '#3c2314', 3) + oval(405, 0, 8, 28, null, '#7d431f', 2)
      } else if (p === 'sack') {
        art =
          wrap(a, 125, rad) +
          band(101, 20, 26, 'edge') +
          path('M115 -25Q179 -108 258 -77Q355 -22 296 55Q215 128 115 25Z', 'sail', '#39251b', 3)
        art += path('M113 -16Q201 -63 275 -42M115 16Q215 87 290 34M216 -81Q145 -12 213 89', null, '#65422f', 3)
        art +=
          path('M223 -85Q133 -7 225 85', null, '#573821', 13, 'stroke-dasharray="3 11"') +
          path('M223 -85Q133 -7 225 85', null, '#edd99f', 9, 'stroke-dasharray="3 11"') +
          stud(109, 1)
      } else if (p === 'chain' || p === 'cord') {
        art =
          (p === 'cord' ? rod(a, z, rad, 'bronze') : wrap(a, z, rad)) +
          band(a, 16, rad + 5) +
          band(z - 21, 19, rad + 7, 'edge')
        let loose = ''
        if (p === 'chain') {
          for (let j = 0; j < 11; j++) loose += ring(0, 14 + 21 * j, j % 2 ? 4 : 10, 18)
          for (let k = 0; k < 2; k++) {
            const x = 26 - 39 * k
            loose +=
              oval(x, 280, 62, 69, 'cast', '#21160f', 3) +
              oval(x, 280, 58, 67, 'hammer', 'edge', 5) +
              oval(x, 280, 46, 51, 'patina', 'edge', 3) +
              oval(x, 280, 17, 18, 'face', 'edge', 5)
          }
          loose += ring(0, 240, 13, 33, 'bronze')
        } else {
          const rope = 'M0 0 C-30 30 -45 62 -46 134S-15 350 -90 314C-163 275 -100 95 -78 109S-67 234 -154 305'
          loose =
            path(rope, null, '#171318', 18) +
            path(rope, null, '#43475c', 13) +
            path(rope, null, '#abb4c4', 7, 'stroke-dasharray="4 8"')
          loose +=
            '<g transform="translate(-154 305) rotate(97)">' +
            rod(0, 141, 17, 'bronze') +
            band(0, 15, 20) +
            band(119, 20, 20) +
            '</g>'
        }
        art += '<g data-hanging="">' + fitted(z, loose) + '</g>'
      }
      return art
    }
    let out = ''
    if (r.plateCentres) {
      const [tail, tip] = r.shaft,
        R = r.steelRadius,
        hub = r.sleeve
      // The weight stack covers the middle of a single turned piece of steel.
      out = '<g data-shaft="continuous">' + rod(tail, tip, R, 'barStock')
      out +=
        line(tail, -R * 0.51, tip, -R * 0.51, '#f8fbffbf', 1.75) +
        line(tail, R * 0.78, tip, R * 0.78, '#a6c4d05c', 1.2)
      out +=
        oval(tip, 0, R * 0.35, R - 0.3, 'face', 'edge', 2.3) +
        oval(tip + 1, 0, R * 0.25, R * 0.79, null, '#292325', 1.5) +
        '</g>'
      const hole = 'M' + (hub - 46) + ' ' + (-R - 1) + 'h46 a7 ' + (R + 1) + ' 0 1 1 0 ' + (2 * R + 2) + 'h-46Z'
      out +=
        '<defs><clipPath id="' +
        tag +
        'cut"><path clip-rule="evenodd" d="M545 -185H1030V185H545Z ' +
        hole +
        '"/></clipPath></defs>'
      out += '<g data-stack="" clip-path="url(#' + tag + 'cut)">'
      for (let j = r.plateCentres.length - 1; j >= 0; j--)
        out += disc(r.plateCentres[j], r.radii[j], j === 4 ? 24 : 34, j)
      out += collar(hub + 17, 55) + collar(hub, 37) + '</g>'
      out +=
        leather(-63, 145, 28) +
        rod(144, 162, 29, edge) +
        rod(163, 174, 23, 'plate') +
        rod(-79, -59, 28, edge) +
        oval(-78, 0, 9.7, 26, 'face', 'edge')
      const loop = 'M-80 0 C-124 3 -284 114 -245 146 C-207 176 -115 47 -80 0'
      out +=
        path(loop, null, '#231209', 19) +
        path(loop, null, '#834a27', 13) +
        path(loop, null, '#dfa766', 3, 'stroke-dasharray="5 4"')
    } else if (p === 'wheel' || p === 'star' || p === 'magnet') {
      const wheel = (x) => {
        let s = ''
        for (let j = 0; j < 12; j++) {
          let a = (j * Math.PI) / 6
          s +=
            line(x, 0, x + 46 * Math.cos(a), 110 * Math.sin(a), '#362014', 18) +
            line(x, 0, x + 46 * Math.cos(a), 110 * Math.sin(a), '#aa6835', 12)
        }
        return (
          oval(x + 12, 0, 54, 126, null, 'plate', 21) +
          s +
          oval(x, 0, 51, 117, null, '#23150b', 25) +
          oval(x, 0, 51, 117, null, 'wood', 18) +
          oval(x, 0, 58, 127, null, 'edge', 5) +
          collar(x - 21, 38)
        )
      }
      const end = (x) =>
        p === 'wheel'
          ? wheel(x)
          : disc(x + 36, 111, 31, 2) + disc(x, 116, 31, 1) + disc(x - 36, 105, 28, 0) + collar(x - 49, 38)
      const [a, b] = r.shaft,
        t = p === 'wheel' ? 'wood' : 'barStock'
      const shaft =
        rod(a, b, r.sleeve, t) +
        oval(a, 0, 7, r.sleeve, 'face', 'edge', 2) +
        oval(b, 0, 7, r.sleeve, 'face', 'edge', 2)
      const cut =
        'M-440 -172H836V172H-440Z M-421 -' +
        (r.sleeve + 1) +
        'H' +
        (r.ends[0] - (p === 'wheel' ? 21 : 49)) +
        'a9 ' +
        (r.sleeve + 1) +
        ' 0 0 1 0 ' +
        2 * (r.sleeve + 1) +
        'H-421Z'
      out =
        '<g data-shaft="continuous">' +
        shaft +
        '</g><clipPath id="' +
        tag +
        'axle"><path d="' +
        cut +
        '" clip-rule="evenodd"/></clipPath><g data-stack="" clip-path="url(#' +
        tag +
        'axle)">' +
        end(r.ends[0]) +
        end(r.ends[1]) +
        '</g>'
    } else if (p === 'log') {
      const [x, y] = r.shaft,
        [a, b] = r.radii
      const outline =
        'M' +
        x +
        ' -' +
        a +
        'H417Q655 -29 ' +
        y +
        ' -' +
        b +
        ' A26 ' +
        b +
        ' 0 1 1 ' +
        y +
        ' ' +
        b +
        ' Q655 29 417 ' +
        a +
        'H' +
        x +
        'Z'
      out =
        path(outline, 'wood', '#361a0a', 4) +
        '<clipPath id="' +
        tag +
        'bark"><path d="' +
        outline +
        '"/></clipPath><g clip-path="url(#' +
        tag +
        'bark)">'
      for (let j = -10; j <= 10; j++) {
        const t = j / 10
        out += path(
          'M' +
            x +
            ' ' +
            a * t +
            ' Q145 ' +
            (t * 29 + Math.sin(j) * 7) +
            ' 417 ' +
            a * t +
            ' Q655 ' +
            (t * 31 + Math.sin(j) * 11) +
            ' ' +
            y +
            ' ' +
            b * t,
          null,
          j % 3 ? '#6c3310a0' : '#ffce8090',
          1.7,
        )
      }
      for (const k of [165, 531, 756])
        out += oval(k, 6, 15, 8, 'bronze', '#522607', 3) + oval(k, 5, 6, 3, 'leather')
      out += '</g>' + oval(x, 0, 13, a, 'wood', '#32190c', 4)
      for (let j = 1; j < 5; j++) out += oval(x, 0, j * 2.6, j * 5, null, '#673817', 1.4)
    } else if (p === 'sword') {
      out =
        leather(-77, 475, 24) +
        rod(-93, -71, 30, 'bronze') +
        oval(-94, 0, 30, 34, 'edge') +
        oval(-94, 0, 22, 23, 'face', 'bronze', 4)
      out += path(
        'M490 -49 L809 -49 821 -41 828 -49 932 -49 1035 0 932 49 769 49 752 43 747 49 490 49Z',
        'blade',
        'edge',
        4,
      )
      out += path('M499 -20H914L1015 0 914 20H499Z', 'plate', 'edge', 2) + line(510, -5, 970, -5, '#9c9d9b', 3)
      out +=
        path(
          'M472 -123Q497 -114 481 -28L463 0 481 28Q497 114 472 123L509 119Q530 83 519 23L531 0 519 -23Q530 -83 509 -119Z',
          'edge',
          '#12110f',
          4,
        ) + oval(497, 0, 30, 31, 'face', 'bronze', 6)
    } else {
      out =
        rod(-123, 692, 24, 'wood') +
        leather(-99, 200, 26) +
        rod(-131, -106, 32, 'edge') +
        rod(601, 698, 29, 'shaft')
      out += path(
        'M658 -64L765 -125 869 -63V63L765 125 658 64Z M695 -44V44L765 82 831 44V-44L765 -82Z',
        'blade',
        'edge',
        4,
        'fill-rule="evenodd"',
      )
      out +=
        path('M862 -34L920 -31 1007 0 920 31 862 34Z', 'blade', 'edge', 4) +
        path('M697 81L776 107 860 58 933 113Q827 186 627 148Z', 'blade', 'edge', 4)
    }
    return out
  }

  return (id) => {
    const tag = 'kit_',
      two = config.two.weapons[id],
      body = two ? config.two : config.one
    const [ax, ay] = two ? body.grips[0] : body.handles[180 + body.weapons[id].heading]
    const [bx, by] = body.grips[1]
    const angle = two ? (Math.atan2(by - ay, bx - ax) * 180) / Math.PI : body.weapons[id].heading
    const [x, y, width, height] = body.weaponFrame
    return (
      '<svg xmlns="http://www.w3.org/2000/svg" width="' +
      width +
      '" height="' +
      height +
      '" viewBox="' +
      body.weaponFrame.join(' ') +
      '">' +
      gradients(tag) +
      '<g transform="translate(' +
      ax +
      ' ' +
      ay +
      ') rotate(' +
      angle +
      ')">' +
      metalwork(id, tag) +
      '</g></svg>'
    )
  }
}
module.exports = { makeRig }
