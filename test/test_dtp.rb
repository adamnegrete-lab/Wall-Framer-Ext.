require 'json'
require_relative 'mock_sketchup'
require_relative '../src/dmacc_wall_framer/main'
include DMACC::WallFramer
M = Sketchup.active_model; V = M.active_view
def chk(c, m) = (puts((c ? 'PASS ' : 'FAIL ') + m); $f = true unless c)
module Sketchup; class Group; def bounds = Geom::BoundingBox.new; end; end
# place the bunkhouse with the chain tool (S through, E butt, N through, W butt) + closet wall
t = DrawWallTool.new('Level 1', 'EXT 2x6'); t.activate
t.onLButtonDown(0, 0, 0, V)
t.onMouseMove(0, 100, 0, V); t.onUserText("16'", V)
t.onMouseMove(0, 192, 80, V); t.onUserText("12'", V)
t.onMouseMove(0, 50, 144, V); t.onUserText("16'", V)
t.onMouseMove(0, 0, 70, V); t.onUserText("12'", V)
id_ = ->(n) { Builder.all_walls.find { |w| Builder.params_of(w)['id'] == n } }
Builder.set_run(id_.('W-101'), 'through'); Builder.set_run(id_.('W-103'), 'through')
Builder.create_wall(Geom::Point3d.new(138.5, 5.5, 0), Geom::Point3d.new(138.5, 138.5, 0), 'Level 1', 'INT 2x4')
Builder.resolve_layout('Level 1')
walls = Builder.all_walls
puts '   ' + walls.map { |w| p = Builder.params_of(w); "#{p['id']} #{Framing.fmt_len(p['length'])}" }.join(', ')
ws, shapes, joints = Builder.dtp_context('Level 1')
chk(joints.size == 6, "joints found in the model: #{joints.map { |j| "#{j['butt']}>#{j['through']}" }.join(' ')}")
# frame every wall except the double plate (fill entries directly)
fill_all = lambda do |w|
  p = Builder.params_of(w)
  p['openings_done'] = true; p['oc'] = p['spacing']
  p['marks'] = Framing.slots(p).select(&:common).map { |s| s.x + 0.75 - 0.75 }
  p['entries'] = Builder.work_slots(p).reject { |s| s.id == 'TP:2' }.to_h do |s|
    [s.id, s.expected.merge('pieces' => Array.new(s.plies || 1) { { 'size' => s.expected['size'], 'length' => s.expected['length'] } })]
  end
  Builder.set_params(w, p); Builder.rebuild(w)
end
Dialogs.open_yard; yd = UI::HtmlDialog.all.last; yd.fire('ready')
fill_all.(walls[0])
chk(yd.tap { |d| d.fire('ready') }.last('load')['building']['blockers'].size == 4, 'double plates locked until every wall is framed')
walls.each { |w| fill_all.(w) }
yd.fire('dtp'); tool = Dialogs.instance_variable_get(:@tool)
chk(tool.mode == :dtp, 'top view / double plate mode on')
top = ->(w, x = nil) { p = Builder.params_of(w); V.ray = [Geom::Point3d.new(x || p['length'].to_f / 2, Framing.depth(p) / 2, 500).transform(w.transformation), Geom::Vector3d.new(0, 0, -1)] }
id = ->(n) { walls.find { |w| Builder.params_of(w)['id'] == n } }
# wrong order first: S (through) before E
top.(id.('W-101')); tool.onMouseMove(0,0,0,V); tool.onLButtonDown(0,0,0,V)
top.(id.('W-102')); tool.onMouseMove(0,0,0,V); tool.onLButtonDown(0,0,0,V)
yd.fire('check_interlock'); b = yd.last('load')['building']
puts "   after S,E: #{b['ok']}/#{b['joints']}"
chk(b['results'].any? { |r| r['text'].include?("W-102 / W-101 corner: doesn't lap") }, 'wrong order flagged at the S/E corner')
# fix: take both off (click the piece, say yes), redo in the right order: butts first
UI.answers[:msg] = IDYES
[id.('W-101'), id.('W-102')].each { |w| top.(w); tool.onMouseMove(0,0,0,V); tool.onLButtonDown(0,0,0,V) }
chk(Builder.dtp_order.empty? && Builder.dtp_seq.empty?, 'took both off - no ghost order numbers left')
%w[W-102 W-104 W-105].each { |n| top.(id.(n)); tool.onMouseMove(0,0,0,V); tool.onLButtonDown(0,0,0,V) }
# the closet wall lapped into S: S is now separate pieces, set one at a time
free = Builder.dtp_free(id.('W-101'))
chk(free == [[5.5, 135.0], [138.5, 186.5]], "S splits into pieces at the lapped tee: #{free}")
top.(id.('W-101'), 60); tool.onMouseMove(0,0,0,V); tool.onLButtonDown(0,0,0,V)
chk(Builder.dtp_free(id.('W-101')).size == 1 && !Builder.params_of(id.('W-101'))['entries']['TP:2']['full'], 'one S piece on, one to go')
# left-click a piece that's on: asks, then takes it off
top.(id.('W-101'), 60); tool.onMouseMove(0,0,0,V); tool.onLButtonDown(0,0,0,V) # click it again
chk(UI.messages.last.to_s.include?('Take off W-101 double plate piece') && Builder.dtp_free(id.('W-101')).size == 2, "click a placed piece -> asks and takes it off: #{UI.messages.last}")
top.(id.('W-101'), 60); tool.onMouseMove(0,0,0,V); tool.onLButtonDown(0,0,0,V)
chk(Builder.dtp_free(id.('W-101')).size == 1, 'click again puts it back on')
top.(id.('W-101'), 60); tool.onMouseMove(0,0,0,V); tool.onLButtonDown(0,0,0,V) # off again for the steps below
[60, 160].each { |x| top.(id.('W-101'), x); tool.onMouseMove(0,0,0,V); tool.onLButtonDown(0,0,0,V) }
Builder.dtp_free(id.('W-103')).each { |a, b| top.(id.('W-103'), (a + b) / 2); tool.onMouseMove(0,0,0,V); tool.onLButtonDown(0,0,0,V) }
yd.fire('check_interlock'); b = yd.last('load')['building']
chk(b['ok'] == 6 && b['joints'] == 6, "right order: #{b['ok']}/#{b['joints']} interlocked")
s = Builder.params_of(id.('W-101'))['entries']['TP:2']['segs']
e = Builder.params_of(id.('W-102'))['entries']['TP:2']['segs']
chk(e == [[-5.5, 138.5]] && s == [[5.5, 135.0], [138.5, 186.5]], "geometry: E laps both corners #{e}, S breaks for corners + closet tee #{s}")
chk(Builder.interlock('Level 1').all? { |r| r['ok'] }, 'interlock all good')
n = Builder.dtp_seq.sum { |r| (r['pieces'] || []).size }; chk(n >= 6, "double plates are real boards (#{n} pieces, splices on long runs)")
r = Inspector.inspect_wall(Builder.params_of(id.('W-101')), Builder.params_of(id.('W-101'))['entries'], student_layout: true)
chk(r['correct'] == r['total'], "per-wall inspection still passes: #{r['summary']}")
cl = Dialogs.expected_cut_list; puts "   ideal double plate cut list: #{cl.select { |(sz, l), _| [133+11.0, 181.0, 129.5, 48.0].include?(l) }}"
File.write('/tmp/yard_state.json', JSON.generate(yd.last('load')))
# level inspection checks the laps too
puts '   stages: ' + walls.map { |w| Builder.stage(Builder.params_of(w)) }.uniq.join(',')
m = Dialogs.inspect_level('Level 1')
chk(m.include?('passed inspection'), "laps right -> level passes: #{m}")
UI.answers[:msg] = IDYES
top.(id.('W-102'), 60); tool.onMouseMove(0,0,0,V); tool.onLButtonDown(0,0,0,V) # take E's piece off
top.(id.('W-102'), 60); tool.onMouseMove(0,0,0,V); tool.onLButtonDown(0,0,0,V) # back on, after S and N
bad = Builder.interlock('Level 1').reject { |c| c['ok'] }
m = Dialogs.inspect_level('Level 1')
chk(bad.any? && m.include?("don't lap") && m.include?('W-102'), "E reset last -> inspection catches the lap: #{m[0, 140]}")
chk(Project.data['catches'].any? { |c| c['wall'] == 'W-102' && c['slot'].to_s.start_with?('LAP:') }, 'lap logged for grading')
chk(Builder.params_of(id.('W-102'))['flags'].include?('TP:2'), "E's double plate flagged red")
chk(DMACC::WallFramer.report_html(AnswerKey.compare({ 'format' => 'dmacc-wall-framer-key-1', 'walls' => [] }, DMACC::WallFramer.student_snapshot), { 'model' => 'x', 'created' => 'now', 'walls' => [] }).include?("double top plate doesn't lap"), 'lap entry reads cleanly in the grade report')
# lay a standing wall back down: its double plate and the laps onto it come off
UI.answers[:msg] = IDYES
w101 = id.('W-101')
idx, others = Builder.dtp_tied_to(w101)
keep = Builder.dtp_seq.each_with_index.reject { |_r, i| idx.include?(i) }.map { |r, _| r['wall'] }
Dialogs.open_frame(w101); fd = UI::HtmlDialog.all.reverse.find { |d| d.file.to_s.end_with?('frame.html') }; fd.fire('ready')
fd.fire('lay_down')
chk(Builder.on_table?(w101) && !Builder.params_of(w101)['entries']['TP:2'], "W-101 back on the table, its double plate off (laps from #{others.join(', ')} too)")
chk(others.include?('W-102') && others.include?('W-104'), "neighbors tied into it: #{others}")
chk(Builder.dtp_seq.map { |r| r['wall'] } == keep, 'pieces that do not touch W-101 stay on')
chk(UI.messages.last.to_s.include?('come off'), "asked first, named what comes off: #{UI.messages.last}")
chk(Builder.level_inspection_blockers('Level 1').any? { |b| b.include?('W-101') }, 'floor has to be inspected again')
fd.fire('build_stand')
chk(!Builder.on_table?(w101) && Builder.stage(Builder.params_of(w101)) == 'framed', 'Build and stand wall puts it back up')
tool.set_mode(:dtp)
(others + ['W-101']).each { |n| Builder.dtp_free(id.(n)).each { |a, b| top.(id.(n), (a + b) / 2); tool.onMouseMove(0,0,0,V); tool.onLButtonDown(0,0,0,V) } }
m = Dialogs.inspect_level('Level 1')
chk(m.include?('passed'), "plates set again in order -> passes: #{m[0, 120]}")
puts($f ? 'SOME FAILED' : 'ALL PASSED')
