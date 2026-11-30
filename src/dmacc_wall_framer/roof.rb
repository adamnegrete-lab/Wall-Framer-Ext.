# Roof: stick framed. The roof planes come off the plans (gable or shed over the rectangle of
# the top floor's exterior walls). Students fill in the rafter worksheet - rafter and ridge
# sizes, the adjusted run, the rafter line length, the tail and the ridge height - and the
# model frames it at their numbers: ridge board, common rafters on layout from the gable end
# with a birdsmouth on the plates, barge rafters and lookouts at the rakes, gable studs and
# rafter ties. Then the sheathing: the first sheet in the eave row (so its end lands on a
# rafter) and the width of the ripped row at the ridge.
#
# Plane coordinates: u runs along the eave (world x or y, the ridge direction), v runs up the
# slope from the eave edge, measured along the slope.
module DMACC
  module WallFramer
    module Roof
      T = Framing::T
      SHEATH_T = 0.4375
      SHEET_L = 96.0
      SHEET_W = 48.0
      DICT = Builder::DICT

      DEFAULT = { 'type' => 'gable', 'ridge' => 'long', 'pitch' => nil, 'heel' => nil, 'eave' => nil, 'rake' => nil,
                  'truss_oc' => 24.0 }.freeze
      RAFTER_SIZES = %w[2x4 2x6 2x8 2x10 2x12].freeze
      TIE = '2x6' # rafter ties / ceiling joists
      GABLE_STUD = '2x4'
      GABLE_OC = 16.0
      LOOKOUT_OC = 24.0
      TOL = 0.125

      module_function

      def data
        Project.data['roof']
      end

      # the roof sits on the top level's exterior walls
      def top_level
        lvs = Builder.all_walls.map { |w| Builder.params_of(w)['level'] }.uniq
        lvs.max_by { |l| (Project.level(l) || {})['elev'].to_f }
      end

      def ext_walls(level = top_level)
        Builder.all_walls.select { |w| (q = Builder.params_of(w))['level'] == level && q['function'] == 'Exterior' }
      end

      # outside corners of the framing: [xmin, ymin, xmax, ymax], and the top of the plates
      def footprint(level = top_level)
        ws = ext_walls(level)
        return nil if ws.empty?
        pts = ws.flat_map { |w| Builder.endpoints(w) }
        top = (Project.level(level) || {})['elev'].to_f + ws.map { |w| Builder.params_of(w)['height'].to_f }.max
        [pts.map { |p| p.x.to_f }.min, pts.map { |p| p.y.to_f }.min, pts.map { |p| p.x.to_f }.max, pts.map { |p| p.y.to_f }.max, top]
      end

      def ready?(r = data)
        r && %w[pitch heel eave rake truss_oc].all? { |k| r[k].to_f.positive? || (k == 'heel' && !r[k].nil?) } && r['pitch'].to_f.positive?
      end

      # Each roof plane: { 'name', 'axis' (world axis u runs along: 'x'|'y'), 'u0','u1' (world, rake edge to rake edge),
      #   'base' (world point of the eave edge at u = 0 in plane terms), 'down' (unit vector across the eave, horizontal, outward),
      #   'len' (along the slope, eave edge to ridge / high edge), 'rise' (per inch of run), 'trusses' (world u of truss centers) }
      def planes(r = data)
        return [] unless ready?(r)
        fp = footprint or return []
        xmin, ymin, xmax, ymax, top = fp
        long_x = (xmax - xmin) >= (ymax - ymin)
        along_x = r['ridge'] == 'short' ? !long_x : long_x # ridge direction
        p = r['pitch'].to_f / 12.0
        sec = Math.sqrt(1 + p * p)
        eave = r['eave'].to_f
        rake = r['rake'].to_f
        level = top_level
        if r['type'] == 'shed'
          top = side_top(level, along_x, along_x ? ymin : xmin, top) # rafters seat on the low wall
        end
        zb = top + r['heel'].to_f # top of the rafters (underside of the sheathing) over the wall's outside face
        u0, u1 = along_x ? [xmin - rake, xmax + rake] : [ymin - rake, ymax + rake]
        w0, w1 = along_x ? [ymin, ymax] : [xmin, xmax] # across the eaves
        oc = r['truss_oc'].to_f
        ua, ub = along_x ? [xmin, xmax] : [ymin, ymax]
        trusses = []
        x = ua + T / 2 # end truss flush with the gable end wall, then on layout
        while x < ub - T / 2 - 0.01
          trusses << x
          x += oc
        end
        trusses << ub - T / 2
        out = []
        if r['type'] == 'shed'
          run = (w1 - w0) + 2 * eave
          high = side_top(level, along_x, w1, nil)
          out << { 'name' => 'Roof', 'axis' => along_x ? 'x' : 'y', 'u0' => u0, 'u1' => u1, 'w_eave' => w0 - eave, 'dir' => 1,
                   'z_eave' => zb - eave * p, 'len' => run * sec, 'rise' => p, 'trusses' => trusses,
                   'w_line' => w0, 'top' => top, 'span' => w1 - w0, 'high_top' => high, 'ua' => ua, 'ub' => ub }
        else
          half = (w1 - w0) / 2.0
          [[w0 - eave, 1, 'Front slope'], [w1 + eave, -1, 'Back slope']].each do |we, dir, nm|
            out << { 'name' => nm, 'axis' => along_x ? 'x' : 'y', 'u0' => u0, 'u1' => u1, 'w_eave' => we, 'dir' => dir,
                     'z_eave' => zb - eave * p, 'len' => (half + eave) * sec, 'rise' => p, 'trusses' => trusses,
                     'w_line' => dir == 1 ? w0 : w1, 'top' => top, 'span' => w1 - w0, 'ua' => ua, 'ub' => ub }
          end
        end
        out
      end

      # Top of the exterior wall(s) standing on the building line w (nil if none).
      def side_top(level, along_x, w, fallback)
        elev = (Project.level(level) || {})['elev'].to_f
        ws = ext_walls(level).select do |g|
          a, b = Builder.endpoints(g)
          (along_x ? [a.y, b.y] : [a.x, b.x]).all? { |v| (v.to_f - w).abs < 1.0 }
        end
        return fallback if ws.empty?
        ws.map do |g|
          q = Builder.params_of(g)
          elev + (Framing.rake?(q) ? [Framing.top_at(q, 0.0), Framing.top_at(q, q['length'].to_f)].max : q['height'].to_f)
        end.max
      end

      # world point on a plane at (u, v)
      def at(pl, u, v, off = 0.0)
        p = pl['rise']
        sec = Math.sqrt(1 + p * p)
        run = v / sec
        w = pl['w_eave'] + pl['dir'] * run
        z = pl['z_eave'] + run * p
        # off: out from the plane surface (along its normal)
        nw = -pl['dir'] * p / sec
        nz = 1.0 / sec
        w += nw * off
        z += nz * off
        pl['axis'] == 'x' ? Geom::Point3d.new(u, w, z) : Geom::Point3d.new(w, u, z)
      end

      # ---------- sheathing ----------

      def sheath_ready?(r = data)
        ready?(r) && rafters_ready?(r) && r['first'].to_f.positive? && r['ridge_rip'].to_f.positive?
      end

      # Sheets on one plane: rows of 4' up the slope from the eave (the top row ripped to the
      # student's ridge width), 8' sheets along the eave from the u0 rake edge, joints staggered 4'.
      def sheets(pl, r = data)
        return [] unless sheath_ready?(r)
        first = r['first'].to_f
        rows = []
        v = 0.0
        loop do
          left = pl['len'] - v
          break if left <= 0.01
          if left > SHEET_W + r['ridge_rip'].to_f / 2 # full rows until the last one
            rows << [v, v + SHEET_W]
            v += SHEET_W
          else
            rows << [v, v + r['ridge_rip'].to_f]
            break
          end
        end
        out = []
        rows.each_with_index do |(v0, v1), i|
          f = i.even? ? first : (first + 48 <= SHEET_L ? first + 48 : first - 48)
          f = SHEET_L if f <= 0
          a = pl['u0']
          wd = f
          while a < pl['u1'] - 0.01
            b = [a + wd, pl['u1']].min
            out << { 'u0' => a, 'u1' => b, 'v0' => v0, 'v1' => v1, 'row' => i }
            a = b
            wd = SHEET_L
          end
        end
        out
      end

      # the answers off the plans
      def answer(r = data)
        pls = planes(r)
        return {} if pls.empty?
        pl = pls.first
        full = (pl['len'] / SHEET_W).floor
        rip = pl['len'] - full * SHEET_W
        rip += SHEET_W if rip < 0.5 # it came out even
        # the longest first sheet whose end - and every joint after it, in every row - lands on a truss
        cands = pl['trusses'].map { |t| t - pl['u0'] }.select { |f| f > 4 && f <= SHEET_L + 1e-6 }.sort.reverse
        first = cands.find do |f|
          check(r.merge('first' => f, 'ridge_rip' => rip)).none? { |c| c.include?('not on a rafter') }
        end || cands.first
        { 'first' => first, 'ridge_rip' => rip }
      end

      # problems with the roof sheathing: [text, ...]
      def check(r = data)
        out = []
        return ['Fill in the roof from the plans first.'] unless ready?(r)
        return ['Fill in the rafter worksheet first - the sheathing goes on the rafters.'] unless rafters_ready?(r)
        return ['Enter the first sheet and the ridge row.'] unless sheath_ready?(r)
        planes(r).each do |pl|
          ss = sheets(pl, r)
          bad = ss.group_by { |s| s['row'] }.flat_map { |_k, row| row.sort_by { |s| s['u0'] }[0..-2].map { |s| s['u1'] } }
                  .reject { |u| pl['trusses'].any? { |t| (t - u).abs <= 0.25 } }
          unless bad.empty?
            out << "#{pl['name']}: #{bad.size} sheet joint#{bad.size == 1 ? '' : 's'} not on a rafter (first at #{Framing.fmt_len(bad.first - pl['u0'])} from the rake edge). " \
                   'Sheet ends land on the center of a rafter - cut the first sheet so its end lands on one.'
          end
          top = ss.map { |s| s['v1'] }.max.to_f
          gap = pl['len'] - top
          if gap > 0.25
            out << "#{pl['name']}: the sheathing stops #{Framing.fmt_len(gap)} short of the #{r['type'] == 'shed' ? 'high edge' : 'ridge'}."
          elsif gap < -0.25
            out << "#{pl['name']}: the ridge row runs #{Framing.fmt_len(-gap)} past the #{r['type'] == 'shed' ? 'high edge' : 'ridge'}."
          end
          out << "#{pl['name']}: the ridge row is under 4\" wide - shift the rows so it's wider." if r['ridge_rip'].to_f < 4 && gap.abs <= 0.25
        end
        out
      end

      # ---------- rafters (stick framing) ----------

      def gable?(r = data)
        r && r['type'] != 'shed'
      end

      def depth_of(size)
        Framing::ACTUAL[size].to_f
      end

      # The student's worksheet: r['rafters'] = { 'size', 'ridge', 'run', 'line', 'tail', 'ridge_h' }
      def rafter_keys(r = data)
        gable?(r) ? %w[size ridge run line tail ridge_h] : %w[size run line tail ridge_h]
      end

      def rafters_ready?(r = data)
        rf = (r || {})['rafters'] || {}
        ready?(r) && rafter_keys(r).all? { |k| !rf[k].nil? && rf[k].to_s != '' }
      end

      # The right numbers for this roof (from what the student set off the plans).
      # gable: run = half the span less half the ridge; shed: low wall to high wall, outside to outside.
      def rafter_answer(r = data)
        pls = planes(r)
        return {} if pls.empty?
        pl = pls.first
        p = r['pitch'].to_f / 12.0
        sec = Math.sqrt(1 + p * p)
        run = gable?(r) ? pl['span'] / 2.0 - T / 2.0 : pl['span']
        { 'run' => run, 'line' => run * sec, 'tail' => r['eave'].to_f * sec, 'ridge_h' => r['heel'].to_f + run * p }
      end

      ROW_LABELS = {
        'size' => ['Rafter size', 'From the plans or the roof framing notes.'],
        'ridge' => ['Ridge board size', 'Deep enough for the full plumb cut - usually one size up from the rafters.'],
        'run' => ['Adjusted run', 'Building line to the face of the ridge: half the span, less half the ridge thickness.'],
        'line' => ['Rafter line length', 'Along the top edge, building line to the ridge plumb cut: adjusted run x unit length.'],
        'tail' => ['Tail (overhang) length', 'Along the top edge, building line to the tail plumb cut: overhang x unit length.'],
        'ridge_h' => ['Ridge height', 'Top of the wall plates to the top of the ridge board: HAP + rise of the adjusted run.']
      }.freeze
      SHED_LABELS = {
        'run' => ['Run', 'Building line to building line: the outside of the low wall to the outside of the high wall.'],
        'line' => ['Rafter line length', 'Along the top edge, low building line to high building line: run x unit length.'],
        'ridge_h' => ['Height at the high wall', 'Top of the low wall plates to the top of the rafter over the outside of the high wall: HAP + total rise.']
      }.freeze

      # Problems with the rafter worksheet and the framing it makes: [[key, text], ...]
      def rafter_issues(r = data)
        return [] unless rafters_ready?(r)
        rf = r['rafters']
        a = rafter_answer(r)
        out = []
        %w[run line tail ridge_h].each do |k|
          next unless rafter_keys(r).include?(k)
          v = rf[k].to_f
          next if (v - a[k]).abs <= TOL
          lab = (gable?(r) ? ROW_LABELS : ROW_LABELS.merge(SHED_LABELS))[k][0]
          out << [k, "#{lab}: #{Framing.fmt_len(v)} is #{v > a[k] ? 'long' : 'short'}. Check your math - #{(gable?(r) ? ROW_LABELS : ROW_LABELS.merge(SHED_LABELS))[k][1]}"]
        end
        p = r['pitch'].to_f / 12.0
        sec = Math.sqrt(1 + p * p)
        d = depth_of(rf['size'])
        hap = r['heel'].to_f
        if gable?(r) && depth_of(rf['ridge']) + 1e-6 < d * sec
          out << ['ridge', "Ridge board: a #{rf['ridge']} is shallower than the #{Framing.fmt_len(d * sec)} plumb cut on a #{rf['size']} at #{fmt_pitch(r)} - go up a size."]
        end
        if hap >= d * sec - 0.01
          out << ['size', "Birdsmouth: the HAP (#{Framing.fmt_len(hap)}) is as deep as the #{rf['size']}'s plumb cut - there's nothing left to seat on the plate. Check the rafter size."]
        elsif (seat = d - hap / sec) > d / 3.0 + 0.01
          out << ['size', "Birdsmouth: cut #{Framing.fmt_len(seat)} deep, more than 1/3 of the #{rf['size']} (#{Framing.fmt_len(d / 3.0)}). Check the rafter size against the HAP on the plans."]
        end
        if !gable?(r) && (pl = planes(r).first) && pl['high_top']
          zh = pl['high_top'] - pl['top']
          si = pl['span'] - wall_depth(pl, 'high')
          bot = hap + si * p - d * sec # rafter bottom over the high wall's inside face
          top = hap + pl['span'] * p
          if zh < bot - 0.25
            out << ['ridge_h', "High wall: its plates are #{Framing.fmt_len(bot - zh)} below the rafters - the rafters don't bear on it. Make it taller (see Rake walls) or check the pitch."]
          elsif zh > top
            out << ['ridge_h', "High wall: its plates stick #{Framing.fmt_len(zh - top)} up through the roof. Check the wall height or the pitch."]
          end
        end
        out
      end

      def fmt_pitch(r)
        v = r['pitch'].to_f
        "#{v == v.round ? v.round : v}/12"
      end

      # Worksheet rows for the dialog.
      def rafter_rows(r = data)
        rf = (r || {})['rafters'] || {}
        bad = rafter_issues(r).group_by(&:first)
        labels = gable?(r) ? ROW_LABELS : ROW_LABELS.merge(SHED_LABELS)
        rafter_keys(r).map do |k|
          v = rf[k]
          { 'key' => k, 'label' => labels[k][0], 'help' => labels[k][1], 'kind' => %w[size ridge].include?(k) ? 'size' : 'len',
            'opts' => %w[size ridge].include?(k) ? RAFTER_SIZES : nil,
            'value' => v.nil? ? '' : (%w[size ridge].include?(k) ? v : Framing.fmt_len(v.to_f)),
            'msg' => bad[k]&.map(&:last)&.join(' '), 'ok' => !v.nil? && v.to_s != '' && rafters_ready?(r) && !bad[k] }
        end
      end

      # ----- the framing, as profiles in each slope's vertical plane -----
      # A member: { 'kind', 'pl' (the slope), 'pts' [[s, z], ...] with s = level distance in from the
      # building line and z = height above that wall's plates, 'u' [from, to] along the eave }.

      def members(r = data)
        return [] unless rafters_ready?(r)
        pls = planes(r)
        rf = r['rafters']
        p = r['pitch'].to_f / 12.0
        sec = Math.sqrt(1 + p * p)
        d = depth_of(rf['size'])
        hap = r['heel'].to_f
        out = []
        pls.each do |pl|
          s_tail = -rf['tail'].to_f / sec
          s_end = rf['line'].to_f / sec + (gable?(r) ? 0 : rf['tail'].to_f / sec) # shed: tail past the high wall too
          dl = wall_depth(pl, 'low')
          prof = rafter_profile(hap, p, d * sec, s_tail, s_end, dl, gable?(r) ? nil : high_seat(pl, r))
          pl['trusses'].each { |uc| out << { 'kind' => 'Common rafter', 'pl' => pl, 'pts' => prof, 'u' => [uc - T / 2, uc + T / 2] } }
          # barge rafters at the rake edges, and lookouts back to the gable rafter
          plain = [[s_tail, hap + s_tail * p - d * sec], [s_tail, hap + s_tail * p], [s_end, hap + s_end * p], [s_end, hap + s_end * p - d * sec]]
          next unless r['rake'].to_f > T + 0.5
          [[pl['u0'], pl['u0'] + T, pl['u0'] + T, pl['ua']], [pl['u1'] - T, pl['u1'], pl['ub'], pl['u1'] - T]].each do |b0, b1, l0, l1|
            out << { 'kind' => 'Barge rafter', 'pl' => pl, 'pts' => plain, 'u' => [b0, b1] }
            s = 0.0
            while s + 1.5 / sec < s_end - 0.01
              s1 = s + T / sec
              out << { 'kind' => 'Lookout', 'pl' => pl, 'u' => [l0, l1],
                       'pts' => [[s, hap + s * p], [s1, hap + s1 * p], [s1, hap + s1 * p - 3.5 * sec], [s, hap + s * p - 3.5 * sec]] }
              s += LOOKOUT_OC / sec
            end
          end
        end
        pl = pls.first
        if gable?(r)
          # ridge board at the student's height, full length rake to rake
          rd = depth_of(rf['ridge'])
          zt = rf['ridge_h'].to_f
          sc = pl['span'] / 2.0
          out << { 'kind' => 'Ridge board', 'pl' => pl, 'u' => [pl['u0'], pl['u1']],
                   'pts' => [[sc - T / 2, zt - rd], [sc + T / 2, zt - rd], [sc + T / 2, zt], [sc - T / 2, zt]] }
          # rafter ties / ceiling joists beside each rafter that isn't over a gable wall
          jd = depth_of(TIE)
          w = pl['span']
          lo = [jd, hap].min
          sj = (jd - hap) / p
          tie = if hap < jd then [[0, 0], [w, 0], [w, lo], [w - sj, jd], [sj, jd], [0, lo]]
                else [[0, 0], [w, 0], [w, jd], [0, jd]]
                end
          pl['trusses'][1..-2].to_a.each { |uc| out << { 'kind' => 'Rafter tie', 'pl' => pl, 'u' => [uc + T / 2, uc + T / 2 + T], 'pts' => tie } }
          # gable studs on the end walls, 16" O.C. from each building line, up to the gable rafter
          bot = ->(s) { hap + [s, w - s].min * p - d * sec }
          xs = []
          x = GABLE_OC
          while x < w / 2.0 - T
            xs << x
            x += GABLE_OC
          end
          xs += xs.map { |v| w - v }
          ed = 3.5
          [[pl['ua'], pl['ua'] + ed], [pl['ub'] - ed, pl['ub']]].each do |ga, gb|
            xs.sort.each do |xc|
              a = xc - T / 2
              b = xc + T / 2
              next if bot.call(a) < 3 || bot.call(b) < 3
              out << { 'kind' => 'Gable stud', 'pl' => pl, 'u' => [ga, gb], 'pts' => [[a, 0], [b, 0], [b, bot.call(b)], [a, bot.call(a)]] }
            end
          end
        end
        out
      end

      def wall_depth(_pl, _side)
        ws = ext_walls
        ws.empty? ? 3.5 : ws.map { |g| Framing.depth(Builder.params_of(g)) }.max
      end

      # shed: where the rafter crosses the high wall: [s at its inside face, plate height above the low plates]
      def high_seat(pl, _r)
        return nil unless pl['high_top']
        [pl['span'] - wall_depth(pl, 'high'), pl['high_top'] - pl['top']]
      end

      # A common rafter in its plane: top edge z = hap + s*p, depth ds plumb; birdsmouth at the low
      # wall (plumb cut on the building line, seat on the plates) and, on a shed, a seat on the high wall.
      def rafter_profile(hap, p, ds, s_tail, s_end, _dl, high)
        bot = ->(s) { hap + s * p - ds }
        pts = [[s_tail, bot.call(s_tail)], [s_tail, hap + s_tail * p], [s_end, hap + s_end * p], [s_end, bot.call(s_end)]]
        if high
          si, zh = high
          sx = (zh - hap + ds) / p # where the bottom edge comes up to the high plates
          if bot.call(si) < zh && sx < s_end
            pts << [sx, zh]
            pts << [si, zh]
            pts << [si, bot.call(si)]
          end
        end
        if bot.call(0.0) < 0
          sb = (ds - hap) / p
          pts << [sb, 0.0]
          pts << [0.0, 0.0]
          pts << [0.0, bot.call(0.0)]
        end
        pts
      end

      # world point for (s, z) on a slope, at u along the eave
      def wpt(pl, s, z, u)
        w = pl['w_line'] + pl['dir'] * s
        zz = pl['top'] + z
        pl['axis'] == 'x' ? Geom::Point3d.new(u, w, zz) : Geom::Point3d.new(w, u, zz)
      end

      def draw_framing(model, ents, pls)
        return if pls.empty?
        wood = Builder.material(model, 'Framing - Roof', [222, 196, 150])
        red = Builder.material(model, 'Framing - FLAGGED', [220, 40, 40])
        bad = rafter_issues.map(&:first)
        members.each_with_index do |mb, i|
          pl = mb['pl']
          u0, u1 = mb['u']
          next if u1 - u0 < 0.05
          g = ents.add_group
          g.name = "#{mb['kind']} #{i + 1}"
          face = g.entities.add_face(mb['pts'].map { |s, z| wpt(pl, s, z, u0) })
          next unless face
          axis = pl['axis'] == 'x' ? face.normal.x : face.normal.y
          face.reverse! if axis.negative?
          face.pushpull(u1 - u0)
          flagged = case mb['kind']
                    when 'Common rafter', 'Barge rafter' then (bad & %w[line tail size]).any?
                    when 'Ridge board' then (bad & %w[ridge ridge_h]).any?
                    else false
                    end
          g.material = flagged ? red : wood
        end
      end

      # ---------- drawing ----------

      def group
        Sketchup.active_model.entities.grep(Sketchup::Group).find { |g| !g.deleted? && g.get_attribute(DICT, 'roof') }
      end

      def redraw
        m = Sketchup.active_model
        if (g = group)
          g.locked = false if g.respond_to?(:locked=)
          g.erase!
        end
        pls = planes
        return if pls.empty?
        g = m.entities.add_group
        g.name = 'Roof (Wall Framer)'
        g.set_attribute(DICT, 'roof', true)
        tg = Builder.tag(m, 'Framing - Roof')
        g.layer = tg if g.respond_to?(:layer=)
        e = g.entities
        bad = check
        osb = Builder.sheath_material(m)
        red = Builder.material(m, 'Framing - FLAGGED', [220, 40, 40])
        draw_framing(m, e, pls)
        pls.each do |pl|
          sheets(pl).each_with_index do |s, i|
            sg = e.add_group
            sg.name = "#{pl['name']} sheet #{i + 1}"
            pts = [at(pl, s['u0'], s['v0']), at(pl, s['u1'], s['v0']), at(pl, s['u1'], s['v1']), at(pl, s['u0'], s['v1'])]
            f = sg.entities.add_face(pts)
            next unless f
            f.reverse! if f.normal.z.negative? # out from the roof, not into it
            f.pushpull(SHEATH_T)
            sg.material = bad.any? { |b| b.start_with?(pl['name']) } ? red : osb
          end
        end
        Builder.lock(g)
      end
    end
  end
end
