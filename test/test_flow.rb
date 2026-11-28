# One-page form extras: header table, layout start label, Build and stand, Continue framing, Frame next wall.
require 'json'
require_relative 'mock_sketchup'
require_relative '../src/dmacc_wall_framer/main'
require_relative 'cut_student'
include DMACC::WallFramer
M = Sketchup.active_model; V = M.active_view
def chk(c, m) = (puts((c ? 'PASS ' : 'FAIL ') + m); $f = true unless c)
module Sketchup; class Group; def bounds = Geom::BoundingBox.new; end; end
t = DrawWallTool.new('Level 1', 'EXT 2x6'); t.activate
t.onLButtonDown(0, 0, 0, V)
[[100, 0, "16'"], [192, 80, "12'"], [50, 144, "16'"], [0, 70, "12'"]].each { |x, y, l| t.onMouseMove(0, x, y, V); t.onUserText(l, V) }
id = ->(n) { Builder.find_wall(n) }
Builder.set_run(id.('W-101'), 'through'); Builder.set_run(id.('W-103'), 'through')
Builder.resolve_layout('Level 1'); Builder.refresh_corner_needs
Dialogs.open_yard; Dialogs.activate_tool; tool = Dialogs.tool; tool.activate
w1 = id.('W-101')
tool.to_table(w1)
label = ->(g) { g.entities.to_a.any? { |e| e.respond_to?(:name) && e.name.to_s.include?('on the framing table') } }
ghost = ->(i) { M.entities.grep(Sketchup::Group).find { |e| e.get_attribute(Builder::DICT, 'ghost') == i } }
chk(label.(w1), 'wall name under the table while the wall is on it')
gh = ghost.('W-101')
chk(gh && gh.transformation.origin.distance(Builder.home(w1).origin) < 0.01 && gh.entities.to_a.size >= 5, 'chalk lines left on the deck where W-101 goes')
fd = CutStudent.frame_dialog; fd.fire('ready')
st = fd.last('load')
chk(st['header_tables'] && st['header_tables']['roof'].size == st['header_tables']['openings'].size, 'header table ships with the form (no import needed)')
chk(st['header_choices'].none? { |c| c.include?('RFI') }, 'no RFI option in the header list')
chk(st['start_side'] == 'left', 'form says which end the layout starts from')
chk(!st['ready_to_build'], 'Build and stand wall hidden while rows are empty')
fd.fire('save_openings', { 'pos_mode' => 'center', 'openings' => [] })
CutStudent.fill(w1)
fd.fire('ready')
chk(fd.last('load')['ready_to_build'], 'every row filled -> Build and stand wall offered')
fd.fire('build_stand')
chk(!Builder.on_table?(w1) && Builder.framed_and_standing?(w1), 'Build and stand wall: framed and standing on its line')
chk(!label.(w1) && !ghost.('W-101'), 'standing up: name back over the wall, chalk-line outline gone')
# Frame next wall: counterclockwise from W-101
fd.fire('frame_next'); fd.fire('ready')
chk(fd.last('load')['wall']['id'] == 'W-102' && Builder.on_table?(id.('W-102')), "Frame next wall -> W-102 on the table (#{fd.last('load')['wall']['id']})")
# tape, then Continue framing puts the table view back
DMACC::WallFramer.tape_tool
called = false
Views.define_singleton_method(:table) { |_g| called = true }
fd.fire('continue')
chk(called && Dialogs.tool.is_a?(GuidedTool), 'Continue framing: back in the Frame tool, looking down on the table')
# half-framed wall: Frame next wall puts it back unfinished and moves on
fd.fire('frame_next'); fd.fire('ready')
chk(fd.last('load')['wall']['id'] == 'W-103' && !Builder.on_table?(id.('W-102')), 'unfinished wall goes back on its line, next one comes up')
# level inspection gate
chk(Dialogs.inspect_level('Level 1').include?('W-102 (not framed)'), 'inspection lists what is still open')
# the Header table button opens the form without moving anything; typing a row puts the wall on the table
w4 = id.('W-104')
Dialogs.focus_wall('W-104'); DMACC::WallFramer.header_table_tool
fd = UI::HtmlDialog.all.reverse.find { |d| d.file.to_s.end_with?('frame.html') }
chk(fd.last('load')['show_header_table'] && !Builder.on_table?(w4), 'Header Table button: form opens on the table, wall stays put')
fd.fire('set_row', { 'key' => 'plate:BP', 'v' => "12'", 'size' => '2x6' })
chk(Builder.on_table?(w4) && Builder.table_walls.size == 1, 'typing a cut length puts the wall on the framing table first')
# Cut List button: straight to the table
w2 = id.('W-102'); Dialogs.focus_wall('W-102'); DMACC::WallFramer.cut_list_tool
chk(Builder.on_table?(w2) && Builder.table_walls.size == 1, 'Cut List button takes the wall to the table (the other one goes back on its line)')
# plate height: a taller wall (high side of a shed)
fd = UI::HtmlDialog.all.reverse.find { |d| d.file.to_s.end_with?('frame.html') }
h0 = Builder.params_of(w2)['height'].to_f
fd.fire('set_row', { 'key' => 'height', 'v' => "9' 1-1/8\"" })
q = Builder.params_of(w2)
tp = Builder.work_slots(q).find { |x| x.id == 'TP:1' }
chk((q['height'] - 109.125).abs < 0.01 && q['height_custom'] && (Framing.stud_length(q) - (109.125 - 4.5)).abs < 0.01, "plate height 9' 1-1/8\": studs now #{Framing.fmt_len(Framing.stud_length(q))}")
chk(fd.last('rowsUpdate')['rows'].find { |r| r['key'] == 'height' }['note'].include?('Changed - the wall legend says'), 'row says it was changed from the wall type')
Builder.sync_type(Project.wall_type(q['type']))
chk((Builder.params_of(w2)['height'] - 109.125).abs < 0.01, 'editing the wall type keeps this wall\'s plate height')
r = CutList.rows(Builder.params_of(w2)).find { |x| x['key'] == 'common' }
chk(CutList.answer(Builder.params_of(w2), r)[0] == Framing.fmt_len(109.125 - 4.5), 'common stud answer follows the plate height')
# standing with studs in: lay it down first
w1p = Builder.params_of(w1)
Dialogs.open_frame(w1); fd = UI::HtmlDialog.all.reverse.find { |d| d.file.to_s.end_with?('frame.html') }
fd.fire('set_row', { 'key' => 'height', 'v' => "9'" })
chk(Builder.params_of(w1)['height'] == w1p['height'] && fd.last('rowsUpdate')['err'].to_s.include?('lay it back down'), "standing wall: #{fd.last('rowsUpdate')['err']}")
puts($f ? 'SOME FAILED' : 'ALL PASSED')
