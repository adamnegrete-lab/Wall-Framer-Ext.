# Roof, first version: the roof planes and truss layout taken off the plans (gable or shed over
# the rectangle of the top floor's exterior walls), and roof sheathing laid on them.
# Students enter the roof from the plans, then the sheathing: the first sheet in the eave row
# (so its end lands on a truss) and the width of the ripped row at the ridge.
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
        zb = top + r['heel'].to_f # underside of the sheathing at the wall's outside face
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
          out << { 'name' => 'Roof', 'axis' => along_x ? 'x' : 'y', 'u0' => u0, 'u1' => u1, 'w_eave' => w0 - eave, 'dir' => 1,
                   'z_eave' => zb - eave * p, 'len' => run * sec, 'rise' => p, 'trusses' => trusses }
        else
          half = (w1 - w0) / 2.0
          [[w0 - eave, 1, 'Front slope'], [w1 + eave, -1, 'Back slope']].each do |we, dir, nm|
            out << { 'name' => nm, 'axis' => along_x ? 'x' : 'y', 'u0' => u0, 'u1' => u1, 'w_eave' => we, 'dir' => dir,
                     'z_eave' => zb - eave * p, 'len' => (half + eave) * sec, 'rise' => p, 'trusses' => trusses }
          end
        end
        out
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
        ready?(r) && r['first'].to_f.positive? && r['ridge_rip'].to_f.positive?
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
          check(r.merge('first' => f, 'ridge_rip' => rip)).none? { |c| c.include?('not on a truss') }
        end || cands.first
        { 'first' => first, 'ridge_rip' => rip }
      end

      # problems with the roof sheathing: [text, ...]
      def check(r = data)
        out = []
        return ['Fill in the roof from the plans first.'] unless ready?(r)
        return ['Enter the first sheet and the ridge row.'] unless sheath_ready?(r)
        planes(r).each do |pl|
          ss = sheets(pl, r)
          bad = ss.group_by { |s| s['row'] }.flat_map { |_k, row| row.sort_by { |s| s['u0'] }[0..-2].map { |s| s['u1'] } }
                  .reject { |u| pl['trusses'].any? { |t| (t - u).abs <= 0.25 } }
          unless bad.empty?
            out << "#{pl['name']}: #{bad.size} sheet joint#{bad.size == 1 ? '' : 's'} not on a truss (first at #{Framing.fmt_len(bad.first - pl['u0'])} from the rake edge). " \
                   'Sheet ends land on the center of a truss - cut the first sheet so its end lands on one.'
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
        osb = Builder.material(m, 'Sheathing - OSB', [206, 172, 112])
        red = Builder.material(m, 'Framing - FLAGGED', [220, 40, 40])
        pls.each do |pl|
          # roof plane outline and truss top chords (layout lines on the plane)
          c = [at(pl, pl['u0'], 0), at(pl, pl['u1'], 0), at(pl, pl['u1'], pl['len']), at(pl, pl['u0'], pl['len'])]
          4.times { |i| e.add_line(c[i], c[(i + 1) % 4]) }
          pl['trusses'].each { |u| e.add_line(at(pl, u, 0), at(pl, u, pl['len'])) }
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
