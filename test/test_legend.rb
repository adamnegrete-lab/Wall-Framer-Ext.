# Wall Legend: students fill in the wall types from the plans; walls different from it need a reason.
require 'json'
require_relative 'mock_sketchup'
require_relative '../src/dmacc_wall_framer/main'
include DMACC::WallFramer
M = Sketchup.active_model; V = M.active_view
def chk(c, m) = (puts((c ? 'PASS ' : 'FAIL ') + m); $f = true unless c)
module Sketchup; class Group; def bounds = Geom::BoundingBox.new; end; end
UI.answers[:msg] = IDYES
Project.set_password('t'); Project.unlock('t')
Instructor.clear_legend
chk(Project.legend_todo.sort == ['EXT 2x6', 'INT 2x4'], "template: legend blank (#{Project.legend_todo})")
chk(Builder.create_wall(Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(120, 0, 0), 'Level 1', 'EXT 2x6').nil?, "can't place a wall of a blank type")
n = UI.messages.size
DMACC::WallFramer.draw_wall
ld = UI::HtmlDialog.all.reverse.find { |d| d.file.to_s.end_with?('legend.html') }
chk(UI.messages[n..].any? { |m| m.include?('Fill in the Wall Legend first') } && ld, 'Place Walls sends you to the Wall Legend first')
ld.fire('ready')
st = ld.last('load')
chk(st['wall_types'].size == 2 && !st['complete'], 'legend shows both types to fill in')
row = ->(name, fn, br, stud, sp, ht, tp) { { 'name' => name, 'orig' => name, 'function' => fn, 'bearing' => br, 'stud' => stud, 'spacing' => sp, 'height_text' => ht, 'top_plates' => tp } }
ld.fire('save_legend', { 'wall_types' => [row.('EXT 2x6', 'Exterior', 'true', '2x6', '16', "8' 1-1/8\"", '2'), row.('INT 2x4', 'Interior', 'false', '', '', '', '')] })
chk(Project.legend_todo == ['INT 2x4'] && ld.scripts.last.include?('Still to fill in: INT 2x4'), 'saves part of it; says what is left')
ld.fire('save_legend', { 'wall_types' => [row.('EXT 2x6', 'Exterior', 'true', '2x6', '16', '7', '2'), row.('INT 2x4', 'Interior', 'false', '2x4', '16', "8' 1-1/8\"", '2')] })
chk(ld.last('showErrors').any? { |e| e.include?("isn't a wall") }, "a 7\" plate height is refused: #{ld.last('showErrors')}")
ld.fire('save_legend', { 'wall_types' => [row.('EXT 2x6', 'Exterior', 'true', '2x6', '16', "8' 1-1/8\"", '2'), row.('INT 2x4', 'Interior', 'false', '2x4', '24', "8' 1-1/8\"", '2')] })
chk(Project.legend_todo.empty?, 'legend filled in')
w = Builder.create_wall(Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(144, 0, 0), 'Level 1', 'INT 2x4')
chk(w && Builder.params_of(w)['spacing'] == 24.0, 'walls take the legend: interior at 24" O.C.')
# legend change after walls: walls follow, a used type can't be blanked or removed
ld.fire('save_legend', { 'wall_types' => [row.('EXT 2x6', 'Exterior', 'true', '2x6', '16', "8' 1-1/8\"", '2'), row.('INT 2x4', 'Interior', 'false', '2x4', '', "8' 1-1/8\"", '2')] })
chk(ld.last('showErrors').any? { |e| e.include?('fill in every column') }, 'a type with walls must stay filled in')
ld.fire('save_legend', { 'wall_types' => [row.('EXT 2x6', 'Exterior', 'true', '2x6', '16', "8' 1-1/8\"", '2')] })
chk(ld.last('showErrors').any? { |e| e.include?("can't come off") }, 'a type with walls can not be removed')
ld.fire('save_legend', { 'wall_types' => [row.('EXT 2x6', 'Exterior', 'true', '2x6', '16', "8' 1-1/8\"", '2'), row.('INT 2x4', 'Interior', 'false', '2x4', '16', "8' 1-1/8\"", '2')] })
chk(Builder.params_of(w)['spacing'] == 16.0, 'legend fix flows to the walls already placed')
# plate height different from the legend: flagged until explained
p = Builder.params_of(w); p['height'] = 109.125; p['height_custom'] = true; Builder.set_params(w, p)
r = Inspector.inspect_wall(Builder.params_of(w), {}, student_layout: false)
chk(r['issues'].any? { |i| i.slot_id == 'LEGEND:height' && i.message.include?("legend says 8' 1-1/8\"") }, 'taller wall flagged: different from the legend')
p = Builder.params_of(w); p['explain'] = { 'height' => 'high wall of the shed, per section 2' }; Builder.set_params(w, p)
r = Inspector.inspect_wall(Builder.params_of(w), {}, student_layout: false)
chk(r['issues'].none? { |i| i.slot_id.start_with?('LEGEND:') }, 'explained -> no flag')
# grading the legend against the key
key = { 'walls' => [], 'wall_types' => [{ 'name' => 'EXT 2x6', 'stud' => '2x6', 'spacing' => 16.0, 'height' => 97.125, 'top_plates' => 2, 'function' => 'Exterior', 'bearing' => true },
                                        { 'name' => 'INT 2x4', 'stud' => '2x4', 'spacing' => 24.0, 'height' => 97.125, 'top_plates' => 2, 'function' => 'Interior', 'bearing' => false }] }
res = AnswerKey.compare(key, { 'walls' => [], 'wall_types' => Project.data['wall_types'] })
lg = res['sections'].find { |s| s['name'].start_with?('Wall legend') }
chk(lg && lg['score'] < 100 && res['notes'].any? { |n| n['area'] == 'Wall legend' && n['text'].include?('INT 2x4: spacing 16" (key 24")') }, "legend graded: #{lg && lg['score']}% #{res['notes'].map { |n| n['text'] }}")
# after an update every wall redraws once (old arrows go away), then not again
Project.update { |d| d['drawn_with'] = '0.20.1' }
w.entities.add_face([0, 0, 0], [1, 0, 0], [0, 1, 0]) # stand-in for an old 0.20 arrow
n0 = w.entities.to_a.size
Builder.redraw_if_new
chk(Project.data['drawn_with'] == VERSION && w.entities.to_a.size == n0 - 1, "walls redrawn once for #{VERSION}")
calls = 0; Builder.singleton_class.send(:alias_method, :rb0, :rebuild); Builder.define_singleton_method(:rebuild) { |g| calls += 1; rb0(g) }
Builder.redraw_if_new
chk(calls.zero?, 'and not again')
# plan view: wall name sits outside the wall line; table: hook mark as text over the name
lab = w.entities.to_a.find { |e| e.respond_to?(:name) && e.name == Builder.params_of(w)['id'] }
chk(lab, 'wall name drawn')
Builder.lay_down(w)
t = w.entities.to_a.find { |e| e.respond_to?(:name) && e.name.to_s.include?('on the framing table') }
chk(t && t.name.start_with?("<\u2014") && t.name.include?(' 0'), "table label: #{t && t.name.inspect}")
puts($f ? 'SOME FAILED' : 'ALL PASSED')
