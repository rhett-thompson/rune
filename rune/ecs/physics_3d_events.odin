package ecs

import b3 "vendor:box3d"

Physics_Hit_Event_3D :: struct {
	a, b: Physics_Shape,
	point, normal: [3]f32, // World-space point and unit normal from A to B.
	approach_speed: f32, // Positive relative normal speed in metres per second.
}

// Borrowed until the next 3D physics update or shutdown. Check that handles
// are still alive if other systems can remove bodies while consuming events.
physics_3d_hit_events :: proc(world: ^World) -> []Physics_Hit_Event_3D {
	return world.physics_3d_hit_event_buffer[:]
}

// Copy native event arrays before gameplay can invalidate them.
collect_box3d_events :: proc(world: ^World) {
	state := &world.physics_3d
	contacts := b3.World_GetContactEvents(world.box3d_world)
	for event in contacts.endEvents[:contacts.endCount] {
		physics_pair_event(
			state,
			b3.StoreShapeId(event.shapeIdA),
			b3.StoreShapeId(event.shapeIdB),
			false,
			.End,
		)
	}
	for event in contacts.beginEvents[:contacts.beginCount] {
		physics_pair_event(
			state,
			b3.StoreShapeId(event.shapeIdA),
			b3.StoreShapeId(event.shapeIdB),
			false,
			.Begin,
		)
	}
	for event in contacts.hitEvents[:contacts.hitCount] {
		a,a_found := physics_3d_entity_from_shape(world,event.shapeIdA)
		b,b_found := physics_3d_entity_from_shape(world,event.shapeIdB)
		if !a_found || !b_found {continue}
		append(&world.physics_3d_hit_event_buffer,Physics_Hit_Event_3D{
			a=a,b=b,
			point={f32(event.point.x),f32(event.point.y),f32(event.point.z)},
			normal={event.normal.x,event.normal.y,event.normal.z},
			approach_speed=event.approachSpeed,
		})
	}
	sensors := b3.World_GetSensorEvents(world.box3d_world)
	for event in sensors.endEvents[:sensors.endCount] {
		physics_pair_event(
			state,
			b3.StoreShapeId(event.sensorShapeId),
			b3.StoreShapeId(event.visitorShapeId),
			true,
			.End,
		)
	}
	for event in sensors.beginEvents[:sensors.beginCount] {
		physics_pair_event(
			state,
			b3.StoreShapeId(event.sensorShapeId),
			b3.StoreShapeId(event.visitorShapeId),
			true,
			.Begin,
		)
	}
}

physics_3d_entity_from_shape :: proc(world: ^World, shape: b3.ShapeId) -> (Physics_Shape, bool) {
	if !b3.Shape_IsValid(shape) {return {}, false}
	result, found := world.physics_3d.shapes[b3.StoreShapeId(shape)]
	return result, found && is_alive(world, result.entity)
}
