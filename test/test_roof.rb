# Roof: stick-framed gable over the test house - rafter worksheet, framing at the student's numbers, then sheathing.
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
chk(pl['trusses'].first == 0.75 && pl['trusses'].last == 288 - 0.75 && (pl['trusses'][1] - pl['trusses'][0] - 24).abs < 1e-6, "#{pl['trusses'].size} rafters: gable rafters flush with the gable walls, 24\" O.C. from one end")
top = Roof.at(pl, 100, pl['len'])
chk((top.z - (97.125 + 4.5 + 96 * 5 / 12.0)).abs < 0.01 && (top.y - 96).abs < 0.01, "ridge at #{Framing.fmt_len(top.z)} over the middle of the house")
st = rd.last('load')
chk(st['facts'].include?('Two slopes') && st['facts'].include?('13.00'), st['facts'])

# --- rafter worksheet ---
chk(st['rafters'].map { |r| r['key'] } == %w[size ridge run line tail ridge_h], "rafter rows: #{st['rafters'].map { |r| r['label'] }.join(', ')}")
rd.fire('save_roof_sheath', { 'first' => '4', 'ridge_rip' => '4' })
chk(rd.last('load')['errors'].any? { |e| e.include?('rafter worksheet') }, 'sheathing waits for the rafters')
ra = Roof.rafter_answer
sec = 13 / 12.0
chk((ra['run'] - 95.25).abs < 1e-6 && (ra['line'] - 95.25 * sec).abs < 1e-6 && (ra['tail'] - 16 * sec).abs < 1e-6 && (ra['ridge_h'] - (4.5 + 95.25 * 5 / 12.0)).abs < 1e-6,
    "answers: run #{Framing.fmt_len(ra['run'])}, line #{Framing.fmt_len(ra['line'])}, tail #{Framing.fmt_len(ra['tail'])}, ridge #{Framing.fmt_len(ra['ridge_h'])}")
good = { 'size' => '2x6', 'ridge' => '2x8', 'run' => Framing.fmt_len(ra['run']), 'line' => Framing.fmt_len(ra['line']),
         'tail' => Framing.fmt_len(ra['tail']), 'ridge_h' => Framing.fmt_len(ra['ridge_h']) }
rd.fire('save_rafters', good.merge('line' => "8' 0\"", 'ridge' => '2x6'))
iss = Roof.rafter_issues.to_h
chk(iss['line'].to_s.include?('short') && iss['ridge'].to_s.include?('shallower'), "wrong line length and a 2x6 ridge on 2x6 rafters flagged: #{iss.keys}")
chk(rd.last('load')['rafters'].find { |r| r['key'] == 'line' }['msg'], 'the row shows its problem')
fl = Roof.group.entities.to_a.grep(Sketchup::Group).select { |g| g.name.start_with?('Common rafter') }
chk(fl.any? && fl.all? { |g| g.material.name == 'Framing - FLAGGED' }, "#{fl.size} rafters drawn at the student's length, in red")
rd.fire('save_rafters', good)
chk(Roof.rafter_issues.empty? && rd.last('load')['status'].include?('Roof framed'), "the right numbers frame it: #{rd.last('load')['status']}")
kinds = Roof.group.entities.to_a.grep(Sketchup::Group).map { |g| g.name.sub(/ \d+\z/, '') }.tally
chk(kinds['Common rafter'] == 2 * pl['trusses'].size && kinds['Ridge board'] == 1 && kinds['Barge rafter'] == 4 && kinds['Lookout'].to_i >= 8 &&
    kinds['Gable stud'].to_i >= 10 && kinds['Rafter tie'] == pl['trusses'].size - 2, "framing: #{kinds}")
mb = Roof.members.find { |x| x['kind'] == 'Common rafter' }
xs = mb['pts'].map(&:first)
chk(mb['pts'].include?([0.0, 0.0]) && (xs.max - ra['run']).abs < 1e-6 && (xs.min + 16).abs < 0.1, "common rafter: birdsmouth seated on the plate, tail out 16\", plumb cut at the ridge face (#{mb['pts'].map { |a, b| [a.round(2), b.round(2)] }})")
seat = mb['pts'].find { |a, b| b.zero? && a.positive? }
chk(seat && (seat[0] - 3.5).abs < 0.1, "seat cut #{seat && seat[0].round(2)}\" - about the plate width at 4-1/2\" HAP on a 2x6")
tie = Roof.members.find { |x| x['kind'] == 'Rafter tie' }
chk(tie['pts'].map(&:last).max <= 5.5 && tie['pts'].any? { |a, b| a.zero? && b == 4.5 }, 'rafter ties snipped to the roof line at the walls')
rd.fire('save_rafters', good.merge('size' => '2x10', 'ridge' => '2x12'))
chk(Roof.rafter_issues.to_h['size'].to_s.include?('1/3'), "2x10 at a 4-1/2\" HAP: birdsmouth past 1/3 flagged (#{Roof.rafter_issues.to_h['size']})")
rd.fire('save_rafters', good)
# sheathing: the answer passes
a = Roof.answer
puts "   answer: first sheet #{Framing.fmt_len(a['first'])}, ridge row #{Framing.fmt_len(a['ridge_rip'])}"
rd.fire('save_roof_sheath', { 'first' => "8'", 'ridge_rip' => Framing.fmt_len(a['ridge_rip']) })
chk(Roof.check.any? { |c| c.include?('not on a rafter') }, "a full 8' first sheet from a 12\" rake: joints off the rafters (#{Roof.check.first})")
rd.fire('save_roof_sheath', { 'first' => Framing.fmt_len(a['first']), 'ridge_rip' => '12' })
chk(Roof.check.any? { |c| c.include?('short of the ridge') || c.include?('past the ridge') }, "wrong ridge row: #{Roof.check.first}")
rd.fire('save_roof_sheath', { 'first' => Framing.fmt_len(a['first']), 'ridge_rip' => Framing.fmt_len(a['ridge_rip']) })
chk(Roof.check.empty? && rd.last('load')['check'] == [], 'the right numbers pass')
ss = Roof.sheets(pl)
rows = ss.group_by { |s| s['row'] }
j = rows.values.map { |r| r.sort_by { |s| s['u0'] }[0..-2].map { |s| s['u1'] } }
chk(rows.size >= 3 && (j[0] & j[1]).empty?, "#{rows.size} rows, joints staggered row to row")
sheets_drawn = Roof.group.entities.to_a.grep(Sketchup::Group).count { |g| g.name.include?('sheet') }
chk(sheets_drawn == Roof.planes.sum { |p| Roof.sheets(p).size }, "#{sheets_drawn} sheets drawn on both slopes")
rd.fire('save_roof_sheath', { 'first' => "9'", 'ridge_rip' => '6' })
chk(rd.last('load')['errors'].any? { |e| e.include?("only 8'") }, 'a 9\' sheet is refused')
# shed roof: one slope
rd.fire('save_roof', { 'type' => 'shed', 'ridge' => 'long', 'pitch' => '2', 'heel' => '4', 'eave' => '12', 'rake' => '12', 'truss_oc' => '24' })
chk(Roof.planes.size == 1, 'shed: one slope')
st = rd.last('load')
chk(st['rafters'].map { |r| r['key'] } == %w[size run line tail ridge_h] && st['rafters'].last['label'].include?('high wall'), 'shed rows: no ridge, height at the high wall')
sa = Roof.rafter_answer
rd.fire('save_rafters', { 'size' => '2x6', 'run' => Framing.fmt_len(sa['run']), 'line' => Framing.fmt_len(sa['line']), 'tail' => Framing.fmt_len(sa['tail']), 'ridge_h' => Framing.fmt_len(sa['ridge_h']) })
chk(Roof.rafter_issues.to_h['ridge_h'].to_s.include?("don't bear"), "shed over equal walls: the high wall is flagged too short (#{Roof.rafter_issues.to_h['ridge_h']})")
chk(Roof.members.none? { |x| %w[Ridge\ board Rafter\ tie].include?(x['kind']) }, 'shed: no ridge board, no ties')
# grading: key vs student
key = { 'walls' => [], 'roof' => { 'type' => 'gable', 'pitch' => 5.0, 'heel' => 4.5, 'eave' => 16.0, 'rake' => 12.0, 'rafters' => { 'size' => '2x6' } } }
res = AnswerKey.compare(key, DMACC::WallFramer.student_snapshot)
rf = res['sections'].find { |s| s['name'].start_with?('Roof') }
chk(rf && rf['score'] < 100 && res['notes'].any? { |n| n['area'] == 'Roof' && n['text'].include?('Roof type: shed (key gable)') }, "roof graded: #{rf && rf['score']}% #{res['notes'].select { |n| n['area'] == 'Roof' }.map { |n| n['text'] }.first(2)}")
puts($f ? 'SOME FAILED' : 'ALL PASSED')
