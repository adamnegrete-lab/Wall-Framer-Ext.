# Roof, first version: gable over the test house, trusses at 24" from the gable end, then sheathing.
require 'json'
require_relative 'mock_sketchup'
require_relative '../src/dmacc_wall_framer/main'
include DMACC::WallFramer
M = Sketchup.active_model; V = M.active_view
def chk(c, m) = (puts((c ? 'PASS ' : 'FAIL ') + m); $f = true unless c)
module Sketchup; class Group; def bounds = Geom::BoundingBox.new; end; end
UI.answers[:msg] = IDYES
Project.set_password('t'); Project.unlock('t')
Instructor.draw_test_house
Instructor.frame_floor
Dialogs.open_roof
rd = UI::HtmlDialog.all.reverse.find { |d| d.file.to_s.end_with?('roof.html') }
rd.fire('ready')
chk(rd.last('load')['footprint'].include?("24' 0\" x 16' 0\""), "footprint: #{rd.last('load')['footprint']}")
rd.fire('save_roof', { 'type' => 'gable', 'ridge' => 'long', 'pitch' => 'abc', 'heel' => '4 1/2', 'eave' => '16', 'rake' => '12', 'truss_oc' => '24' })
chk(rd.last('load')['errors'].any? { |e| e.include?('Pitch') }, 'a bad pitch is refused')
rd.fire('save_roof', { 'type' => 'gable', 'ridge' => 'long', 'pitch' => '5/12', 'heel' => '4 1/2', 'eave' => '16', 'rake' => '12', 'truss_oc' => '24' })
pls = Roof.planes
pl = pls.first
run = 96.0 + 16
chk(pls.size == 2 && (pl['len'] - run * Math.sqrt(1 + (5 / 12.0)**2)).abs < 0.01, "gable: two slopes, #{Framing.fmt_len(pl['len'])} eave edge to ridge along the slope")
chk(pl['trusses'].first == 0.75 && pl['trusses'].last == 288 - 0.75 && (pl['trusses'][1] - pl['trusses'][0] - 24).abs < 1e-6, "#{pl['trusses'].size} trusses: end trusses flush with the gable walls, 24\" O.C. from one end")
top = Roof.at(pl, 100, pl['len'])
chk((top.z - (97.125 + 4.5 + 96 * 5 / 12.0)).abs < 0.01 && (top.y - 96).abs < 0.01, "ridge at #{Framing.fmt_len(top.z)} over the middle of the house")
chk(Roof.group, 'roof planes and truss lines drawn')
st = rd.last('load')
chk(st['facts'].include?('Two slopes'), st['facts'])
# sheathing: the answer passes
a = Roof.answer
puts "   answer: first sheet #{Framing.fmt_len(a['first'])}, ridge row #{Framing.fmt_len(a['ridge_rip'])}"
rd.fire('save_roof_sheath', { 'first' => "8'", 'ridge_rip' => Framing.fmt_len(a['ridge_rip']) })
chk(Roof.check.any? { |c| c.include?('not on a truss') }, "a full 8' first sheet from a 12\" rake: joints off the trusses (#{Roof.check.first})")
rd.fire('save_roof_sheath', { 'first' => Framing.fmt_len(a['first']), 'ridge_rip' => '12' })
chk(Roof.check.any? { |c| c.include?('short of the ridge') || c.include?('past the ridge') }, "wrong ridge row: #{Roof.check.first}")
rd.fire('save_roof_sheath', { 'first' => Framing.fmt_len(a['first']), 'ridge_rip' => Framing.fmt_len(a['ridge_rip']) })
chk(Roof.check.empty? && rd.last('load')['check'] == [], 'the right numbers pass')
ss = Roof.sheets(pl)
rows = ss.group_by { |s| s['row'] }
j = rows.values.map { |r| r.sort_by { |s| s['u0'] }[0..-2].map { |s| s['u1'] } }
chk(rows.size >= 3 && (j[0] & j[1]).empty?, "#{rows.size} rows, joints staggered row to row")
sheets_drawn = Roof.group.entities.to_a.grep(Sketchup::Group).size
chk(sheets_drawn == Roof.planes.sum { |p| Roof.sheets(p).size }, "#{sheets_drawn} sheets drawn on both slopes")
rd.fire('save_roof_sheath', { 'first' => "9'", 'ridge_rip' => '6' })
chk(rd.last('load')['errors'].any? { |e| e.include?("only 8'") }, 'a 9\' sheet is refused')
# shed roof: one slope
rd.fire('save_roof', { 'type' => 'shed', 'ridge' => 'long', 'pitch' => '2', 'heel' => '4', 'eave' => '12', 'rake' => '12', 'truss_oc' => '24' })
chk(Roof.planes.size == 1, 'shed: one slope')
# grading: key vs student
key = { 'walls' => [], 'roof' => { 'type' => 'gable', 'pitch' => 5.0, 'heel' => 4.5, 'eave' => 16.0, 'rake' => 12.0 } }
res = AnswerKey.compare(key, DMACC::WallFramer.student_snapshot)
rf = res['sections'].find { |s| s['name'].start_with?('Roof') }
chk(rf && rf['score'] < 100 && res['notes'].any? { |n| n['area'] == 'Roof' && n['text'].include?('Roof type: shed (key gable)') }, "roof graded: #{rf && rf['score']}% #{res['notes'].select { |n| n['area'] == 'Roof' }.map { |n| n['text'] }.first(2)}")
puts($f ? 'SOME FAILED' : 'ALL PASSED')
