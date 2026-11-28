# v0.11 fixes: RFIs, flat headers, header marks, tee backing, layout end, selection, double plate pieces
require 'json'
require_relative 'mock_sketchup'
require_relative '../src/dmacc_wall_framer/main'
include DMACC::WallFramer
M = Sketchup.active_model; V = M.active_view
def chk(c, m) = (puts((c ? 'PASS ' : 'FAIL ') + m); $f = true unless c)
module Sketchup; class Group; def bounds = Geom::BoundingBox.new; end; end

# ---- flat headers ----
o = { 'mark' => 'D9', 'type' => 'Door', 'x' => 20, 'width' => 32, 'height' => 82.5, 'sill' => 0, 'header' => Framing::FLAT }
hd = Framing.header_dims(o, 3.5)
chk(hd['flat'] && hd['plies'] == 2 && hd['height'] == 3.0, "(2) 2x4 flat header: #{hd}")
chk(Framing.header_label(o) == '(2) 2x4 flat', 'flat header label')
chk(Framing.header_dims(o.merge('header' => Framing::RFI), 3.5).nil?, 'RFI header has no size yet')

# ---- layout from the other end ----
w = Framing::DEFAULT_WALL.merge('length' => 100.0, 'spacing' => 16.0)
a = Framing.layout_marks(w)
b = Framing.layout_marks(w.merge('layout_from' => 'end'))
chk(a.first == 15.25 && b.last == 100 - 16 - 0.75, "layout pulls from either end: #{a.first} / #{b.last}")

# ---- bunkhouse with a closet partition teeing into the south wall ----
t = DrawWallTool.new('Level 1', 'EXT 2x6'); t.activate
t.onLButtonDown(0, 0, 0, V)
t.onMouseMove(0, 100, 0, V); t.onUserText("16'", V)
t.onMouseMove(0, 192, 80, V); t.onUserText("12'", V)
t.onMouseMove(0, 50, 144, V); t.onUserText("16'", V)
t.onMouseMove(0, 0, 70, V); t.onUserText("12'", V)
id = ->(n) { Builder.all_walls.find { |x| Builder.params_of(x)['id'] == n } }
Builder.set_run(id.('W-101'), 'through'); Builder.set_run(id.('W-103'), 'through')
Builder.create_wall(Geom::Point3d.new(138.5, 5.5, 0), Geom::Point3d.new(138.5, 138.5, 0), 'Level 1', 'INT 2x4')
Builder.resolve_layout('Level 1')
Builder.refresh_corner_needs('Level 1')
s = id.('W-101'); sp = Builder.params_of(s)
chk((sp['tee_need'] || []).map { |x| x['id'] } == ['W-105'], "closet tee found on the south wall: #{sp['tee_need']}")
tee = Builder.work_slots(sp).find { |x| x.id == 'TEE:W-105' }
chk(tee && tee.kind == :backing, 'tee shows up as a backing spot')
chk(Builder.gate_reason(sp, tee).to_s.include?('studs first'), 'backing waits for the studs')

# selection clears when a framing tool starts (no red locked walls)
M.selection.add(s)
Dialogs.activate_tool; tool = Dialogs.instance_variable_get(:@tool); tool.activate
chk(M.selection.to_a.empty?, 'framing tool clears the selection')

# frame commons on the south wall the quick way, then add backing
fill = lambda do |wall, skip = []|
  p = Builder.params_of(wall)
  p['oc'] = 16.0
  p['marks'] = Framing.auto_marks(p, 16.0)
  p['openings_done'] = true
  p['entries'] = Builder.work_slots(p).reject { |x| x.id == 'TP:2' || x.kind == :backing || skip.include?(x.phase) }.to_h do |x|
    [x.id, x.expected.merge('pieces' => Array.new(x.plies || 1) { { 'size' => x.expected['size'], 'length' => x.expected['length'] } })]
  end
  Builder.set_params(wall, p); Builder.rebuild(wall)
end
fill.(s)
err = Builder.install_tee(s, 'W-105', 'ladder')
e = Builder.params_of(s)['entries']['TEE:W-105']
chk(err.nil? && e && e['geom'].count { |g| g['role'] == 'Ladder Block' } >= 3, "ladder blocking in: #{e && e['geom'].map { |g| g['role'] }.tally}")
pulled = Builder.remove_backing(s, 'TEE:W-105')
chk(pulled.size == e['pieces'].size && !Builder.params_of(s)['entries']['TEE:W-105'], 'backing comes out as a set')
# ladder layout: one on the bottom plate, one tight under the top plate, 24" O.C. down from the top
lad = e['geom'].select { |g| g['role'] == 'Ladder Block' }.map { |g| g['z'] }.sort
sl = Framing.stud_length(Builder.params_of(s)); bw = Framing::ACTUAL[Builder.params_of(s)['stud']]
gaps = lad.reverse.each_cons(2).map { |a, b| (a - b).round(3) }
chk(lad.first == Framing::T && (lad.last - (Framing::T + sl - bw)).abs < 0.01 && gaps[0..-2].all? { |g| g == 24.0 },
    "ladder blocks at base, crown, then 24 O.C. down (z #{lad.map { |z| z.round(1) }})")
# flat backer: one 2x6 flat behind a 2x4 partition (or refused when a layout stud is in the way)
t = Builder.params_of(s)['tee_need'].find { |x| x['id'] == 'W-105' }
err = Builder.install_tee(s, 'W-105', 'flat_2x6')
if err
  chk(err.include?('use ladder blocking'), "flat backer refused, stud in the way: #{err}")
  # slide the tee off the layout to see the backer itself
  p = Builder.params_of(s); p['tee_need'] = p['tee_need'].map { |x| x['id'] == 'W-105' ? x.merge('a0' => 100.0, 'a1' => 103.5) : x }
  Builder.set_params(s, p)
  err = Builder.install_tee(s, 'W-105', 'flat_2x6')
end
e = Builder.params_of(s)['entries']['TEE:W-105']
fb = e && e['geom'].select { |g| g['role'] == 'Flat Backer' }
t = Builder.params_of(s)['tee_need'].find { |x| x['id'] == 'W-105' }
chk(err.nil? && fb.size == 1 && fb[0]['dx'] == 5.5 && ((fb[0]['x'] + 2.75) - (t['a0'] + t['a1']) / 2.0).abs < 0.01 && fb[0]['dz'] == sl,
    "flat 2x6 backer centered on the partition, plate to plate: #{fb && fb.map { |g| [g['x'], g['dx']] }}")
chk(!e['narrow'], '2x6 behind a 3-1/2" partition hangs 1" each side')
Builder.remove_backing(s, 'TEE:W-105')
p = Builder.params_of(s); p['tee_need'] = p['tee_need'].map { |x| x['id'] == 'W-105' ? x.merge('a1' => x['a0'] + 5.5) : x }; Builder.set_params(s, p)
Builder.install_tee(s, 'W-105', 'flat_2x6')
r = Inspector.inspect_wall(Builder.params_of(s), Builder.params_of(s)['entries'], student_layout: true)
chk(r['issues'].any? { |i| i.message.include?('too narrow') }, 'one 2x6 behind a 2x6 partition: too narrow at inspection')
Builder.remove_backing(s, 'TEE:W-105')
Builder.install_tee(s, 'W-105', 'flat_2x4')
e = Builder.params_of(s)['entries']['TEE:W-105']
chk(e['geom'].count { |g| g['role'] == 'Flat Backer' } == 2 && !e['narrow'], 'two 2x4s flat behind a 2x6 partition: OK')
r = Inspector.inspect_wall(Builder.params_of(s), Builder.params_of(s)['entries'], student_layout: true)
chk(r['issues'].none? { |i| i.message.include?('backing') }, "backing counts at inspection: #{r['summary']}")


# ---- double plate pieces ----
fill.(s); fill.(id.('W-102')); fill.(id.('W-103')); fill.(id.('W-104')); fill.(id.('W-105'))
Builder.install_tee(s, 'W-105', 'ladder')
Builder.install_tee(id.('W-103'), 'W-105', 'ladder') if Builder.work_slots(Builder.params_of(id.('W-103'))).any? { |x| x.id == 'TEE:W-105' }
puts "   blockers: #{Builder.dtp_blockers('Level 1')}"
chk(Builder.place_dtp(id.('W-102'), 60).nil?, 'double plate piece on')
chk(Builder.dtp_order == ['W-102'], 'order has no ghosts')

# ---- legacy double plate data migrates to pieces ----
Project.update { |d| d['dtp_seq'] = nil; d['dtp_order'] = ['W-102'] }
chk(Builder.dtp_seq.size == 1 && Builder.dtp_seq.first['wall'] == 'W-102', 'old double plate order converts to pieces')
puts($f ? 'SOME FAILED' : 'ALL PASSED')
