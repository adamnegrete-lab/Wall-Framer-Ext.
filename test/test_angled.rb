# Angled walls: a 24x16 house with a 45-degree bay on the front, drawn in Place Walls with
# typed angles. Angled corners need no through/butt decision; plates are mitered to the
# point; the first stud is a full stud as close to the corner as it fits; the pocket is
# framed on site (no lap check); sheathing runs to the outside point.
require 'json'
require_relative 'mock_sketchup'
require_relative '../src/dmacc_wall_framer/main'
require_relative 'cut_student'
include DMACC::WallFramer
M = Sketchup.active_model; V = M.active_view
def chk(c, m) = (puts((c ? 'PASS ' : 'FAIL ') + m); $f = true unless c)
module Sketchup; class Group; def bounds = Geom::BoundingBox.new; end; end
UI.answers[:msg] = IDYES

# --- pure corner math: left turn (outside long) and right turn (inside long) ---
d = 3.5
ws = [{ 'id' => 'A', 'p1' => [0, 0], 'p2' => [100, 0], 'depth' => d }, { 'id' => 'B', 'p1' => [100, 0], 'p2' => [150, 50], 'depth' => d },
      { 'id' => 'C', 'p1' => [0, 0], 'p2' => [100, 0], 'depth' => d }, { 'id' => 'D', 'p1' => [100, 0], 'p2' => [150, -50], 'depth' => d }]
out, cs = Corners.resolve(ws[0, 2])
c = d * Math.tan(Math::PI / 8)
chk(cs.first['status'] == 'angled' && out['A']['miter']['end'] == { 'cut' => c.round(4), 'face' => 'in' } && (out['A']['e'] - 100).abs < 1e-6,
    "left turn: plates to the outside point, inside face cut back #{c.round(3)}\" (#{out['A']})")
out, = Corners.resolve(ws[2, 2])
chk(out['C']['miter']['end']['face'] == 'out' && (out['C']['e'] - (100 + c)).abs < 1e-4,
    "right turn: inside face is the long point (#{out['C']['e'].round(3)}), outside cut back")

# --- draw the house with typed angles ---
Project.set_password('t'); Project.unlock('t')
lv = Project.data['levels'].first['name']
ext = (Project.data['wall_types'].find { |t| t['function'].to_s.downcase.start_with?('ext') })['name']
t = DrawWallTool.new(lv, ext)
t.activate
t.onLButtonDown(0, 0, 0, V)
t.onMouseMove(0, 30, 0, V); t.onUserText("6'", V)                    # front, west of the bay
t.onUserText('<-45', V)                                              # bay side: 45 right (out)
chk(t.instance_variable_get(:@lock) && Sketchup.status_text.include?('45° right'), "typed angle locks the direction: #{Sketchup.status_text[0, 60]}")
t.onMouseMove(0, 90, -20, V); t.onUserText('33.941125', V)
t.onUserText("4' <45", V)                                            # bay front: length and angle in one go
t.onUserText('33.941125 <45', V)                                     # bay side back in
t.onUserText("10' <-45", V)                                          # front, east of the bay
t.onMouseMove(0, 288, 40, V); t.onUserText("16'", V)
t.onMouseMove(0, 250, 192, V); t.onUserText("24'", V)
t.onMouseMove(0, 0, 150, V); t.onLButtonDown(0, 0, 0, V)             # close on the first point
walls = Builder.all_walls.sort_by { |w| Builder.params_of(w)['id'] }
ids = walls.map { |w| Builder.params_of(w)['id'] }
chk(walls.size == 8, "8 walls drawn: #{ids.join(' ')}")
id = ->(n) { Builder.find_wall(n) }
pp = ->(n) { Builder.params_of(id.(n)) }
_, cs = Builder.plan_corners(lv)
chk(cs.count { |x| x['status'] == 'angled' } == 4, "4 angled corners found (#{cs.map { |x| x['status'] }.tally})")
chk(%w[W-102 W-103 W-104].all? { |n| Builder.open_corners(pp.(n)).empty? }, 'the bay walls need nothing from the Corners tool')
chk(pp.('W-101')['miter']['end']['face'] == 'out' && pp.('W-103')['miter']['start']['face'] == 'in',
    'right turn into the bay: outside short; left turn: inside short')

# square corners like the test house: front pieces and back run through, sides butt
{ 'W-101' => 'through', 'W-105' => 'through', 'W-106' => 'butt', 'W-107' => 'through', 'W-108' => 'butt' }.each { |n, r| Builder.set_run(id.(n), r) }
Builder.resolve_layout(lv)
chk(walls.all? { |w| Builder.open_corners(Builder.params_of(w)).empty? }, 'every corner settled')
Builder.refresh_corner_needs(lv)
p3 = pp.('W-103')
chk(p3['corner_need']['start']['type'] == 'angled' && p3['corner_need']['end']['type'] == 'angled', 'bay front: both ends are angled corners')
chk((p3['length'] - 48.0).abs < 0.01, "bay front measures 4' at the long point (#{Framing.fmt_len(p3['length'])})")

# the slots: full stud as close to the point as it fits
sl = Framing.slots(p3)
st = sl.find { |s| s.label.start_with?('Wall start') }
en = sl.find { |s| s.label.start_with?('Wall end') }
c = Framing.depth(p3) * Math.tan(Math::PI / 8)
chk((st.x - c).abs < 0.01 && (en.x - (48 - 1.5 - c)).abs < 0.01, "end studs at #{st.x} and #{en.x} (full stud, square to the wall, at the angle)")
chk(st.label.include?('at the angle'), "labeled: #{st.label}")

# openings on the bay front, the window wall; the rest of the house from draw_test_house's numbers
Instructor.add_opening(id.('W-103'), 'W1', 'Window', 24, 24, 48, 82.5)
Instructor.add_opening(id.('W-107'), 'D1', 'Door', 144, 38, 82.5, nil)
walls.each { |w| Builder.set_flag(w, 'openings_done', true) }

# the corner row answers "angled"; picking single there is an inspection issue
rows = CutList.rows(Builder.params_of(id.('W-103')))
r = rows.find { |x| x['key'] == 'corner:start' }
chk(CutList.answer(Builder.params_of(id.('W-103')), r) == ['angled'], 'corner row answer: angled')

# frame it all (Auto-frame = the right answers), double plates, inspection
Auto.set_pin('ANGLE1'); Auto.unlock('ANGLE1')
done, probs = Auto.frame_floor(lv)
chk(probs.empty? && done.size == 8, "framed: #{done.size} walls #{probs}")
il = Builder.interlock(lv)
bay = %w[W-101 W-102 W-103 W-104 W-105]
chk(il.none? { |j| bay.include?(j['joint']['butt']) && bay.include?(j['joint']['through']) }, "no lap check at the angled corners (#{il.size} square joints checked)")
chk(il.all? { |j| j['ok'] }, 'square corners interlock')
p3 = pp.('W-103')
chk(p3['entries']['TP:2'] && p3['entries']['TP:2']['segs'] == [[0.0, 48.0]], "bay double plate is one piece, point to point: #{p3['entries']['TP:2'] && p3['entries']['TP:2']['segs']}")
msg = Dialogs.inspect_level(lv)
chk(msg.include?('passed'), "inspection: #{msg}")

# mitered plates in the model
plan = ->(n, sid) { q = Builder.params_of(id.(n)); sl = Builder.work_slots(q).find { |s| s.id == sid }; Framing.members_for_entry(q, sl, q['entries'][sid]) }
bp = plan.('W-103', 'TP:1').first
chk(bp.plan && bp.plan.map { |x, y| [x.round(3), y.round(3)] } == [[0.0, 0.0], [48.0, 0.0], [(48 - c).round(3), Framing.depth(p3)], [c.round(3), Framing.depth(p3)]],
    "top plate mitered both ends: #{bp.plan&.map { |x, y| [x.round(2), y.round(2)] }}")
b1 = plan.('W-101', 'BP').last
chk(b1.plan && b1.plan[1][0] < b1.plan[2][0], 'W-101 bottom plate: outside face short at the bay (right turn)')
lab = id.('W-102').entities.to_a.select { |e| e.name.to_s.include?('framed on site') }
chk(lab.size == 1, 'pocket labeled "Angled corner: framed on site"')

# picking the wrong corner type is caught
g3 = id.('W-103')
q = Builder.params_of(g3); q['corners'] = q['corners'].merge('start' => 'single'); Builder.set_params(g3, q)
iss = Inspector.inspect_wall(q, q['entries'])['issues']
chk(iss.any? { |i| i.slot_id == 'CORNER:start' && i.message.include?('angled') }, 'single stud at an angled corner: flagged')
q['corners'] = q['corners'].merge('start' => 'angled'); Builder.set_params(g3, q)
g6 = id.('W-106'); q6 = Builder.params_of(g6); q6['corners'] = q6['corners'].merge('end' => 'angled'); Builder.set_params(g6, q6)
iss = Inspector.inspect_wall(q6, q6['entries'])['issues']
chk(iss.any? { |i| i.slot_id == 'CORNER:end' && i.message.include?('square') }, 'angled at a square corner: flagged')
q6['corners'] = q6['corners'].merge('end' => Auto.respond_to?(:x) ? nil : CutList.answer(q6, CutList.rows(q6).find { |x| x['key'] == 'corner:end' }).first)
Builder.set_params(g6, q6)

# sheathing: to the outside point
p1 = pp.('W-101')
chk(p1['sheath_ext']['end'] < 0 && p3['sheath_ext'] == { 'start' => 0.0, 'end' => 0.0 }, "sheathing ends at the outside point (W-101 end #{p1['sheath_ext']['end']})")
Auto.sheath_floor(lv)
msg = Dialogs.inspect_level(lv)
chk(msg.include?('passed'), "sheathed and inspected: #{msg}")

# Place Walls snaps to 45 and 22-1/2 off the last wall
t2 = DrawWallTool.new(lv, ext)
t2.instance_variable_set(:@start, Geom::Point3d.new(0, 0, 0))
t2.instance_variable_set(:@prev, id.('W-101'))
a = 21.0 * Math::PI / 180
t2.direction_snap(Geom::Point3d.new(100 * Math.cos(a), 100 * Math.sin(a), 0))
chk(t2.instance_variable_get(:@snap) == :'turn22.5', "21 deg snaps to 22½ off the last wall (#{t2.instance_variable_get(:@snap)})")
a = -46.5 * Math::PI / 180
t2.direction_snap(Geom::Point3d.new(100 * Math.cos(a), 100 * Math.sin(a), 0))
chk(%i[turn-45.0 diag].include?(t2.instance_variable_get(:@snap)), "-46.5 deg snaps to 45 right (#{t2.instance_variable_get(:@snap)})")
chk(t2.parse_angle("8' 6\" <22.5") == ["8' 6\"", 22.5] && t2.parse_angle('45°') == [nil, 45.0] && t2.parse_angle("8'").nil?, 'typed angle formats')
puts($f ? 'SOME FAILED' : 'ALL PASSED')
