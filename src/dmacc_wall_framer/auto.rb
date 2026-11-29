require 'digest'
require 'securerandom'

module DMACC
  module WallFramer
    # Auto-frame: behind a 6-character PIN the instructor sets in Project Setup.
    # Students still do the wall legend, place the walls, set the plan corners and
    # fill in the Openings table. Auto-frame does the rest of the wall - plates and
    # splices, opening units, corners, layout, studs, cripples, backing - and the
    # double top plates in lap order once every wall on the floor stands.
    # Auto walls re-frame themselves when their openings or heights change, still go
    # through inspection, and are tagged AUTO in the panel, shop drawing and grade report.
    module Auto
      PIN_LEN = 6

      module_function

      # ----- PIN -----

      def pin_set?
        !Project.data['auto_pin'].nil?
      end

      def hash_pin(pin, salt)
        Digest::SHA256.hexdigest("#{salt}:#{pin.to_s.strip.upcase}")
      end

      # Instructor (Project Setup). Blank removes it. Returns an error or nil.
      def set_pin(pin)
        pin = pin.to_s.strip
        if pin.empty?
          Project.update { |d| d.delete('auto_pin'); d.delete('auto_unlocked') }
          return nil
        end
        return "The PIN has to be exactly #{PIN_LEN} characters (letters or numbers)." unless pin =~ /\A[A-Za-z0-9]{#{PIN_LEN}}\z/
        salt = SecureRandom.hex(8)
        Project.update do |d|
          d['auto_pin'] = { 'salt' => salt, 'hash' => hash_pin(pin, salt) }
          d.delete('auto_unlocked')
        end
        nil
      end

      def unlocked?
        pin_set? && Project.data['auto_unlocked'] == true
      end

      # Student types the PIN in the Framing Panel: unlocked in this file from then on.
      def unlock(pin)
        rec = Project.data['auto_pin'] or return false
        ok = hash_pin(pin, rec['salt']) == rec['hash']
        Project.update { |d| d['auto_unlocked'] = true } if ok
        ok
      end

      # ----- walls -----

      def auto?(p)
        p['auto'] == true
      end

      # An auto wall that Auto-frame can still re-frame (PIN still set and unlocked).
      def live?(p)
        auto?(p) && unlocked?
      end

      def level_of(g)
        Builder.params_of(g)['level']
      end

      # Why Auto-frame can't run on this wall yet, or nil.
      def blocker(g)
        p = Builder.params_of(g)
        return 'Auto-frame is locked - enter the PIN first.' unless unlocked?
        return "#{p['id']}: set the plan corners first (Corners tool) - which walls run through comes off the plans." if Builder.open_corners(p).any? && !p['entries']&.any?
        return "#{p['id']}: fill in the Openings table first (Frame Wall form) and save it - even with no openings." unless p['openings_done']
        nil
      end

      # Take every framing piece off (openings, height, rake and type stay) so it can be framed fresh.
      def strip(g)
        p = Builder.params_of(g)
        p['entries'] = {}
        p['cutlist'] = {}
        p['marks'] = []
        %w[oc corners last_inspection].each { |k| p.delete(k) }
        p['flags'] = []
        Builder.set_params(g, p)
      end

      # Frame one wall. Returns an error or nil. Leaves it standing on its line.
      def frame(g, place_plates: true)
        why = blocker(g)
        return why if why
        lv = level_of(g)
        sheathed = Builder.params_of(g)['auto_sheath']
        strip(g)
        p = Builder.params_of(g)
        p['auto'] = true
        Builder.set_params(g, p)
        Builder.refresh_corner_needs(lv)
        CutList.fill(g)
        Builder.stand_up(g) if Builder.on_table?(g)
        Builder.recompute_dtps(lv) # pieces already on (lengths may have changed)
        CutList.fill_sheathing(g) if sheathed && sheathable?(g)
        place_dtps(lv) if place_plates
        left = CutList.rows(Builder.params_of(g)).reject { |r| r['key'].start_with?('sheath:') || %w[placed none].include?(r['state']) }
        left.empty? ? nil : "#{Builder.params_of(g)['id']}: couldn't finish #{left.first(3).map { |r| r['label'] }.join(', ')}."
      end

      # Every wall on this floor. Returns [framed ids, problems].
      def frame_floor(level)
        ws = Builder.level_walls(level)
        done = []
        probs = []
        ws.each do |w|
          err = frame(w, place_plates: false)
          err ? probs << err : done << Builder.params_of(w)['id']
        end
        place_dtps(level)
        [done, probs]
      end

      # Hand control back: every piece stays, the wall is framed by hand from here.
      def off(g)
        p = Builder.params_of(g)
        p.delete('auto')
        p.delete('auto_sheath')
        Builder.set_params(g, p)
      end

      # An auto wall's openings, height or rake changed: frame it again.
      def refresh(g)
        return nil unless g && live?(Builder.params_of(g))
        frame(g)
      end

      # ----- double top plates, in lap order -----

      # Walls that butt into another go first (partitions, butt corners), so the
      # wall they butt into laps over them - same order as on site.
      def lap_order(level)
        _ws, _sh, joints = Builder.dtp_context(level)
        before = Hash.new { |h, k| h[k] = [] }
        joints.each { |j| before[j['through']] << j['butt'] }
        depth = Hash.new { |h, id| h[id] = before[id].empty? ? 0 : 1 + before[id].map { |b| h[b] }.max }
        Builder.level_walls(level).sort_by { |w| q = Builder.params_of(w); [depth[q['id']], q['id']] }
      end

      # Set the open double plate pieces on auto walls, once every wall on the floor stands.
      def place_dtps(level)
        return [] unless Builder.dtp_blockers(level).empty?
        ws = Builder.level_walls(level)
        return [] if ws.any? { |w| Builder.on_table?(w) || Builder.stage(Builder.params_of(w)) != 'framed' }
        probs = []
        lap_order(level).each do |w|
          p = Builder.params_of(w)
          next unless auto?(p) && p['top_plates'].to_i == 2
          20.times do
            free = Builder.dtp_free(w)
            break if free.empty?
            a, b = free.first
            x = (a + b) / 2.0
            sp = Builder.dtp_preview(w, x)
            break unless sp
            len = (sp['b'] - sp['a']) * Builder.slope(p)
            cuts = len > Framing::STOCK_MAX + 1e-6 ? splice(w, sp, len) : nil
            err = Builder.place_dtp(w, x, cuts)
            if err
              probs << "#{p['id']}: #{err}"
              break
            end
          end
        end
        probs
      end

      # Longest first piece (from the arrow end) whose splice lands on a stud, clear of
      # the top plate splices. Same search a framer does with a tape.
      def splice(g, sp, len)
        c = Framing::STOCK_MAX
        while c > 1
          rest = len - c
          return [c, rest] if rest <= Framing::STOCK_MAX && rest.positive? && Builder.dtp_splice_problem(g, sp, [c, rest]).nil?
          c -= 0.125
        end
        nil
      end

      # ----- sheathing -----

      def sheathable?(g)
        p = Builder.params_of(g)
        Framing.sheathable?(p) && Builder.stage(p) == 'framed'
      end

      # Returns an error or nil.
      def sheath(g)
        return 'Auto-sheath is locked - enter the PIN first.' unless unlocked?
        p = Builder.params_of(g)
        return "#{p['id']} doesn't take sheathing (interior or rake wall)." unless Framing.sheathable?(p)
        return "#{p['id']}: frame the wall first - sheathing goes on a framed wall." unless Builder.stage(p) == 'framed'
        CutList.fill_sheathing(g)
        p = Builder.params_of(g)
        p['auto_sheath'] = true
        Builder.set_params(g, p)
        nil
      end

      def sheath_floor(level)
        ws = Builder.level_walls(level).select { |w| Framing.sheathable?(Builder.params_of(w)) }
        return [[], ['No exterior walls on this floor to sheathe.']] if ws.empty?
        done = []
        probs = []
        ws.each { |w| (e = sheath(w)) ? probs << e : done << Builder.params_of(w)['id'] }
        [done, probs]
      end

      # Grade report: which walls the software framed.
      def report_html
        rows = Builder.all_walls.map { |w| Builder.params_of(w) }.select { |p| auto?(p) || p['auto_sheath'] }
        return '<p>None - every wall was framed by hand.</p>' if rows.empty?
        '<ul>' + rows.sort_by { |p| p['id'] }.map do |p|
          what = [auto?(p) ? 'framing' : nil, p['auto_sheath'] ? 'sheathing' : nil].compact.join(' and ')
          "<li>#{p['id']}: AUTO #{what}</li>"
        end.join + '</ul>'
      end
    end
  end
end
