# Auto-frame behind a 6-character PIN: the student does the openings table, Auto-frame
# does the rest (double top plates in lap order), auto walls re-frame on change, still
# pass inspection, can be sheathed, and hand back to the student with every piece kept.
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
lv = Builder.params_of(Builder.all_walls.first)['level']
id = ->(n) { Builder.find_wall(n) }
st = ->(n) { Builder.stage(Builder.params_of(id.(n))) }

# --- instructor sets the PIN in Project Setup ---
Dialogs.open_setup; sd = UI::HtmlDialog.all.last; sd.fire('ready')
sd.fire('set_auto_pin', { 'pin' => '12345' })
chk(!Auto.pin_set? && sd.last('setStatus').to_s.include?('exactly 6'), "5-character PIN refused: #{sd.last('setStatus')}")
sd.fire('set_auto_pin', { 'pin' => 'AB12CD' })
chk(Auto.pin_set? && sd.last('load')['auto_pin'], 'PIN set')
chk(!JSON.generate(Project.data).include?('AB12CD'), 'PIN is not stored as typed')
Project.relock # back to a student

# --- student: Framing Panel ---
Dialogs.open_yard; yd = UI::HtmlDialog.all.last; yd.fire('ready')
chk(yd.last('load')['auto_pin'] && !yd.last('load')['auto_on'], 'panel shows the Auto-frame box, locked')
Dialogs.focus_wall('W-101')
yd.fire('auto', { 'do' => 'wall' })
chk(st.('W-101') != 'framed' && yd.last('setStatus').to_s.include?('locked'), "locked: #{yd.last('setStatus')}")
yd.fire('auto', { 'do' => 'unlock', 'pin' => 'ZZZZZZ' })
chk(!Auto.unlocked? && yd.last('setStatus') == 'Wrong PIN.', 'wrong PIN refused')
yd.fire('auto', { 'do' => 'unlock', 'pin' => 'ab12cd' })
chk(Auto.unlocked? && yd.last('load')['auto_on'], 'unlocked (not case-sensitive), stays unlocked in the file')

# openings table not saved yet: Auto-frame waits for it
yd.fire('auto', { 'do' => 'wall' })
chk(st.('W-101') != 'framed' && yd.last('setStatus').to_s.include?('Openings table'), "needs the openings table first: #{yd.last('setStatus')}")
Builder.all_walls.each { |w| Builder.set_flag(w, 'openings_done', true) }

# one wall
yd.fire('auto', { 'do' => 'wall' })
p1 = Builder.params_of(id.('W-101'))
chk(st.('W-101') == 'framed' && p1['auto'] && !Builder.on_table?(id.('W-101')), "W-101 auto-framed and standing: #{yd.last('setStatus')}")
chk(yd.last('load')['wall']['auto'], 'panel tags it AUTO')
chk(p1['entries']['TP:2'].nil?, 'no double plate yet - the rest of the floor is not standing')

# the whole floor, double plates in lap order
yd.fire('auto', { 'do' => 'floor' })
ws = Builder.level_walls(lv)
chk(ws.all? { |w| Builder.stage(Builder.params_of(w)) == 'framed' && Auto.auto?(Builder.params_of(w)) }, "every wall framed: #{yd.last('setStatus')}")
chk(ws.all? { |w| Builder.dtp_free(w).empty? }, 'double top plates on every wall')
il = Builder.interlock(lv)
chk(il.any? && il.all? { |c| c['ok'] }, "lap order: #{il.count { |c| c['ok'] }}/#{il.size} joints interlocked")
msg = Dialogs.inspect_level(lv)
chk(msg.include?('passed'), "auto walls go through inspection and pass: #{msg}")

# a late change: move W-101's window - the wall re-frames itself, plates stay on
Dialogs.open_frame(id.('W-101')); fd = CutStudent.frame_dialog; fd.fire('ready')
chk(fd.last('load')['auto'], 'Frame Wall form knows the wall is AUTO')
ops = fd.last('load')['openings'].map { |o| o.merge('x_text' => "6'") }
x_before = Builder.params_of(id.('W-101'))['openings'].first['x']
fd.fire('save_openings', { 'openings' => ops })
p1 = Builder.params_of(id.('W-101'))
chk(p1['openings'].first['x'] != x_before && st.('W-101') == 'framed' && !Builder.on_table?(id.('W-101')), 'window moved: W-101 re-framed, still standing')
chk(Builder.dtp_free(id.('W-101')).empty?, 'its double plate is still on')
msg = Dialogs.inspect_level(lv)
chk(msg.include?('passed'), "re-framed wall passes: #{msg}")

# plate height change re-frames too; other rows are Auto-frame's
fd.fire('set_row', { 'key' => 'height', 'v' => '109 1/8' })
p1 = Builder.params_of(id.('W-101'))
chk((p1['height'] - 109.125).abs < 0.01 && st.('W-101') == 'framed', "plate height changed and re-framed (#{fd.last('rowsUpdate')['err'].inspect})")
fd.fire('set_row', { 'key' => 'height', 'v' => '97 1/8' })
key = CutList.rows(p1).find { |r| !%w[height].include?(r['key']) && !r['key'].start_with?('sheath:', 'rake:') }['key']
fd.fire('set_row', { 'key' => key, 'v' => '1' })
chk(fd.last('rowsUpdate')['err'].to_s.include?('auto-framed'), "other rows belong to Auto-frame: #{fd.last('rowsUpdate')['err']}")

# auto-sheath
Dialogs.focus_wall('W-101'); yd.fire('ready')
chk(yd.last('load')['wall']['sheathable'], 'panel offers Auto-sheath on a framed exterior wall')
yd.fire('auto', { 'do' => 'sheath_floor' })
ext = ws.select { |w| Framing.sheathable?(Builder.params_of(w)) }
chk(ext.all? { |w| Framing.sheath_started?(Builder.params_of(w)) && Builder.params_of(w)['auto_sheath'] }, "every exterior wall sheathed: #{yd.last('setStatus')}")
msg = Dialogs.inspect_level(lv)
chk(msg.include?('passed'), "sheathed floor passes: #{msg}")
ops = fd.last('load') && CutStudent.frame_dialog.last('load')['openings'].map { |o| o.merge('x_text' => "10'") }
Dialogs.open_frame(id.('W-101')); fd = CutStudent.frame_dialog; fd.fire('ready')
fd.fire('save_openings', { 'openings' => fd.last('load')['openings'].map { |o| o.merge('x_text' => "10'") } })
chk(Framing.sheath_started?(Builder.params_of(id.('W-101'))), 'sheathing comes back after a re-frame')
msg = Dialogs.inspect_level(lv)
chk(msg.include?('passed'), "still passes after the second change: #{msg}")

# grade report and shop drawing say AUTO
chk(Auto.report_html.include?('W-101: AUTO framing and sheathing'), 'grade report lists auto walls')
chk(Shop.html(Builder.params_of(id.('W-101')), {}).include?('AUTO-FRAMED'), 'shop drawing says AUTO-FRAMED')

# turn it off: every piece stays, the student takes over
n = Builder.params_of(id.('W-101'))['entries'].size
Dialogs.focus_wall('W-101')
yd.fire('auto', { 'do' => 'off' })
p1 = Builder.params_of(id.('W-101'))
chk(!p1['auto'] && p1['entries'].size == n && st.('W-101') == 'framed', 'turned off: pieces kept, wall still framed')
fd.fire('set_row', { 'key' => key, 'v' => '1' })
chk(!fd.last('rowsUpdate')['err'].to_s.include?('auto-framed'), 'rows are the student\'s again')

# PIN removed: auto walls stop re-framing (treated as hand-framed)
Project.unlock('t')
sd.fire('set_auto_pin', { 'pin' => '' })
chk(!Auto.pin_set? && !Auto.live?(Builder.params_of(id.('W-102'))), 'PIN removed: Auto-frame off in this model')
puts($f ? 'SOME FAILED' : 'ALL PASSED')
