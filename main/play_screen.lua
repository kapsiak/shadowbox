local hot = require "core.hot"
local play = require "game.play"
local interpret = require "input.interpret"
local board_view = require "view.board_view"
local tray_view = require "view.tray_view"
local hand_view = require "view.hand_view"
local orient = require "core.orient"
local mat3 = require "core.mat3"
local board_pool = require "view.board_pool"
local orbit = require "view.orbit"
local pick = require "view.pick"
local cameras = require "view.cameras"
local hud_layout = require "ui.hud_layout"
local hit = require "ui.hit"
local models = require "ui.models"
local sheets = require "main.sheets"
local audio = require "view.audio"
local card_scene = require "view.card_scene"
local lessons = require "game.lessons"
local controls = require "input.controls"
local motion = require "view.motion"
local memo = require "core.memo"
local palette = require "view.palette"
local theme = require "view.theme"

local M = {}

local TRAY_BACKDROP = "/tray_backdrop#mesh"
local HAND_BACKDROP = "/hand_backdrop#mesh"
local NONE = vmath.vector4()
local TIP_DELAY = 0.45

local PEEK_RATE = 14
local RECEIVE_RATE = 16
local RECEIVE_TINT = 0.22
local CHAPTER_DELAY = 1.2

local LIFT_DP = 70
local TURN_DP = 80
local TIP_LOCK_DP = 8
local SCREEN_RIGHT = vmath.vector3(1, 0, 0)
local SCREEN_UP = vmath.vector3(0, 1, 0)

local function shownTip(tip)
	return tip and not tip.pressed and tip.t >= TIP_DELAY and tip.id or nil
end

local function tipFor(id, bindings)
	local action = id and controls.forButton(id)
	if not action then
		return nil
	end
	local keys = controls.keysOf(bindings, action.id)
	return { id = id, text = keys[1] and action.label .. "   " .. controls.keyLabel(keys[1]) or action.label }
end

local function toTable(v)
	return { v.x, v.y, v.z }
end

function M.enter(pack, index, pool, factories, saved, session, rules, seen)
	local lvl = pack.levels[index]
	local slot = board_pool.acquire(pool, lvl)
	local screen = {
		module = M, pack = pack, index = index, key = pack.keys[index],
		session = session and play.resume(session) or play.new(lvl, saved), solved = false, hovered = nil, pointer = nil, sheets = {},
		interpreter = interpret.new(1),
		slot = slot,
		board = slot.board,
		tray = tray_view.create(lvl, factories, slot.buffers),
		hand = hand_view.create(lvl, factories, slot.buffers),
		rig = orbit.new(board_view.bounds(lvl)),
		rules = rules, card_scene = card_scene.new(pool),
		peek = false, peek_amount = 0, receive = 0, hud_inputs = {}, ui = {},
		subtitle = ("%s  ·  %d / %d"):format(pack.title, index, #pack.levels),
	}
	local unseen = lessons.unseen(seen, lvl)
	if #unseen > 0 then
		sheets.showCards(screen, unseen)
	end
	return screen
end

function M.exit(screen)
	card_scene.release(screen.card_scene)
	board_pool.release(screen.slot)
	tray_view.destroy(screen.tray)
	hand_view.destroy(screen.hand)
	go.set(TRAY_BACKDROP, "rect", NONE)
	go.set(TRAY_BACKDROP, "fill", theme.vec(theme.tray.color))
	go.set(HAND_BACKDROP, "rect", NONE)
	cameras.clear("tray")
	models.publish("hud", nil)
	models.publish("panel", nil)
end

-- news: { complete = pack title or nil, unlocked = { { pack, title } }, has_next }
function M.chapterNews(screen, news)
	screen.chapter_wait, screen.news = CHAPTER_DELAY, news
end

function M.shownPack(screen)
	return screen.pack
end

function M.solveNow(screen)
	play.solve(screen.session)
end

function M.board(screen)
	return play.current(screen.session).poses
end

function M.layout(screen, info)
	local s, prefs = screen.session, info.settings
	screen.info = info
	local piece_controls, can_undo, can_redo = s.selected ~= nil and not screen.solved, play.canUndo(s), play.canRedo(s)
	local tip = #screen.sheets == 0 and shownTip(screen.tip) or nil
	local turning = screen.hand_turn ~= nil
	if memo.changed(screen.hud_inputs, info.geometry, prefs.left_handed, prefs.piece_buttons, prefs.bindings,
		piece_controls, turning, can_undo, can_redo, screen.solved, screen.peek, tip) then
		screen.hud = hud_layout.compute(info, {
			piece_controls = piece_controls, can_undo = can_undo, can_redo = can_redo,
			title = s.level.name, subtitle = screen.subtitle, solved = screen.solved,
			left_handed = prefs.left_handed, piece_buttons = prefs.piece_buttons, turning = turning,
			peek = screen.peek, tip = tipFor(tip, prefs.bindings),
		})
	end
	return screen.hud
end

function M.hit(screen, x, y)
	if #screen.sheets > 0 then
		return sheets.hit(screen, x, y)
	end
	return hit.find(screen.hud.areas, x, y) or hit.find(screen.hud.buttons, x, y)
end

function M.button(screen, ev, intents)
	if #screen.sheets > 0 then
		if ev.phase == "press" then
			models.pressed("panel", ev.id)
		end
		sheets.control(screen, ev, intents)
	elseif ev.id == "hand" then
		intents[#intents + 1] = { kind = "hand", phase = ev.phase, x = ev.x, y = ev.y }
	elseif ev.phase == "press" then
		if screen.tip then
			screen.tip.pressed = true
		end
		models.pressed("hud", ev.id)
		interpret.button(ev.id, "press", intents)
	elseif ev.phase == "release" then
		interpret.button(ev.id, "release", intents)
	end
end

local function pickAt(screen, x, y)
	local tray_piece = tray_view.pick(screen.tray, x, y)
	if tray_piece then
		return { piece = tray_piece, from_tray = true }
	end
	if tray_view.contains(screen.tray, y) then
		return nil
	end
	local origin, dir = cameras.ray("board", x, y, screen.info.w, screen.info.h)
	local piece, cell = pick.piece(screen.session.level, play.current(screen.session), origin, dir)
	return piece and { piece = piece, cell = cell }
end

function M.gesture(screen, g, intents)
	if #screen.sheets > 0 then
		if sheets.key(screen, g, intents, screen.info.settings.bindings) then
			return
		end
		local escape = g.kind == "key" and g.pressed and g.name == "menu"
		if escape or (g.kind == "tap" and sheets.outside(screen, g.x, g.y)) then
			intents[#intents + 1] = { kind = "sheet", id = sheets.top(screen) == "rule" and "rule_next" or "resume" }
		end
		return
	end
	if g.kind == "hover" then
		local id = hit.find(screen.hud.buttons, g.x, g.y)
		if id ~= (screen.tip and screen.tip.id) then
			screen.tip = id and { id = id, t = 0 } or nil
		end
	end
	local prefs = screen.info.settings
	screen.interpreter.screen_height = screen.info.h
	screen.interpreter.sensitivity = prefs.sensitivity
	screen.interpreter.invert = prefs.invert
	screen.interpreter.lift = LIFT_DP * screen.info.scale
	screen.interpreter.tip_lock = TIP_LOCK_DP * screen.info.scale
	screen.interpreter.turn_step = TURN_DP * screen.info.scale
	interpret.gesture(screen.interpreter, g, function(x, y)
		return pickAt(screen, x, y)
	end, intents)
end

local function cameraAxis(screen, about)
	if about == "vertical" then
		return 2, 1
	end
	local v = about == "right" and vmath.rotate(orbit.rotation(screen.rig), vmath.vector3(1, 0, 0))
		or orbit.eyeDirection(screen.rig)
	if about == "toward" then
		v.y = 0
	end
	return play.dominantAxis(toTable(v))
end

local function spinPiece(screen, intent)
	local axis = { 0, 1, 0 }
	if intent.about == "right" then
		local a, sign = play.dominantAxis(toTable(vmath.rotate(screen.rotation, vmath.vector3(1, 0, 0))))
		axis = { 0, 0, 0 }
		axis[a] = sign
	end
	return play.spin(screen.session, axis, intent.angle)
end

local function respond(screen, done, cue)
	if done then
		audio.cue(cue)
	elseif screen.session.selected then
		board_view.shake(screen.board, screen.session.selected)
		audio.cue("refuse")
	end
end

local function turnHand(screen, intent)
	local s, t = screen.session, screen.hand_turn
	if intent.phase == "press" then
		local id = s.selected
		screen.hand_turn = id and { free = orient.matrix(play.orientationOf(s, id)), x = intent.x, y = intent.y }
		return
	elseif not t then
		return
	elseif intent.phase == "release" then
		screen.hand_turn = nil
		local refused = play.display(s).invalid ~= nil
		if play.twistEnd(s) then
			audio.cue("place")
		elseif refused then
			respond(screen, false)
		end
		return
	end
	local quarter = math.pi / 2 / (TURN_DP * screen.info.scale)
	local dx, dy = intent.x - t.x, intent.y - t.y
	t.x, t.y = intent.x, intent.y
	local right = toTable(vmath.rotate(screen.rotation, SCREEN_RIGHT))
	local up = toTable(vmath.rotate(screen.rotation, SCREEN_UP))
	t.free = mat3.mul(mat3.rotation(right, -dy * quarter), mat3.mul(mat3.rotation(up, dx * quarter), t.free))
	if play.twist(s, orient.nearest(t.free), toTable(-screen.eye)) then
		audio.cue("turn")
	end
end

local function applyCamera(screen, intent, dt)
	local kind = intent.kind
	if kind == "orbit" then
		orbit.orbitBy(screen.rig, intent.yaw, intent.pitch)
	elseif kind == "orbit_rate" then
		orbit.orbitAt(screen.rig, intent.yaw, intent.pitch, dt)
	elseif kind == "coast" then
		orbit.release(screen.rig)
	elseif kind == "halt" then
		orbit.halt(screen.rig)
	elseif kind == "zoom" then
		orbit.zoomBy(screen.rig, intent.factor)
	elseif kind == "view" then
		orbit.snapTo(screen.rig, intent.name)
	else
		return false
	end
	return true
end

local function giveHint(screen)
	if not screen.solved and play.hint(screen.session) then
		audio.cue("unlock")
	end
end

function M.apply(screen, intent, dt)
	local s, kind = screen.session, intent.kind
	if kind == "sheet" and intent.id == "restart" then
		if play.hasProgress(s) then
			sheets.open(screen, "confirm_restart")
		else
			sheets.close(screen)
		end
		return nil
	elseif kind == "sheet" and intent.id == "confirm_restart" then
		screen.session = play.new(s.level)
		screen.solved = false
		screen.sheets = {}
		return nil
	elseif kind == "sheet" and intent.id == "hint" then
		sheets.close(screen)
		giveHint(screen)
		return nil
	elseif kind == "sheet" or kind == "setting" or kind == "tab" or kind == "rebind" then
		return sheets.apply(screen, intent)
	elseif applyCamera(screen, intent, dt) then
		return nil
	elseif kind == "peek" then
		screen.peek = intent.on
		return nil
	elseif kind == "rules" then
		sheets.open(screen, "rules")
		screen.session.drag = nil
		return nil
	elseif kind == "menu" then
		sheets.open(screen, "pause")
		screen.session.drag = nil
		return nil
	elseif kind == "next" then
		return screen.solved and { to = "next" } or nil
	elseif screen.solved and kind ~= "hover" and kind ~= "undo" then
		return nil
	elseif kind == "hint" then
		giveHint(screen)
	elseif kind == "hover" then
		screen.hovered = intent.piece
	elseif kind == "tap" then
		if play.tap(s, intent.piece) then
			audio.cue("turn")
		end
	elseif kind == "grab" then
		audio.cue("pick")
		screen.hovered = nil
		screen.pointer = { x = intent.x, y = intent.y }
		local _, dir = cameras.ray("board", intent.x, intent.y, screen.info.w, screen.info.h)
		play.grab(s, intent.piece, intent.cell, dir)
		play.aimTray(s, tray_view.contains(screen.tray, intent.y))
	elseif kind == "drag" then
		screen.pointer = { x = intent.x, y = intent.y }
		play.dragTo(s, cameras.ray("board", intent.x, intent.y, screen.info.w, screen.info.h))
		play.aimTray(s, tray_view.contains(screen.tray, intent.y))
	elseif kind == "drop" and intent.cancelled then
		screen.pointer = nil
		play.cancel(s)
	elseif kind == "drop" then
		screen.pointer = nil
		local refused = play.display(s).invalid ~= nil
		local placed = play.drop(s, tray_view.contains(screen.tray, intent.y))
		if refused then
			respond(screen, false)
		elseif placed then
			audio.cue("place")
		end
	elseif kind == "hand" then
		turnHand(screen, intent)
	elseif kind == "spin" then
		if spinPiece(screen, intent) then
			audio.cue("turn")
		end
	elseif kind == "spin_end" then
		play.settle(s)
	elseif kind == "turn" then
		local axis, sign = cameraAxis(screen, intent.about)
		respond(screen, play.turn(s, axis, intent.dir * sign), "turn")
	elseif kind == "nudge" then
		local axis = intent.along == "drag" and s.drag and s.drag.axis or 2
		respond(screen, play.nudge(s, axis, intent.delta), "turn")
	elseif kind == "undo" or kind == "redo" then
		play[kind](s)
		audio.cue("turn", { pitch = 0.8 })
	elseif kind == "remove" then
		if play.removeSelected(s) then
			audio.cue("pick", { pitch = 0.8 })
		end
	end
end

local function cueWalls(screen, evaluation)
	local arriving = screen.matched == nil
	screen.matched = screen.matched or {}
	for name, view in pairs(evaluation.views) do
		if view.matches and not screen.matched[name] and not arriving then
			audio.cue("wall")
		end
		screen.matched[name] = view.matches
	end
end

-- The tray takes on the colour of a board piece held over it: letting go returns it there.
local function presentReceive(screen, dt, prefs)
	local s = screen.session
	if play.returning(s) then
		screen.receive_piece = s.level.pieces[s.drag.piece]
	end
	local goal = play.returning(s) and 1 or 0
	if screen.receive == goal then
		return
	end
	screen.receive = motion.ease(screen.receive, goal, motion.blend(RECEIVE_RATE, dt))
	local base = theme.vec(theme.tray.color)
	local tint = palette.pieceColor(screen.receive_piece, prefs.colors)
	go.set(TRAY_BACKDROP, "fill", vmath.lerp(screen.receive * RECEIVE_TINT, base, tint))
end

function M.present(screen, dt, info)
	local w, h = info.w, info.h
	local s = screen.session
	local display = play.display(s)
	cueWalls(screen, display.evaluation)
	if screen.tip then
		screen.tip.t = screen.tip.t + dt
	end

	if display.evaluation.solved ~= screen.solved and not s.drag then
		screen.solved = display.evaluation.solved
		if screen.solved then
			s.selected = nil
			board_view.celebrate(screen.board, display.poses)
			audio.cue("solve")
		end
	end

	if screen.chapter_wait then
		screen.chapter_wait = screen.chapter_wait - dt
		if screen.chapter_wait <= 0 then
			screen.chapter_wait = nil
			sheets.open(screen, "chapter")
		end
	end

	if #screen.sheets > 0 then
		screen.peek = false
	end
	screen.peek_amount = motion.ease(screen.peek_amount, screen.peek and 1 or 0, motion.blend(PEEK_RATE, dt))

	local layout = M.layout(screen, info)
	if orbit.step(screen.rig, dt) or not screen.eye or layout.insets ~= screen.lens_insets or w / h ~= screen.lens_aspect then
		screen.lens_insets, screen.lens_aspect = layout.insets, w / h
		local position, rotation, fov, near, far = orbit.lens(screen.rig, w / h, layout.insets)
		cameras.set("board", position, rotation, fov, w / h, near, far)
		screen.rotation, screen.eye = rotation, orbit.eyeDirection(screen.rig)
	end

	board_view.configure(screen.board, info.settings)
	tray_view.configure(screen.tray, info.settings)
	board_view.present(screen.board, display, s.selected, screen.hovered)
	local turning, pivot, moved = play.spinning(s)
	board_view.turning(screen.board, turning and display.dragging, turning, pivot, moved)
	local snapped = turning and info.settings.turn_ghost and display.invalid == nil
	board_view.ghost(screen.board, snapped and { piece = display.dragging, pose = display.poses[display.dragging] }
		or display.hint)
	board_view.step(screen.board, dt, screen.eye, math.max(orbit.xray(screen.rig), screen.peek_amount))
	local ui = screen.ui
	ui.selected, ui.hovered, ui.pointer, ui.held = s.selected, screen.hovered, screen.pointer, s.held
	ui.drag_orient = s.drag and s.drag.orient
	presentReceive(screen, dt, info.settings)
	tray_view.present(screen.tray, display, ui, w, h, hud_layout.TRAY_INSET, screen.rotation)
	tray_view.step(screen.tray, dt)
	hand_view.configure(screen.hand, info.settings)
	local turn = screen.hand_turn
	hand_view.present(screen.hand, screen.tray, layout.hand, s.selected,
		s.selected and play.orientationOf(s, s.selected), turn and turn.free)
	hand_view.step(screen.hand, screen.tray, dt)

	if layout ~= screen.backdrop_layout then
		screen.backdrop_layout = layout
		local t = layout.tray
		go.set(TRAY_BACKDROP, "rect", vmath.vector4(t.x, t.y, t.w, t.h))
		go.set(TRAY_BACKDROP, "screen", vmath.vector4(w, h, 0, 0))
		local hand = layout.hand
		go.set(HAND_BACKDROP, "rect", hand and vmath.vector4(hand.x - hand.size / 2, hand.y - hand.size / 2, hand.size, hand.size) or NONE)
		go.set(HAND_BACKDROP, "screen", vmath.vector4(w, h, 0, 0))
	end
	models.publish("hud", layout)
	local sheet = sheets.layout(screen, info)
	models.publish("panel", sheet)
	card_scene.present(screen.card_scene, sheets.cardLevel(screen), sheet and sheet.scene, dt, info.settings)
end

return hot(..., M)
