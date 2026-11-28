# Wall sheathing on the test house: vertical 4x9s, first sheet ripped to land on a stud,
# corners wrapped where a wall butts, openings cut out, the inspector checks seams and coverage.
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
Instructor.frame_floor
sheets = ->(g) { g.entities.to_a.grep(Sketchup::Group).select { |x| x.get_attribute(Builder::DICT, 'sheathing') } }
ins = ->(g) { q = Builder.params_of(g); r = Inspector.inspect_wall(q, q['entries'], student_layout: true); r['issues'].reject { |i| i.slot_id == 'TP:2' } }
w1 = id.('W-101'); w2 = id.('W-102'); w5 = id.('W-105')
p1 = Builder.params_of(w1); p2 = Builder.params_of(w2)
chk(p1['sheath_ext'] == { 'start' => 0.0, 'end' => 0.0 } && p2['sheath_ext']['start'] > 5.9 && p2['sheath_ext']['end'] > 5.9,
    "through wall flush, butt wall wraps both corners (#{p2['sheath_ext']})")
chk(CutList.rows(Builder.params_of(w5)).none? { |r| r['key'].start_with?('sheath:') }, 'interior walls get no sheathing rows')
chk(CutList.rows(p1).any? { |r| r['key'] == 'sheath:first' } && Dialogs.ready_to_build?(p1), 'sheathing rows do not hold up Build and stand')

# W-101 (runs through): vertical 4x9, full 4' first sheet lands on a stud at 48"
Dialogs.open_frame(w1); fd = CutStudent.frame_dialog; fd.fire('ready')
fd.fire('set_row', { 'key' => 'sheath:orient', 'v' => 'v' })
fd.fire('set_row', { 'key' => 'sheath:sheet', 'v' => '4x9' })
fd.fire('set_row', { 'key' => 'sheath:first', 'v' => "4'" })
r = fd.last('rowsUpdate')['rows'].find { |x| x['key'] == 'sheath:first' }
n = sheets.(w1).size
chk(n == 6 && r['note'].include?('6 sheets'), "W-101: #{r['note']}")
chk(ins.(w1).none? { |i| i.slot_id.start_with?('SHEATH') }, "W-101 sheathing passes: #{ins.(w1).map(&:message)}")
ss = Framing.sheath_sheets(Builder.params_of(w1))
chk(ss.all? { |x| x['z0'] < 0 && (x['z1'] - 97.125).abs < 0.01 }, '9\' sheets: top flush with the plates, lapping down past the bottom plate')

# W-102 (butts both ends): a full 4' first sheet puts the seam off the studs
Dialogs.open_frame(w2); fd = CutStudent.frame_dialog; fd.fire('ready')
fd.fire('set_row', { 'key' => 'sheath:orient', 'v' => 'v' })
fd.fire('set_row', { 'key' => 'sheath:sheet', 'v' => '4x9' })
fd.fire('set_row', { 'key' => 'sheath:first', 'v' => "4'" })
bad = ins.(w2).find { |i| i.slot_id == 'SHEATH:seams' }
chk(bad, "W-102 with a full first sheet: #{bad && bad.message}")
Dialogs.inspect_group(w2)
chk(Builder.params_of(w2)['flags'].any? { |f| f.start_with?('SHEATH:') }, 'the sheets with a seam off the stud show red')
ans = Framing.sheath_answer(Builder.params_of(w2))
fd.fire('set_row', { 'key' => 'sheath:first', 'v' => Framing.fmt_len(ans['first']) })
chk(ins.(w2).none? { |i| i.slot_id.start_with?('SHEATH') }, "ripped to #{Framing.fmt_len(ans['first'])} (the corner adds #{Framing.fmt_len(Builder.params_of(w2)['sheath_ext']['start'])}): seams on studs")
# 4x8 is too short for this wall
fd.fire('set_row', { 'key' => 'sheath:sheet', 'v' => '4x8' })
chk(ins.(w2).any? { |i| i.slot_id == 'SHEATH:short' }, '8\' sheets on an 8\' 1-1/8" wall: stops short of the bottom plate')
fd.fire('set_row', { 'key' => 'sheath:first', 'v' => "5'" })
chk(fd.last('rowsUpdate')['err'].to_s.include?('only 4'), "a 5' wide first sheet is refused: #{fd.last('rowsUpdate')['err']}")
# horizontal: 4' rows from the bottom up, joints staggered
fd.fire('set_row', { 'key' => 'sheath:orient', 'v' => 'h' })
fd.fire('set_row', { 'key' => 'sheath:first', 'v' => Framing.fmt_len(ans['first'] + 48) })
hs = Framing.sheath_sheets(Builder.params_of(w2))
rows = hs.group_by { |x| x['row'] }
j0 = Framing.sheath_seams(rows[0]); j1 = Framing.sheath_seams(rows[1])
chk(rows.size == 3 && (j0 & j1).empty?, "horizontal: #{rows.size} rows (top row ripped), joints staggered")
# openings come out of the sheets
w3 = id.('W-103')
Dialogs.open_frame(w3); fd = CutStudent.frame_dialog; fd.fire('ready')
CutList.fill_sheathing(w3)
holes = sheets.(w3).sum { |g| g.entities.to_a.grep(Sketchup::Face).size - 1 }
chk(holes >= 1, "door cut out of the sheets on W-103 (#{holes} cutout#{holes == 1 ? '' : 's'})")
chk(ins.(w3).none? { |i| i.slot_id.start_with?('SHEATH') }, "W-103 answer passes: #{ins.(w3).map(&:message)}")
# the instructor shortcut sheathes the whole floor, and it passes
Dialogs.focus_wall('W-101'); Instructor.sheath_floor
ext = Builder.all_walls.select { |w| Framing.sheathable?(Builder.params_of(w)) }
chk(ext.all? { |w| sheets.(w).any? }, "every exterior wall sheathed (#{ext.size})")
chk(ext.all? { |w| ins.(w).none? { |i| i.slot_id.start_with?('SHEATH') } }, "the plans' answer passes everywhere: #{ext.flat_map { |w| ins.(w).map(&:message) }.first(2)}")
# sheathing follows the wall: laid back down it comes along; a new opening gets cut out
Dialogs.open_frame(w1); fd = CutStudent.frame_dialog; fd.fire('ready')
fd.fire('lay_down')
chk(Builder.on_table?(w1) && sheets.(w1).any?, 'laid back down: the sheathing comes along on the table')
before = sheets.(w1).sum { |g| g.entities.to_a.grep(Sketchup::Face).size }
ops = fd.last('load')['openings']
fd.fire('save_openings', { 'openings' => ops + [{ 'mark' => 'W7', 'type' => 'Window', 'from' => 'hook', 'x_text' => "16'", 'width_text' => '24', 'height_text' => '36', 'sill_text' => '82 1/2', 'header' => '2x10', 'plies' => '3' }] })
CutList.fill(w1)
after = sheets.(w1).sum { |g| g.entities.to_a.grep(Sketchup::Face).size }
chk(after > before, "a window added later gets cut out of the sheets (#{before} -> #{after} faces)")
puts($f ? 'SOME FAILED' : 'ALL PASSED')
