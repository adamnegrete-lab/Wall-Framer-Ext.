# Rake walls: a shed side wall on the test house (W-102 sloping from 8' 1-1/8" up to 10' 1-1/8").
require 'json'
require_relative 'mock_sketchup'
require_relative '../src/dmacc_wall_framer/main'
require_relative 'cut_student'
include DMACC::WallFramer
M = Sketchup.active_model; V = M.active_view
def chk(c, m) = (puts((c ? 'PASS ' : 'FAIL ') + m); $f = true unless c)
module Sketchup; class Group; def bounds = Geom::BoundingBox.new; end; end
UI.answers[:msg] = IDYES
Project.set_password('t'); Project.unlock('t')
Instructor.draw_test_house
id = ->(n) { Builder.find_wall(n) }
w2 = id.('W-102')
p2 = Builder.params_of(w2)
puts "   W-102: #{Framing.fmt_len(p2['length'])} long, hook end at the #{Framing.from_end?(p2) ? 'end' : 'start'}"

# turn it into a rake wall through the form
Dialogs.start_wall(w2)
fd = CutStudent.frame_dialog; fd.fire('ready')
fd.fire('set_rake', { 'on' => true })
st = fd.last('load')
chk(st['rake'] && UI.messages.last.include?('special cases'), 'checkbox asks first, then it is a rake wall')
keys = st['cutlist'].map { |r| r['key'] }
chk(keys.include?('rake:hook') && keys.include?('rake:first') && keys.include?('rake:diff') && !keys.include?('common') && !keys.include?('height'),
    "rake rows replace plate height + common studs: #{keys.first(4)}...")
fd.fire('set_row', { 'key' => 'rake:hook', 'v' => "8' 1-1/8\"" })
fd.fire('set_row', { 'key' => 'rake:stop', 'v' => "10' 1-1/8\"" })
p2 = Builder.params_of(w2)
note = fd.last('rowsUpdate')['rows'].find { |r| r['key'] == 'rake:stop' }['note']
chk(Framing.rake?(p2) && (Framing.top_at(p2, Framing.from_end?(p2) ? p2['length'] : 0) - 97.125).abs < 0.01 && note.include?('in 12'), "heights in: #{note}")
pitch = Framing.rake_pitch(p2)
chk((pitch - 24.0 / p2['length'].to_f * 12).abs < 0.01, "pitch #{pitch} in 12")

# fill it like a student: plates (top plate along the slope), corners, layout, first stud + common difference
ans = ->(k) { r = CutList.rows(Builder.params_of(w2)).find { |x| x['key'] == k }; CutList.answer(Builder.params_of(w2), r) }
tp = ans.('plate:TP:1')
chk(CutList.parse_list(tp[0]).sum > p2['length'].to_f + 1, "top plate is cut along the slope: #{tp[0]} (wall #{Framing.fmt_len(p2['length'])})")
%w[plate:BP plate:TP:1].each { |k| a = ans.(k); fd.fire('set_row', { 'key' => k, 'v' => a[0], 'size' => a[1] }) }
fd.fire('save_openings', { 'openings' => [] })
%w[corner:start corner:end oc].each { |k| fd.fire('set_row', { 'key' => k, 'v' => ans.(k)[0] }) }
first = ans.('rake:first')[0]
diff = ans.('rake:diff')[0]
puts "   first stud #{first}, common difference #{diff}, top cut #{Framing.rake_angle(Builder.params_of(w2))} deg"
fd.fire('set_row', { 'key' => 'rake:first', 'v' => first, 'size' => '2x6' })
r = fd.last('rowsUpdate')['rows'].find { |x| x['key'] == 'rake:first' }
chk(r['note'].include?('common difference'), "waits for the common difference: #{r['note']}")
fd.fire('set_row', { 'key' => 'rake:diff', 'v' => diff })
p2 = Builder.params_of(w2)
studs = Builder.work_slots(p2).select { |s| s.kind == :vertical && s.phase == 'commons' }
lens = studs.map { |s| p2['entries'][s.id] && p2['entries'][s.id]['length'] }
chk(lens.all? && lens.uniq.size > 3, "every stud cut to the slope (#{lens.size} studs, #{Framing.fmt_len(lens.min)} to #{Framing.fmt_len(lens.max)})")
chk(studs.all? { |s| (p2['entries'][s.id]['length'] - s.expected['length']).abs <= 1.0 / 16 }, 'right numbers -> every stud right to 1/16"')
# drawn with sloped tops (outline members)
polys = w2.entities.to_a.grep(Sketchup::ComponentInstance).count { |i| i.definition.get_attribute(Builder::DICT, 'key').to_s.start_with?('P|') }
chk(polys >= studs.size + 1, "studs and top plate drawn to the slope (#{polys} shaped pieces)")
fd.fire('build_stand')
chk(Builder.stage(Builder.params_of(w2)) == 'framed' && !Builder.on_table?(w2), 'built and stood up')
ins = Inspector.inspect_wall(Builder.params_of(w2), Builder.params_of(w2)['entries'], student_layout: true)
ins['issues'].reject! { |i| i.slot_id == 'TP:2' }
chk(ins['issues'].empty?, "rake wall passes: #{ins['issues'].map(&:message)}")

# wrong common difference: one clear issue, not a pile
Dialogs.open_frame(w2); fd = CutStudent.frame_dialog
fd.fire('lay_down')
fd.fire('set_row', { 'key' => 'rake:diff', 'v' => Framing.fmt_len(Framing.parse_len(diff) + 0.5) })
ins = Inspector.inspect_wall(Builder.params_of(w2), Builder.params_of(w2)['entries'], student_layout: true)
rk = ins['issues'].select { |i| i.slot_id == 'RAKE:studs' }
chk(rk.size == 1 && ins['issues'].none? { |i| i.slot_id.start_with?('V:') }, "wrong difference -> one Rake studs issue: #{ins['issues'].map(&:message).first(3)}")
fd.fire('set_row', { 'key' => 'rake:diff', 'v' => diff })
fd.fire('set_row', { 'key' => 'rake:angle', 'v' => '30' })
ins = Inspector.inspect_wall(Builder.params_of(w2), Builder.params_of(w2)['entries'], student_layout: true)
chk(ins['issues'].any? { |i| i.slot_id == 'RAKE:angle' } && ins['issues'].none? { |i| i.slot_id == 'RAKE:studs' }, 'right difference again; wrong top cut angle flagged')
fd.fire('set_row', { 'key' => 'rake:angle', 'v' => Framing.rake_angle(Builder.params_of(w2)).to_s })
# can't flip it back to level with the plates in
fd.fire('set_rake', { 'on' => false })
chk(Framing.rake?(Builder.params_of(w2)) && fd.scripts.reverse.find { |x| x.start_with?('setStatus(') }.include?('plates are in'), 'plates in -> stays a rake wall')

# a window in the rake wall: header level, header blocks cut to the slope
p2 = Builder.params_of(w2)
mid = p2['length'].to_f / 2
fd.fire('save_openings', { 'openings' => [{ 'mark' => 'W9', 'type' => 'Window', 'from' => 'hook', 'x_text' => Framing.fmt_len(mid), 'width_text' => '36', 'height_text' => '48', 'sill_text' => '82 1/2', 'header' => '2x10', 'plies' => '3' }] })
chk((fd.last('openingErrors') rescue []).empty?, 'window fits under the slope')
fd.fire('set_row', { 'key' => 'rake:first', 'v' => first, 'size' => '2x6' })
CutList.fill(w2)
p2 = Builder.params_of(w2)
hb = Builder.work_slots(p2).select { |s| s.opening == 'W9' && s.anchor == :top }
hl = hb.map { |s| p2['entries'][s.id] && p2['entries'][s.id]['length'] }
chk(hb.size >= 2 && hl.all? && hl.uniq.size == hb.size, "header blocks cut by the model, each its own length: #{hl.map { |l| Framing.fmt_len(l.to_f) }}")
ins = Inspector.inspect_wall(p2, p2['entries'], student_layout: true)
ins['issues'].reject! { |i| i.slot_id == 'TP:2' }
chk(ins['issues'].empty?, "with the window: passes #{ins['issues'].map(&:message)}")
# a window too tall for the low end
bad = Framing.validate(p2.merge('openings' => [{ 'mark' => 'W8', 'type' => 'Window', 'x' => 10.0, 'width' => 36.0, 'height' => 88.0, 'sill' => 40.0, 'header' => '2x10', 'plies' => 3 }]))
chk(bad.any? { |e| e.include?('sloped top plate') }, "header that won't fit at the low end: #{bad.first}")
fd.fire('build_stand')

# the rest of the house, then double plates: W-102 laps at the same heights, a level wall meeting it high skips
p3 = Builder.params_of(id.('W-103'))
Dialogs.start_wall(id.('W-103')); fd = CutStudent.frame_dialog; fd.fire('ready')
fd.fire('set_row', { 'key' => 'height', 'v' => "10' 1-1/8\"" })
Instructor.frame_floor
chk(Builder.all_walls.all? { |w| Builder.stage(Builder.params_of(w)) == 'framed' }, 'whole floor framed')
tool = Dialogs.tool; Dialogs.activate_tool; tool.set_mode(:dtp)
_ws, _sh, joints = Builder.dtp_context('Level 1')
before = Hash.new { |h, k| h[k] = [] }; joints.each { |j| before[j['through']] << j['butt'] }
depth = Hash.new { |h, k| h[k] = before[k].empty? ? 0 : 1 + before[k].map { |b| h[b] }.max }
Builder.all_walls.sort_by { |w| depth[Builder.params_of(w)['id']] }.each do |w|
  8.times do
    f = Builder.dtp_free(w).first or break
    cut = nil
    err = Builder.place_dtp(w, (f[0] + f[1]) / 2)
    if err == 'SPLICE'
      q = Builder.params_of(w); sp = Builder.dtp_preview(w, (f[0] + f[1]) / 2); ln = (sp['b'] - sp['a']) * Builder.slope(q)
      sl = Builder.slope(q)
      xs = Builder.stud_centers(q).map { |c| Framing.from_end?(q) ? sp['b'] - c : c - sp['a'] }.select { |c| c.positive? && c * sl <= 192 }
      c1 = xs.max * sl
      err = Builder.place_dtp(w, (f[0] + f[1]) / 2, [c1, ln - c1])
    end
    (puts "   note #{Builder.params_of(w)['id']}: #{err}"; break) if err
  end
end
il = Builder.interlock('Level 1')
chk(il.any? { |c| c['skipped'] }, "level wall meeting the rake wall at a different height: no lap needed (#{il.select { |c| c['skipped'] }.map { |c| c['text'] }.first})")
dtp = Builder.params_of(w2)['entries']['TP:2']
chk(dtp && (dtp['length'] - Builder.params_of(w2)['length'] * Framing.rake_sec(Builder.params_of(w2))).abs < 14, "double plate on the rake wall, cut along the slope (#{dtp && Framing.fmt_len(dtp['length'])})")
q3 = Builder.params_of(id.('W-103')); q3['explain'] = { 'height' => 'shed high wall per section 1' }; Builder.set_params(id.('W-103'), q3)
m = Dialogs.inspect_level('Level 1')
puts "   #{m[0, 200]}"
chk(m.include?('passed'), 'whole floor passes with the rake wall and the high wall')
# grade report: rake heights compared to the key
snap = Builder.snapshot_wall(w2)
chk(snap['rake'] == [97.125, 121.125], "snapshot has both heights #{snap['rake']}")
# a stair wall: interior, hooked from the far end, sloping down to a 3' guard height
sw = Builder.create_wall(Geom::Point3d.new(0, 500, 0), Geom::Point3d.new(144, 500, 0), 'Level 1', 'INT 2x4')
q = Builder.params_of(sw); q['layout_from'] = 'end'; Builder.set_params(sw, q)
Dialogs.start_wall(sw); fd = CutStudent.frame_dialog; fd.fire('ready')
fd.fire('set_rake', { 'on' => true })
fd.fire('set_row', { 'key' => 'rake:hook', 'v' => "8' 1-1/8\"" })
fd.fire('set_row', { 'key' => 'rake:stop', 'v' => "3' 6\"" })
q = Builder.params_of(sw)
chk(!CutList.rake_longer?(q) && Framing.rake_tan(q) > 0, "hooked from the high end: studs get shorter away from the hook (#{fd.last('rowsUpdate')['rows'].find { |r| r['key'] == 'rake:stop' }['note']})")
fd.fire('save_openings', { 'openings' => [] })
CutList.fill(sw)
q = Builder.params_of(sw)
ins = Inspector.inspect_wall(q, q['entries'], student_layout: true)
ins['issues'].reject! { |i| i.slot_id == 'TP:2' }
studs = Builder.work_slots(q).select { |x| x.kind == :vertical && x.phase == 'commons' }.map { |x| (q['entries'][x.id] || {})['length'] }
puts "   stage #{Builder.stage(q)}; rows: #{CutList.rows(q).reject { |r| %w[placed none].include?(r['state']) }.map { |r| [r['key'], r['note']] }}" unless studs.all?
studs = studs.compact
chk(Builder.stage(q) == 'framed' && ins['issues'].empty?, "stair wall framed and passes (studs #{Framing.fmt_len(studs.min)} to #{Framing.fmt_len(studs.max)})")
# odd inputs on a fresh rake wall
xw = Builder.create_wall(Geom::Point3d.new(0, 700, 0), Geom::Point3d.new(96, 700, 0), 'Level 1', 'INT 2x4')
Dialogs.start_wall(xw); fd = CutStudent.frame_dialog; fd.fire('ready')
UI.answers[:msg] = IDNO
fd.fire('set_rake', { 'on' => true })
chk(!Framing.rake?(Builder.params_of(xw)), 'answering No leaves it a level wall')
UI.answers[:msg] = IDYES
fd.fire('set_rake', { 'on' => true })
fd.fire('set_row', { 'key' => 'rake:stop', 'v' => '2' })
chk(fd.last('rowsUpdate')['err'].to_s.include?("not a wall height"), "2\" end height refused: #{fd.last('rowsUpdate')['err']}")
fd.fire('set_row', { 'key' => 'rake:stop', 'v' => "3'" })
chk(fd.last('rowsUpdate')['err'].nil?, "3' at the low end is fine")
fd.fire('set_rake', { 'on' => false })
q = Builder.params_of(xw)
chk(!Framing.rake?(q) && (q['height'] - 97.125).abs < 0.01, 'turned back off before the plates: back to the legend height')
# shop drawing, takeoff and the grade report open on a model with rake walls
ok = begin
  Dialogs.open_shop(w2); Dialogs.open_takeoff; t = UI::HtmlDialog.all.last; t.fire('ready') if t.cbs['ready']
  DMACC::WallFramer.report_html(AnswerKey.compare({ 'walls' => [Builder.snapshot_wall(w2)] }, DMACC::WallFramer.student_snapshot), { 'model' => 'k', 'created' => 'now' })
  true
rescue StandardError => e
  puts "   #{e.class}: #{e.message} #{e.backtrace.find { |l| l.include?('dmacc') }}"
  false
end
chk(ok, 'shop drawing, takeoff and grade report work with rake walls')
puts($f ? 'SOME FAILED' : 'ALL PASSED')
