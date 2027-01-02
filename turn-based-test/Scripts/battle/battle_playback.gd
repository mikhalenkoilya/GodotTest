class_name BattlePlayback
extends RefCounted

## Events animate detached display values. This layer never resolves a hit,
## moves a rules unit, advances the turn, or removes a combatant.
const Type = BattleEvent.Type
const CombatAudio = preload("res://Scripts/battle/combat_audio.gd")

static func play(map: TileMapLayer, ui: Node, actors: Dictionary[int, Actor],
		events: Array[BattleEvent], path: Array[Vector2i] = [],
		breakable_props: Dictionary[Vector2i, Sprite2D] = {}) -> void:
	var presented := false
	var defenses := {}
	var hook_source: Actor
	for event in events:
		var actor: Actor = actors.get(event.actor_id)
		var target: Actor = actors.get(event.target_id)
		match event.type:
			Type.OBSTACLE_BROKEN:
				var prop: Sprite2D = breakable_props.get(event.cell)
				CombatAudio.play_action(actor, event)
				await actor.perform_attack(prop)
				if is_instance_valid(prop):
					CombatAudio.play_break(actor)
					var tween := prop.create_tween().set_parallel()
					tween.tween_property(prop, "rotation", 0.2, 0.14)
					tween.tween_property(prop, "scale:y", 0.0, 0.14)
					tween.tween_property(prop, "modulate:a", 0.0, 0.14)
					await tween.finished
			Type.ATTACK, Type.SKILL, Type.OVERWATCH:
				CombatAudio.play_action(actor, event)
				if event.animation in [&"hook", &"allied_rescue"]:
					hook_source = actor
				if target and ui:
					ui.present_attack(actor.display_state, target.display_state)
					presented = true
				if event.type == Type.OVERWATCH:
					actor.sync_effects(false)
				if event.animation != &"":
					await actor.perform_attack(target, event.animation)
				elif event.type != Type.SKILL:
					await actor.perform_attack(target)
			Type.STANCE:
				await actor.present_stance(event.sword_drawn)
			Type.MOVEMENT_STARTED:
				actor.movement_started.emit(actor, map.to_global(map.map_to_local(event.cell)))
			Type.MOVED:
				var points := PackedVector2Array()
				if event.cell in path:
					while not path.is_empty():
						var cell := path.pop_front() as Vector2i
						points.append(map.to_global(map.map_to_local(cell)))
						if cell == event.cell:
							break
				if points.is_empty():
					points.append(map.to_global(map.map_to_local(event.cell)))
				await actor.present_move(points, event.animation, hook_source)
				actor.display_state.cell = event.cell
			Type.DAMAGE:
				CombatAudio.play_hit(target, event)
				target.display_state.health = event.health_after
				target.display_state.armor = event.armor_after
				if ui:
					ui.refresh_cards()
				await target.present_hit(event.absorbed, event.hp_damage, event.bypass,
					defenses.get(event.target_id, &"hit"))
				defenses.erase(event.target_id)
			Type.DEATH:
				actor.display_state.is_dead = true
				await actor.present_death()
			Type.STATUS:
				target.display_state.statuses = event.statuses_after.duplicate()
				target.display_state.refresh_flags()
				if target.effects:
					target.effects.sync_status(target.display_state)
				if ui:
					ui.refresh_cards()
				StatusPopup.spawn(map.get_tree(), target.global_position, event.name)
			Type.BUFF:
				StatusPopup.spawn(map.get_tree(), actor.global_position, event.name)
				if event.animation in [&"shield_wall", &"parry"]:
					# Replace the hit flinch with the block at the moment of impact.
					defenses[event.actor_id] = event.animation
				elif event.animation != &"":
					await actor.present_reaction(event.animation)
	if presented:
		await map.get_tree().create_timer(0.45, false).timeout
		# The scene tree timer can outlive the battle when returning to the menu.
		if is_instance_valid(ui) and ui.is_inside_tree():
			await ui.dismiss_attack_presentation()

## Also used on spawn and when playback is skipped. Keep the same display
## objects so cards and floating bars remain bound across successive actions.
static func sync(map: TileMapLayer, actors: Dictionary[int, Actor], state: BattleState) -> void:
	var watching := {}
	for watcher in state.overwatch_watchers:
		watching[watcher.unit_id] = true
	for id in actors:
		var unit := state.units[id]
		var actor := actors[id]
		unit.copy_into(actor.display_state)
		actor.sync_stance(unit.stance_skill != null)
		actor.sync_effects(watching.has(id))
		actor.global_position = map.to_global(map.map_to_local(unit.cell))
		actor.taunt_source = actors.get(unit.taunt_source_id)
		if unit.is_dead:
			actor.rest_on_ground()
