# The wall's cut list: one table the student fills in (any order) from the
# plans and their own measurements. Each row goes into the wall as soon as
# the job-site order allows it; a row that has to wait says why. Changing a
# row pulls the old pieces (to the offcut pile) and nails the new ones.
module DMACC
  module WallFramer
    module CutList
      CORNERS = { 'single' => 'Single stud', 'L' => 'L-corner post', 'angled' => 'Angled - full stud, pocket framed on site' }.freeze
      BACKING = { 'flat_2x6' => 'Flat backer - one 2x6', 'flat_2x4' => 'Flat backer - two 2x4s', 'ladder' => 'Ladder blocking' }.freeze
      OCS = %w[12 16 19.2 24].freeze
      STUDS = 'Corners + stud layout'

      module_function

      def applying?
        @applying
      end

      def store(p)
        p['cutlist'] ||= {}
      end

      # ---------- rows ----------

      # [{key, section, label, input, size?, slots}] in build order
      def defs(p, slots = nil)
        slots ||= Builder.work_slots(p)
        rows = []
        add = ->(key, sec, label, input, ids, extra = {}) { rows << { 'key' => key, 'section' => sec, 'label' => label, 'input' => input, 'slots' => ids }.merge(extra) }
        rake = Framing.rake?(p)
        if rake
          add.call('rake:hook', 'Plates', 'Plate height at the hook end', 'rakeh', [])
          add.call('rake:stop', 'Plates', 'Plate height at the stop end (0)', 'rakeh', [])
        else
          add.call('height', 'Plates', 'Plate height', 'height', [])
        end
        add.call('plate:BP', 'Plates', 'Bottom plate', 'lens', ['BP'], 'size' => true)
        add.call('plate:TP:1', 'Plates', rake ? 'Top plate (cut along the slope)' : 'Top plate', 'lens', ['TP:1'], 'size' => true)
        p['openings'].each do |o|
          mk = o['mark']
          sec = "#{mk} - #{o['type'].downcase}, header #{Framing.header_label(o)}"
          mine = slots.select { |s| s.opening == mk }
          ids = ->(&blk) { mine.select(&blk).map(&:id) }
          add.call("king:#{mk}", sec, 'King studs', 'len', ids.call { |s| s.expected['role'] == 'King Stud' }, 'size' => true, 'opening' => mk) unless rake
          add.call("jack:#{mk}", sec, 'Jack studs', 'len', ids.call { |s| s.expected['role'] == 'Jack Stud' }, 'size' => true, 'opening' => mk)
          hdr = ids.call { |s| s.expected['role'] == 'Header' }
          plies = o['plies'].to_i
          add.call("header:#{mk}", sec, plies > 1 ? "Header (#{plies} plies, cut the same)" : 'Header', 'len', hdr, 'opening' => mk,
                                                                                                         'fixed' => Framing.header_label(o))
          if o['type'] == 'Window'
            add.call("sill:#{mk}", sec, 'Rough sill', 'len', ids.call { |s| s.expected['role'] == 'Rough Sill' }, 'size' => true, 'opening' => mk)
            add.call("under:#{mk}", sec, 'Cripples under the sill', 'len',
                     ids.call { |s| s.phase == 'cripples' && s.anchor == :bottom }, 'size' => true, 'opening' => mk, 'layout' => true)
          end
          unless rake # on a rake wall the model cuts these from the common difference
            add.call("above:#{mk}", sec, 'Header blocks (cripples above)', 'len',
                     ids.call { |s| s.phase == 'cripples' && s.anchor == :top }, 'size' => true, 'opening' => mk, 'layout' => true)
          end
        end
        add.call('corner:start', STUDS, 'Corner at the hook end', 'corner', slots.select { |s| s.phase == 'commons' && corner_slot?(s, 'start') }.map(&:id))
        add.call('corner:end', STUDS, 'Corner at the stop end (0)', 'corner', slots.select { |s| s.phase == 'commons' && corner_slot?(s, 'end') }.map(&:id))
        add.call('oc', STUDS, 'Stud spacing (on center)', 'oc', [])
        if rake
          ids = slots.select do |s|
            (s.phase == 'commons' && s.kind != :backing) || s.expected['role'] == 'King Stud' || (s.phase == 'cripples' && s.anchor == :top)
          end.map(&:id)
          add.call('rake:first', STUDS, 'First stud at the hook end (long point)', 'len', ids, 'size' => true)
          add.call('rake:diff', STUDS, 'Common difference (each stud on layout)', 'len', [])
          add.call('rake:angle', STUDS, 'Top cut angle (degrees) - optional', 'angle', [])
        else
          add.call('common', STUDS, 'Common studs (also end studs + corner post pieces)', 'len',
                   slots.select { |s| s.phase == 'commons' && s.kind != :backing }.map(&:id), 'size' => true)
        end
        (p['tee_need'] || []).each do |t|
          add.call("tee:#{t['id']}", STUDS, "Backing where #{t['id']} tees in", 'backing', ["TEE:#{t['id']}"])
        end
        if Framing.sheathable?(p)
          sec = 'Sheathing (after the wall is framed)'
          add.call('sheath:orient', sec, 'Sheets run', 'pick', [], 'opts' => Framing::SHEATH_ORIENT)
          add.call('sheath:sheet', sec, 'Sheet size', 'pick', [], 'opts' => Framing::SHEETS.keys.to_h { |k| [k, "#{k} OSB (7/16\")"] })
          vert = Framing.sheath_val(p, 'orient') != 'h'
          add.call('sheath:first', sec, vert ? 'First sheet width from the hook end' : 'First sheet length from the hook end (bottom row)', 'len', [])
        end
        rows
      end

      def corner_slot?(s, end_name)
        return s.id == "LPOST:#{end_name}" if s.kind == :post
        s.label.start_with?(end_name == 'start' ? 'Wall start' : 'Wall end')
      end

      # Which row a slot belongs to (for clicks in the model).
      def row_for(p, slot_id, corners: true)
        return 'plate:BP' if slot_id == 'BP'
        return 'plate:TP:1' if slot_id == 'TP:1'
        d = defs(p)
        d = d.reject { |r| r['key'].start_with?('corner:') } unless corners
        (d.find { |r| r['key'].start_with?('corner:') && r['slots'].include?(slot_id) } ||
          d.find { |r| r['slots'].include?(slot_id) })&.fetch('key')
      end

      # Rows with the student's values and where each one stands.
      def rows(p)
        slots = Builder.work_slots(p)
        by = slots.to_h { |s| [s.id, s] }
        e = p['entries'] || {}
        st = store(p)
        defs(p, slots).map do |r|
          v = case r['key']
              when 'height' then { 'v' => Framing.fmt_len(p['height'].to_f) }
              when 'rake:hook', 'rake:stop' then { 'v' => Framing.fmt_len(rake_end_h(p, r['key'])) }
              else st[r['key']] || {}
              end
          r = r.merge('value' => v['v'].to_s, 'size_val' => v['size'] || p['stud'])
          r.merge(status(p, r, v, by, e))
        end
      end

      def status(p, r, v, by, e)
        key = r['key']
        if r['input'] == 'height'
          t = Project.wall_type(p['type'])
          th = t && t['height'].to_f
          note = th && (p['height'].to_f - th).abs > 0.01 ? "Changed - the wall legend says #{Framing.fmt_len(th)}." : 'From the wall legend.'
          return { 'state' => 'placed', 'note' => note }
        end
        if r['input'] == 'rakeh'
          return { 'state' => 'placed', 'note' => 'From the plans.' } if key == 'rake:hook'
          longer = rake_longer?(p)
          return { 'state' => 'placed', 'note' => "That's #{Framing.rake_pitch(p)} in 12 - studs get #{longer ? 'longer' : 'shorter'} away from the hook end." }
        end
        if key.start_with?('sheath:')
          return { 'state' => 'todo', 'note' => key == 'sheath:first' ? 'Rip it so the first seam lands on the center of a stud. Corners where this wall butts get wrapped.' : '' } if v['v'].to_s.empty?
          return { 'state' => 'waiting', 'note' => 'Goes on once the wall is framed.' } unless Builder.stage(p) == 'framed'
          return { 'state' => 'placed', 'note' => 'Saved.' } unless key == 'sheath:first'
          ss = Framing.sheath_sheets(p)
          return { 'state' => 'waiting', 'note' => 'Pick how the sheets run and the sheet size too.' } if ss.empty?
          rip = ss.count { |x| x['ripped'] }
          return { 'state' => 'placed', 'note' => "#{ss.size} sheets on (#{ss.size - rip} full, #{rip} cut)." }
        end
        if key == 'rake:diff'
          return { 'state' => 'todo', 'note' => "How much each stud on layout gets #{rake_longer?(p) ? 'longer' : 'shorter'}, stud to stud." } if v['v'].to_s.empty?
          return { 'state' => 'placed', 'note' => 'Saved - the model cuts every stud, king and header block from it.' }
        end
        if r['input'] == 'angle'
          return { 'state' => 'none', 'note' => 'Optional - the angle you set the saw to for the top cuts.' } if v['v'].to_s.empty?
          return { 'state' => 'placed', 'note' => 'Saved.' }
        end
        case r['input']
        when 'corner'
          end_name = key.split(':').last
          return { 'state' => 'todo', 'note' => '' } if v['v'].to_s.empty?
          done = r['slots'].any? && r['slots'].all? { |id| Inspector.slot_done?(by[id], e[id]) }
          return { 'state' => 'placed', 'note' => 'In.' } if done
          st = store(p)
          other = end_name == 'start' ? 'end' : 'start'
          why = if !(st["corner:#{other}"] || {})['v'] then "pick the #{other == 'end' ? 'stop end' : 'hook end'} corner too"
                elsif !(st['oc'] || {})['v'] then 'pick the stud spacing'
                elsif !(st['common'] || {})['v'] && !(st['rake:first'] || {})['v'] then 'type the common stud length'
                elsif !p['openings_done'] then 'enter the openings above first'
                else 'finish the openings first'
                end
          return { 'state' => 'waiting', 'note' => "Goes in with the common studs - #{why}." }
        when 'oc'
          return { 'state' => 'todo', 'note' => '' } if v['v'].to_s.empty?
          return { 'state' => 'placed', 'note' => 'Laid out from the hook end.' } if p['oc']
          return { 'state' => 'waiting', 'note' => 'Enter the openings above first - the layout skips over them.' } unless p['openings_done']
          return { 'state' => 'waiting', 'note' => 'Pick both corners - then the layout goes on the plates.' }
        end
        installed = r['slots'].map { |id| e[id] && Inspector.complete?(e[id]) ? pieces_text(e[id]) : nil }.compact
        have = r['slots'].count { |id| by[id] && Inspector.slot_done?(by[id], e[id]) }
        if v['v'].to_s.empty?
          return { 'state' => installed.any? ? 'placed' : 'todo', 'note' => installed.any? ? "In: #{installed.uniq.join(', ')}" : '' }
        end
        if v['err']
          return { 'state' => 'error', 'note' => v['err'] }
        end
        if r['slots'].empty?
          if r['layout'] && !p['oc']
            return { 'state' => 'waiting', 'note' => 'Lands on your stud layout - fill in the stud spacing and the studs go in first.' }
          end
          return { 'state' => 'none', 'note' => r['layout'] ? 'None on this layout.' : 'Nothing to place yet.' }
        end
        if have == r['slots'].size
          return { 'state' => 'placed', 'note' => r['slots'].size > 1 ? "All #{have} in." : 'In.' }
        end
        if r['input'] == 'lens' && (en = e[r['slots'].first]) && en['full'] == false
          need = p['length'].to_f * (Framing.rake?(p) && r['slots'].first == 'TP:1' ? Framing.rake_sec(p) : 1.0)
          return { 'state' => 'short', 'note' => "Short of the wall end - #{Framing.fmt_len(need - (en['pieces'] || []).sum { |x| x['length'].to_f })} " \
                                                 'still to go. Splice in the next piece (comma between pieces).' }
        end
        why = r['slots'].map { |id| by[id] && !Inspector.slot_done?(by[id], e[id]) ? Builder.gate_reason(p, by[id]) : nil }.compact.first
        if key == 'rake:first' && p['oc'] && !(store(p)['rake:diff'] || {})['v']
          why = 'Type the common difference below - then every stud goes in.'
        end
        if %w[common rake:first].include?(key) && !p['oc']
          st = store(p)
          why = if !p['openings_done'] then 'Waits for the openings - enter them above (or No openings in this wall).'
                elsif !(st['corner:start'] || {})['v'] || !(st['corner:end'] || {})['v'] then 'Pick both corners first.'
                else 'Pick the stud spacing first.'
                end
        end
        { 'state' => 'waiting', 'note' => (have.positive? ? "#{have} of #{r['slots'].size} in. " : '') + (why || 'Waiting.') }
      end

      # Every row the student has to fill has a value (rows with nothing to place don't count).
      def all_filled?(rows)
        rows.all? do |r|
          r['key'].start_with?('sheath:') || # sheathing comes after the wall is built
            !r['value'].to_s.empty? || r['state'] == 'none' || (r['slots'].empty? && %w[len lens].include?(r['input']) && r['key'] != 'rake:diff')
        end
      end

      def pieces_text(en)
        pcs = en['pieces'] || [en]
        return "#{pcs.size} x #{en['size']} x #{Framing.fmt_len(en['length'])}" if pcs.size > 1 && pcs.map { |x| x['length'].to_f.round(3) }.uniq.size == 1
        pcs.map { |x| "#{x['size']} x #{Framing.fmt_len(x['length'])}" }.join(' + ')
      end

      # ---------- setting a row ----------

      # Stores the student's value and places what it can. Returns an error
      # message for a value that can't be read, else nil.
      def set(group, key, text, size = nil)
        return set_height(group, text) if key == 'height'
        return set_rake_height(group, key, text) if %w[rake:hook rake:stop].include?(key)
        p = Builder.params_of(group)
        text = text.to_s.strip
        r = defs(p).find { |x| x['key'] == key } or return 'That row is gone - the wall changed.'
        val = { 'v' => text }
        val['size'] = size if size && !size.to_s.empty?
        unless text.empty?
          case r['input']
          when 'lens'
            lens = parse_list(text)
            return "Couldn't read \"#{text}\". Type each piece, a comma between: 16', 4' 1-1/2\"" unless lens
            if lens.any? { |l| l > Framing::STOCK_MAX + 1e-6 }
              return "Longest plate stock is 16'. Splice it: first piece from the hook end with the splice centered on a stud, " \
                     "then a comma and the rest (like 12' 8\", 7' 4\")."
            end
          when 'len'
            l = Framing.parse_len(text)
            return "Couldn't read \"#{text}\". Try 92 5/8 or 7' 8-5/8\"." unless l && l > 0
            if key == 'sheath:first'
              most = Framing.sheath_val(p, 'orient') == 'h' ? (Framing::SHEETS[Framing.sheath_val(p, 'sheet')] || 96.0) : 48.0
              return "A sheet is only #{Framing.fmt_len(most)} #{most > 48 ? 'long' : 'wide'} - the first one can't be #{Framing.fmt_len(l)}." if l > most + 1e-6
            end
          when 'oc'
            return 'Pick 12, 16, 19.2 or 24.' unless OCS.include?(text)
          when 'corner'
            return 'Pick a corner.' unless CORNERS.key?(text)
          when 'backing'
            return 'Pick the backing.' unless BACKING.key?(text)
          when 'pick'
            return 'Pick one.' unless (r['opts'] || {}).key?(text)
          when 'angle'
            a = Float(text.delete('°').strip, exception: false)
            return "Type the angle in degrees, like 18.4." unless a && a >= 0 && a < 60
          end
        end
        if (why = in_the_way(group, r, text, size))
          return why
        end
        p = Builder.params_of(group)
        st = store(p)
        if text.empty? then st.delete(key) else st[key] = val end
        Builder.set_params(group, p)
        clear_row(group, r) if text.empty?
        apply(group)
        nil
      end

      # Plate height for this wall (a shed's high wall, a taller room). On a standing wall
      # with studs in, lay it back down first - every stud changes.
      def set_height(group, text)
        h = Framing.parse_len(text.to_s.strip)
        return "Couldn't read \"#{text}\". Try 97 1/8 or 8' 1-1/8\"." unless h
        return "That's not a wall height - plate height is floor to the top of the double top plate (like 8' 1-1/8\")." unless h.between?(48, 240)
        p = Builder.params_of(group)
        return nil if (h - p['height'].to_f).abs < 0.001
        studs = Builder.work_slots(p).any? { |s| s.kind == :vertical && Inspector.slot_done?(s, (p['entries'] || {})[s.id]) }
        if studs && !Builder.on_table?(group)
          return "#{p['id']} is standing with studs in - lay it back down (button at the bottom) before changing its plate height."
        end
        t = Project.wall_type(p['type'])
        p['height'] = h
        p['height_custom'] = !(t && (t['height'].to_f - h).abs < 0.001)
        Builder.set_params(group, p)
        Builder.rebuild(group)
        apply(group)
        nil
      end

      # The right answer for a row, from the plans (instructor shortcuts and tests).
      # [value, size] or nil when there's nothing to place yet.
      def answer(p, r)
        slots = Builder.work_slots(p)
        by = slots.to_h { |s| [s.id, s] }
        first = r['slots'].map { |id| by[id] }.compact.first
        case r['input']
        when 'corner'
          need = (p['corner_need'] || {})[r['key'].split(':').last]
          [need && %w[L angled].include?(need['type']) ? need['type'] : 'single']
        when 'oc'
          sp = p['spacing'].to_f
          [sp == sp.round ? sp.round.to_s : sp.to_s]
        when 'backing'
          t = (p['tee_need'] || []).find { |x| "TEE:#{x['id']}" == r['slots'].first }
          return ['ladder'] unless t
          pw = t['a1'].to_f - t['a0'].to_f
          kind = pw <= 4.5 ? 'flat_2x6' : 'flat_2x4'
          tot = Framing::ACTUAL[Builder::FLAT_BACKERS[kind][0]] * Builder::FLAT_BACKERS[kind][1]
          cx = (t['a0'].to_f + t['a1'].to_f) / 2.0
          Builder.backer_blocker(p, cx - tot / 2.0, cx + tot / 2.0) ? ['ladder'] : [kind]
        when 'lens'
          return nil unless first
          len = first.expected['length'].to_f
          pcs = []
          while len > Framing::STOCK_MAX + 1e-6
            pcs << Framing::STOCK_MAX
            len -= Framing::STOCK_MAX
          end
          pcs << len
          [pcs.map { |l| Framing.fmt_len(l) }.join(', '), first.expected['size']]
        when 'angle'
          [Framing.rake_angle(p).to_s]
        when 'pick'
          a = Framing.sheath_answer(p, Builder.work_slots(p))
          [r['key'] == 'sheath:orient' ? a['orient'] : a['sheet']]
        when 'rakeh' then nil
        else
          return [Framing.fmt_len(rake_first(p)), p['stud']] if r['key'] == 'rake:first'
          return [Framing.fmt_len(rake_diff(p))] if r['key'] == 'rake:diff'
          return [Framing.fmt_len(Framing.sheath_answer(p, Builder.work_slots(p))['first'])] if r['key'] == 'sheath:first'
          first ||= slots.find { |s| s.phase == 'commons' && s.kind == :vertical } if r['key'] == 'common'
          return nil unless first
          [Framing.fmt_len(first.expected['length']), first.expected['size']]
        end
      end

      # Fill every empty (or wrong) row with the right answer, as many passes as it takes.
      # Instructor shortcut: the sheathing rows with the plans' answer.
      def fill_sheathing(group)
        p = Builder.params_of(group)
        return unless Framing.sheathable?(p)
        a = Framing.sheath_answer(p, Builder.work_slots(p))
        set(group, 'sheath:orient', a['orient'])
        set(group, 'sheath:sheet', a['sheet'])
        set(group, 'sheath:first', Framing.fmt_len(a['first']))
      end

      def fill(group)
        8.times do
          p = Builder.params_of(group)
          todo = rows(p).reject { |r| (%w[placed none].include?(r['state']) && !r['value'].empty?) || r['key'].start_with?('sheath:') }
                        .select { |r| r['value'].empty? || r['state'] == 'error' }
          moved = false
          todo.each do |r|
            v, size = answer(Builder.params_of(group), r)
            next unless v
            set(group, r['key'], v, size)
            moved = true
          end
          break unless moved
        end
      end

      # A standing wall gets fixed the real way: whatever sits on a piece comes out
      # first (Demo), so a row can't swap a piece out from under the ones on it.
      def in_the_way(group, r, text, size)
        return nil if Builder.on_table?(group) || !%w[len lens].include?(r['input'])
        p = Builder.params_of(group)
        e = p['entries'] || {}
        by = Builder.work_slots(p).to_h { |s| [s.id, s] }
        cur = store(p)[r['key']] || {}
        return nil if cur['v'].to_s == text && (size.nil? || cur['size'].nil? || cur['size'] == size)
        r['slots'].each do |id|
          slot = by[id]
          next unless slot && Inspector.complete?(e[id])
          if id == 'TP:1' && Builder.dtp_piece_at(group, p['length'].to_f / 2.0)
            return 'The double top plate is on this wall. Take it off first (Double Top Plates - click the piece), then change this row.'
          end
          on = Builder.resting_on(p, slot).reject { |s| r['slots'].include?(s.id) }
          next if on.empty?
          what = on.size == 1 ? "The #{on.first.label}" : "#{on.size} pieces (#{on.first(2).map(&:label).join(', ')}#{on.size > 2 ? '...' : ''})"
          return "#{what} #{on.size == 1 ? 'is' : 'are'} on the #{slot.label}. Pull #{on.size == 1 ? 'it' : 'them'} with the Demo tool first, then change this row."
        end
        nil
      end

      def parse_list(text)
        parts = text.split(/[,+;]/).map(&:strip).reject(&:empty?)
        lens = parts.map { |s| Framing.parse_len(s) }
        return nil if lens.empty? || lens.any? { |l| l.nil? || l <= 0 }
        lens
      end

      # A row emptied: its pieces come out.
      def clear_row(group, r)
        case r['input']
        when 'corner'
          p = Builder.params_of(group)
          (p['corners'] || {}).delete(r['key'].split(':').last)
          Builder.set_params(group, p)
        when 'oc'
          pull_layout(group)
          p = Builder.params_of(group)
          p.delete('oc')
          p['marks'] = []
          Builder.set_params(group, p)
        else
          @applying = true
          r['slots'].each { |id| pull(group, id) }
          @applying = false
        end
        orphans(group)
      end

      # ---------- placing ----------

      # Bring the wall in line with its cut list. Runs until nothing more can go in.
      def apply(group)
        Builder.deferring_rebuilds { apply_now(group) }
      end

      def apply_now(group)
        @applying = true
        6.times do
          layout(group)
          orphans(group)
          moved = false
          p = Builder.params_of(group)
          st = store(p)
          defs(p).each do |r|
            v = st[r['key']]
            next unless v && !v['v'].to_s.empty?
            moved |= apply_row(group, r, v)
          end
          break unless moved
        end
        Builder.rebuild(group)
      ensure
        @applying = false
      end

      # corners + O.C. -> p['corners'], p['oc'], layout marks
      def layout(group)
        p = Builder.params_of(group)
        st = store(p)
        corners = (p['corners'] || {}).dup
        %w[start end].each do |en|
          v = st["corner:#{en}"] && st["corner:#{en}"]['v']
          corners[en] = v if CORNERS.key?(v)
        end
        if corners != (p['corners'] || {})
          p['corners'] = corners
          Builder.set_params(group, p)
        end
        oc = st['oc'] && st['oc']['v']
        if oc && OCS.include?(oc) && corners['start'] && corners['end'] && p['openings_done']
          if p['oc'] && (p['oc'].to_f - oc.to_f).abs > 1e-6
            pull_layout(group)
            p = Builder.params_of(group)
          end
          p['oc'] = oc.to_f
          p['marks'] = Framing.auto_marks(p, oc)
          Builder.set_params(group, p)
        end
      end

      # Commons, cripples and backing come out (a new stud layout).
      def pull_layout(group)
        p = Builder.params_of(group)
        was = @applying
        @applying = true
        Builder.work_slots(p).select { |s| %w[commons cripples].include?(s.phase) || s.kind == :backing }.each { |s| pull(group, s.id) }
      ensure
        @applying = was
      end

      # Pieces left on spots that aren't there anymore (an opening moved, a corner changed).
      def orphans(group)
        p = Builder.params_of(group)
        by = Builder.work_slots(p).to_h { |s| [s.id, s] }
        (p['entries'] || {}).each do |id, e|
          next if id == 'TP:2'
          s = by[id]
          # gone, or the spot is a different piece now (a common that ended up under a new window)
          pull(group, id) if s.nil? || (e['role'] && s.kind != :backing && e['role'] != s.expected['role'])
        end
      end

      # Every piece out of a slot.
      def pull(group, id)
        p = Builder.params_of(group)
        e = (p['entries'] || {})[id] or return
        p['entries'].delete(id)
        Builder.set_params(group, p)
      end

      # true if anything changed
      def apply_row(group, r, v)
        moved = false
        err = nil
        return false if v['err'] # a value that didn't go in waits for the student to change it
        p = Builder.params_of(group)
        case r['input']
        when 'backing'
          id = r['slots'].first
          slot = Builder.work_slots(p).find { |s| s.id == id } or return false
          cur = (p['entries'] || {})[id]
          return false if cur && cur['kind'] == v['v']
          return false if Builder.gate_reason(p, slot)
          pull(group, id) if cur
          err = Builder.install_tee(group, id.sub('TEE:', ''), v['v'])
          moved = err.nil?
        when 'len', 'lens'
          return false if r['key'] == 'common' && !p['oc'] # studs go in with the layout
          return apply_rake_studs(group, r, v) if r['key'] == 'rake:first'
          return false if r['key'] == 'rake:diff'
          want_lens = r['input'] == 'lens' ? parse_list(v['v']) : [Framing.parse_len(v['v'])]
          return false unless want_lens
          by = Builder.work_slots(p).to_h { |s| [s.id, s] }
          r['slots'].each do |id|
            slot = by[id] or next
            p = Builder.params_of(group)
            size = r['fixed'] ? slot.expected['size'] : (v['size'] || p['stud'])
            want = if r['input'] == 'lens' then want_lens.map { |l| [size, l] }
                   else Array.new(slot.id.start_with?('HDR:') ? [slot.plies.to_i, 1].max : 1) { [size, want_lens.first] }
                   end
            cur = (e = (p['entries'] || {})[id]) ? (e['pieces'] || [e]).map { |x| [x['size'], x['length'].to_f] } : []
            next if same?(cur, want)
            next if Builder.gate_reason(p, slot)
            pull(group, id) unless cur.empty?
            want.each do |sz, l|
              err = Builder.nail_supplied(group, slot, sz, l)
              break if err
            end
            moved = true
            break if err
          end
        end
        p = Builder.params_of(group)
        st = store(p)
        if st[r['key']]
          if err then st[r['key']]['err'] = err else st[r['key']].delete('err') end
          Builder.set_params(group, p)
        end
        moved && err.nil?
      end

      # ---------- rake walls ----------

      def rake_end_h(p, key)
        hook_start = !Framing.from_end?(p)
        at_start = (key == 'rake:hook') == hook_start
        (at_start ? p['rake']['h0'] : p['rake']['h1']).to_f
      end

      # studs get longer going away from the hook end?
      def rake_longer?(p)
        dir = Framing.from_end?(p) ? -1.0 : 1.0
        Framing.rake_tan(p) * dir > 0
      end

      # the right answers
      def rake_first(p)
        len = p['length'].to_f
        Framing.from_end?(p) ? Framing.rake_stud_at(p, len - Framing::T) : Framing.rake_stud_at(p, 0.0)
      end

      def rake_diff(p)
        Framing.rake_tan(p).abs * (p['oc'] || p['spacing']).to_f
      end

      # Long-point x of the hook-end end stud: where the first stud is measured.
      def rake_x0(p)
        len = p['length'].to_f
        Framing.from_end?(p) ? Framing.rake_long_x(p, len - Framing::T, len) : Framing.rake_long_x(p, 0.0, Framing::T)
      end

      # The length the student's first stud + common difference give a piece at x0..x1.
      def rake_len_for(p, first, diff, slot)
        w = slot.kind == :post ? Framing::ACTUAL[p['stud']] : Framing::T
        xl = Framing.rake_long_x(p, slot.x, slot.x + w)
        sp = (p['oc'] || p['spacing']).to_f
        l = first + (rake_longer?(p) ? 1 : -1) * diff * (xl - rake_x0(p)).abs / sp
        if slot.kind == :vertical && slot.anchor == :top
          # header block: from the header up to the plate, on that same line
          l = l + Framing::T - (slot.z - slot.expected['length'].to_f)
        end
        l
      end

      # First stud + common difference -> every full-height piece and header block on the wall.
      def apply_rake_studs(group, r, v)
        p = Builder.params_of(group)
        return false unless p['oc']
        dv = (store(p)['rake:diff'] || {})['v']
        first = Framing.parse_len(v['v'])
        diff = dv && Framing.parse_len(dv)
        return false unless first && diff
        by = Builder.work_slots(p).to_h { |s| [s.id, s] }
        moved = false
        err = nil
        r['slots'].each do |id|
          slot = by[id] or next
          p = Builder.params_of(group)
          # right first stud + common difference (to a 1/16 tape): every piece is cut to the slope
          right = (first - rake_first(p)).abs <= 1.0 / 16 + 1e-6 && (diff - rake_diff(p)).abs <= 1.0 / 16 + 1e-6
          l = right ? (slot.expected['length'].to_f * 16).round / 16.0 : rake_len_for(p, first, diff, slot).round(4)
          next if l <= 0.5
          size = v['size'] || p['stud']
          cur = (e = (p['entries'] || {})[id]) ? (e['pieces'] || [e]).map { |x| [x['size'], x['length'].to_f] } : []
          next if same?(cur, [[size, l]])
          next if Builder.gate_reason(p, slot)
          pull(group, id) unless cur.empty?
          err = Builder.nail_supplied(group, slot, size, l)
          moved = true
          break if err
        end
        p = Builder.params_of(group)
        st = store(p)
        if st[r['key']]
          if err then st[r['key']]['err'] = err else st[r['key']].delete('err') end
          Builder.set_params(group, p)
        end
        moved && err.nil?
      end

      # Heights at each end, from the plans. Standing with studs in: lay it down first.
      def set_rake_height(group, key, text)
        h = Framing.parse_len(text.to_s.strip)
        return "Couldn't read \"#{text}\". Try 97 1/8 or 8' 1-1/8\"." unless h
        return "That's not a wall height - plate height is floor to the top of the top plates." unless h.between?(36, 288)
        p = Builder.params_of(group)
        return nil if (h - rake_end_h(p, key)).abs < 0.001
        studs = Builder.work_slots(p).any? { |s| s.kind == :vertical && Inspector.slot_done?(s, (p['entries'] || {})[s.id]) }
        if studs && !Builder.on_table?(group)
          return "#{p['id']} is standing with studs in - lay it back down (button at the bottom) before changing its heights."
        end
        at_start = (key == 'rake:hook') == !Framing.from_end?(p)
        p['rake'][at_start ? 'h0' : 'h1'] = h
        p['height'] = [p['rake']['h0'], p['rake']['h1']].max
        test = p.merge({})
        return "That makes the studs too short at the low end." if Framing.stud_length(test) < 12
        Builder.set_params(group, p)
        Builder.rebuild(group)
        apply(group)
        nil
      end

      # "This is a rake wall": only before the plates go in.
      def set_rake(group, on)
        p = Builder.params_of(group)
        return nil if on == Framing.rake?(p)
        e = p['entries'] || {}
        if %w[BP TP:1].any? { |id| Inspector.complete?(e[id]) }
          return "#{p['id']}'s plates are in - take them out (empty the plate rows) before changing it to #{on ? 'a rake wall' : 'a level wall'}."
        end
        if on
          p['rake'] = { 'h0' => p['height'].to_f, 'h1' => p['height'].to_f }
        else
          p.delete('rake')
          t = Project.wall_type(p['type'])
          p['height'] = t['height'].to_f if t && t['height']
          p.delete('height_custom')
        end
        st = store(p)
        %w[common rake:first rake:diff rake:angle].each { |k| st.delete(k) }
        st.keys.grep(/\A(king|above):/).each { |k| st.delete(k) }
        Builder.set_params(group, p)
        pull_layout(group) if Builder.params_of(group)['oc']
        p = Builder.params_of(group)
        Builder.work_slots(p).select { |s| s.expected['role'] == 'King Stud' }.each { |s| pull(group, s.id) }
        Builder.rebuild(group)
        apply(group)
        nil
      end

      def same?(a, b)
        a.size == b.size && a.zip(b).all? { |(s1, l1), (s2, l2)| s1 == s2 && (l1 - l2).abs < 1.0 / 64 }
      end

      # The Demo tool pulled a piece: its row empties so the table matches the wall.
      def forget(p, slot_id)
        return if applying?
        st = p['cutlist'] or return
        key = row_for(p, slot_id, corners: false) or return
        st.delete(key)
      end
    end
  end
end
