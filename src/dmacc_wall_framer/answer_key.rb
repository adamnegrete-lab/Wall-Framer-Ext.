# Pure-Ruby answer-key comparison. A "snapshot" describes a model:
# {
#   'walls' => [{ 'id','level','type','p1'=>[x,y],'p2'=>[x,y],
#                 'openings' => [{ 'mark','type','width','height','sill','header','center'=>[x,y] }] }],
#   'framing' => { wall_id => {'correct','total'} },     # student only
#   'takeoff' => { 'score' => 87.5 } or nil,               # student only
#   'log' => [ {...inspection attempts...} ]               # student only
# }
module DMACC
  module WallFramer
    module AnswerKey
      WALL_TOL = 3.0     # wall endpoints within 3" = same wall
      OPENING_TOL = 1.0  # opening location within 1"
      SIZE_TOL = 1.0 / 16

      module_function

      def dist(a, b)
        Math.sqrt((a[0] - b[0])**2 + (a[1] - b[1])**2)
      end

      def same_wall?(k, s)
        (dist(k['p1'], s['p1']) <= WALL_TOL && dist(k['p2'], s['p2']) <= WALL_TOL) ||
          (dist(k['p1'], s['p2']) <= WALL_TOL && dist(k['p2'], s['p1']) <= WALL_TOL)
      end

      def pct(a, b)
        b.zero? ? 100.0 : (100.0 * a / b).round(1)
      end

      def compare(key, student)
        notes = []
        s_walls = student['walls'].dup
        wall_pts = 0
        wall_max = 0
        pairs = []

        key['walls'].each do |kw|
          wall_max += 3 # found, level, type
          sw = s_walls.find { |w| same_wall?(kw, w) }
          if sw.nil?
            notes << { 'area' => 'Walls', 'ok' => false, 'text' => "Missing wall: key #{kw['id']} (#{kw['type']}, #{kw['level']}, #{Framing.fmt_len(dist(kw['p1'], kw['p2']))} long)." }
            next
          end
          s_walls.delete(sw)
          pairs << [kw, sw]
          wall_pts += 1
          if kw['level'] == sw['level'] then wall_pts += 1
          else notes << { 'area' => 'Walls', 'ok' => false, 'text' => "#{sw['id']}: on #{sw['level']}, key has #{kw['level']}." }
          end
          if kw['type'] == sw['type'] then wall_pts += 1
          else notes << { 'area' => 'Walls', 'ok' => false, 'text' => "#{sw['id']}: wall type #{sw['type']}, key has #{kw['type']}." }
          end
          if kw['rake'] || sw['rake']
            wall_max += 1
            if kw['rake'] && sw['rake'] && kw['rake'].zip(sw['rake']).all? { |a, b| (a - b).abs <= SIZE_TOL } then wall_pts += 1
            else
              fmt2 = ->(r) { r ? "rake #{r.map { |v| Framing.fmt_len(v) }.join(' to ')}" : 'level' }
              notes << { 'area' => 'Walls', 'ok' => false, 'text' => "#{sw['id']}: #{fmt2.call(sw['rake'])}, key has #{fmt2.call(kw['rake'])}." }
            end
          elsif kw['height'] && sw['height']
            wall_max += 1
            if (kw['height'].to_f - sw['height'].to_f).abs <= SIZE_TOL then wall_pts += 1
            else notes << { 'area' => 'Walls', 'ok' => false, 'text' => "#{sw['id']}: plate height #{Framing.fmt_len(sw['height'].to_f)}, key has #{Framing.fmt_len(kw['height'].to_f)}." }
            end
          end
        end
        s_walls.each do |w|
          notes << { 'area' => 'Walls', 'ok' => false, 'text' => "Extra wall not in the key: #{w['id']}." }
          wall_max += 1
        end

        # Openings - by mark, anywhere in the model
        k_ops = key['walls'].flat_map { |w| (w['openings'] || []).map { |o| o.merge('wall' => w['id']) } }
        s_ops = student['walls'].flat_map { |w| (w['openings'] || []).map { |o| o.merge('wall' => w['id']) } }
        op_pts = 0
        op_max = 0
        k_ops.each do |ko|
          op_max += 5 # found, location, width, height, sill/header
          so = s_ops.find { |o| o['mark'].to_s.upcase == ko['mark'].to_s.upcase }
          if so.nil?
            notes << { 'area' => 'Openings', 'ok' => false, 'text' => "Missing opening #{ko['mark']} (#{ko['type']})." }
            next
          end
          s_ops.delete(so)
          op_pts += 1
          checks = []
          if dist(ko['center'], so['center']) <= OPENING_TOL then op_pts += 1
          else
            off = dist(ko['center'], so['center'])
            wall = { 3.5 => '2x4', 5.5 => '2x6' }.find { |t, _| (off - t).abs <= 0.25 }
            checks << "located #{Framing.fmt_len(off)} off" +
                      (wall ? " - that's a #{wall[1]} wall's thickness: measured from the outside of the building instead of this wall's plate?" : '')
          end
          if (ko['width'] - so['width']).abs <= SIZE_TOL then op_pts += 1
          else checks << "RO width #{Framing.fmt_len(so['width'])} (key #{Framing.fmt_len(ko['width'])})"
          end
          if (Framing.ro_height(ko) - Framing.ro_height(so)).abs <= SIZE_TOL then op_pts += 1
          else checks << "RO height #{Framing.fmt_len(Framing.ro_height(so))} (key #{Framing.fmt_len(Framing.ro_height(ko))})"
          end
          sill_ok = ko['type'] != 'Window' || (ko['height'].to_f - so['height'].to_f).abs <= SIZE_TOL
          hdr_ok = ko['header_size'] == so['header_size'] && (ko['plies'].nil? || ko['plies'].to_i == so['plies'].to_i)
          if sill_ok && hdr_ok && ko['type'] == so['type'] then op_pts += 1
          else
            checks << "type #{so['type']} (key #{ko['type']})" unless ko['type'] == so['type']
            checks << "head height #{Framing.fmt_len(so['height'].to_f)} (key #{Framing.fmt_len(ko['height'].to_f)})" unless sill_ok
            checks << "header #{Framing.header_label(so)} (key #{Framing.header_label(ko)})" unless hdr_ok
          end
          notes << { 'area' => 'Openings', 'ok' => false, 'text' => "#{so['mark']}: #{checks.join('; ')}." } unless checks.empty?
        end
        s_ops.each do |o|
          notes << { 'area' => 'Openings', 'ok' => false, 'text' => "Extra opening not in the key: #{o['mark']} on #{o['wall']}." }
          op_max += 1
        end

        # Framing - members correct per student's own walls (from inspection)
        fr = student['framing'] || {}
        f_ok = fr.values.sum { |v| v['correct'].to_i }
        f_tot = fr.values.sum { |v| v['total'].to_i }
        fr.each do |wid, v|
          next if v['correct'] == v['total']
          notes << { 'area' => 'Framing', 'ok' => false, 'text' => "#{wid}: #{v['correct']} of #{v['total']} members correct." }
        end

        # Wall legend - the wall types the student set up from the plans
        lg_pts = 0
        lg_max = 0
        if key['wall_types'] && student['wall_types']
          fmt = ->(v) { v.to_f == v.to_f.round ? v.to_f.round.to_s : v.to_f.to_s }
          key['wall_types'].each do |kt|
            st = student['wall_types'].find { |t| t['name'].to_s.strip.casecmp?(kt['name'].to_s.strip) }
            lg_max += 6
            unless st
              notes << { 'area' => 'Wall legend', 'ok' => false, 'text' => "Missing wall type #{kt['name']}." }
              next
            end
            bad = []
            bad << "studs #{st['stud'] || 'blank'} (key #{kt['stud']})" unless st['stud'] == kt['stud']
            bad << "spacing #{st['spacing'] ? fmt.call(st['spacing']) + '"' : 'blank'} (key #{fmt.call(kt['spacing'])}\")" unless (st['spacing'].to_f - kt['spacing'].to_f).abs < 0.01
            bad << "plate height #{st['height'] ? Framing.fmt_len(st['height'].to_f) : 'blank'} (key #{Framing.fmt_len(kt['height'].to_f)})" unless (st['height'].to_f - kt['height'].to_f).abs <= SIZE_TOL
            bad << "#{st['top_plates'] == 1 ? 'single' : 'double'} top plate (key #{kt['top_plates'] == 1 ? 'single' : 'double'})" unless st['top_plates'].to_i == kt['top_plates'].to_i
            bad << "#{st['function']} (key #{kt['function']})" unless st['function'] == kt['function']
            bad << "#{st['bearing'] ? 'bearing' : 'non-bearing'} (key #{kt['bearing'] ? 'bearing' : 'non-bearing'})" unless !!st['bearing'] == !!kt['bearing']
            lg_pts += 6 - bad.size
            notes << { 'area' => 'Wall legend', 'ok' => false, 'text' => "#{kt['name']}: #{bad.join('; ')}." } unless bad.empty?
          end
        end

        # Roof: taken off the plans, and its sheathing
        rf_pts = 0
        rf_max = 0
        if (kr = key['roof']) && kr['pitch']
          sr = student['roof'] || {}
          rf_max += 6
          chk = lambda do |name, ok, txt|
            if ok then rf_pts += 1
            else notes << { 'area' => 'Roof', 'ok' => false, 'text' => "#{name}: #{txt}." }
            end
          end
          chk.call('Roof type', sr['type'] == kr['type'], "#{sr['type'] || 'not set'} (key #{kr['type']})")
          chk.call('Pitch', (sr['pitch'].to_f - kr['pitch'].to_f).abs < 0.01, "#{sr['pitch'] || 'not set'} in 12 (key #{kr['pitch']})")
          %w[heel eave rake].each do |k|
            chk.call(k.capitalize, sr[k] && (sr[k].to_f - kr[k].to_f).abs <= SIZE_TOL, "#{sr[k] ? Framing.fmt_len(sr[k].to_f) : 'not set'} (key #{Framing.fmt_len(kr[k].to_f)})")
          end
          rr = student['roof_rafters'] || {}
          labels = Roof::ROW_LABELS.merge(sr['type'] == 'shed' ? Roof::SHED_LABELS : {})
          keys = sr['type'] == 'shed' ? %w[size run line tail ridge_h] : %w[size ridge run line tail ridge_h]
          keys.each do |k|
            rf_max += 1
            chk.call("Rafters - #{labels[k][0]}", rr[k], rr.key?(k) ? 'off - see the roof worksheet' : 'not filled in')
          end
          if (ks = (kr['rafters'] || {})['size'])
            rf_max += 1
            chk.call('Rafter size', (sr['rafters'] || {})['size'] == ks, "#{(sr['rafters'] || {})['size'] || 'not set'} (key #{ks})")
          end
          chk.call('Roof sheathing', student['roof_check'] && student['roof_check'].empty?,
                   student['roof_check'] ? student['roof_check'].join(' ') : 'not sheathed')
        end

        log = student['log'] || []
        tk = student['takeoff']

        {
          'sections' => [
            { 'name' => 'Wall legend (wall types from the plans)', 'score' => lg_max.positive? ? pct(lg_pts, lg_max) : nil },
            { 'name' => 'Walls (location, level, type)', 'score' => pct(wall_pts, wall_max) },
            { 'name' => 'Openings (marks, RO sizes, location, headers)', 'score' => pct(op_pts, op_max) },
            { 'name' => 'Framing members', 'score' => pct(f_ok, f_tot) },
            { 'name' => 'Roof (from the plans) and roof sheathing', 'score' => rf_max.positive? ? pct(rf_pts, rf_max) : nil },
            { 'name' => 'Takeoff', 'score' => tk ? tk['score'] : nil }
          ],
          'inspections' => log.size,
          'takeoff_checks' => (student['takeoff_log'] || []).size,
          'notes' => notes,
          'walls_matched' => pairs.size,
          'walls_in_key' => key['walls'].size
        }
      end
    end
  end
end
