extends GodotGoTest
## Where doors, pedestals, monsters and arrivals are placed in a room: pure
## arithmetic, so it is checked without building anything.

const HALF_WIDTH := RoomLayout.WIDTH * 0.5
const HALF_DEPTH := RoomLayout.DEPTH * 0.5


func _door_positions(count: int) -> Array[Vector3]:
	var positions: Array[Vector3] = []
	for index in count:
		positions.append(RoomLayout.door_slot(index, count)["position"])
	return positions


func test_one_door_stands_in_the_middle_of_the_north_wall() -> void:
	var slot := RoomLayout.door_slot(0, 1)
	assert_eq(slot["wall"], RoomLayout.Wall.NORTH)
	assert_eq(slot["position"], Vector3(0, 0, -HALF_DEPTH))
	assert_eq(slot["inward"], Vector3.BACK, "it faces south, into the room")


func test_doors_are_dealt_round_the_north_east_and_west_walls() -> void:
	var walls: Array = []
	for index in 4:
		walls.append(RoomLayout.door_slot(index, 4)["wall"])
	assert_eq(
		walls,
		[
			RoomLayout.Wall.NORTH,
			RoomLayout.Wall.EAST,
			RoomLayout.Wall.WEST,
			RoomLayout.Wall.NORTH,
		]
	)
	assert_eq(RoomLayout.door_slot(1, 4)["position"], Vector3(HALF_WIDTH, 0, 0))
	assert_eq(RoomLayout.door_slot(2, 4)["position"], Vector3(-HALF_WIDTH, 0, 0))


func test_doors_sharing_a_wall_are_spread_evenly_along_it() -> void:
	var first: Vector3 = RoomLayout.door_slot(0, 4)["position"]
	var second: Vector3 = RoomLayout.door_slot(3, 4)["position"]
	assert_almost_eq(first.x, -RoomLayout.WIDTH / 6.0)
	assert_almost_eq(second.x, RoomLayout.WIDTH / 6.0)
	assert_almost_eq(first.z, -HALF_DEPTH)


func test_a_full_room_of_doors_never_overlaps() -> void:
	for count in range(1, RoomLayout.MAX_DOORS + 1):
		var positions := _door_positions(count)
		for a in positions.size():
			for b in range(a + 1, positions.size()):
				var gap := positions[a].distance_to(positions[b])
				assert_true(
					gap > RoomLayout.DOOR_WIDTH + 0.6, "%d doors: %d and %d" % [count, a, b]
				)
			assert_true(
				positions[a].distance_to(RoomLayout.exit_slot()["position"]) > RoomLayout.DOOR_WIDTH
			)


func test_every_door_faces_into_the_room() -> void:
	for index in RoomLayout.MAX_DOORS:
		var slot := RoomLayout.door_slot(index, RoomLayout.MAX_DOORS)
		var position: Vector3 = slot["position"]
		var inward: Vector3 = slot["inward"]
		assert_true((position + inward).length() < position.length(), "door %d" % index)
		assert_almost_eq(inward.length(), 1.0)


func test_the_way_back_is_in_the_south_wall() -> void:
	var slot := RoomLayout.exit_slot()
	assert_eq(slot["wall"], RoomLayout.Wall.SOUTH)
	assert_eq(slot["position"], Vector3(0, 0, HALF_DEPTH))
	assert_eq(slot["inward"], Vector3.FORWARD)


func test_pedestals_are_inside_the_walls_and_apart() -> void:
	var spots: Array[Vector3] = []
	for index in RoomLayout.ITEM_SLOTS:
		var spot := RoomLayout.item_slot(index)
		assert_true(absf(spot.x) < HALF_WIDTH - 1.0 and absf(spot.z) < HALF_DEPTH - 1.0, str(index))
		assert_eq(spot.y, 0.0)
		for other in spots:
			assert_true(spot.distance_to(other) > 1.4, "slot %d crowds another" % index)
		spots.append(spot)
	assert_eq(RoomLayout.item_slot(0), Vector3(0, 0, -2.6), "the first thing is dead ahead")


func test_pedestals_leave_the_way_in_and_every_arrival_clear() -> void:
	var arrivals: Array[Vector3] = [
		RoomLayout.centre_arrival()["position"],
		RoomLayout.arrival(RoomLayout.exit_slot())["position"],
	]
	for index in RoomLayout.MAX_DOORS:
		arrivals.append(
			RoomLayout.arrival(RoomLayout.door_slot(index, RoomLayout.MAX_DOORS))["position"]
		)
	for slot in RoomLayout.ITEM_SLOTS:
		var spot := RoomLayout.item_slot(slot)
		for arrival: Vector3 in arrivals:
			assert_true(spot.distance_to(arrival) > 0.9, "slot %d is where a hero arrives" % slot)


func test_an_overfull_room_repeats_the_slots_a_step_out() -> void:
	var first := RoomLayout.item_slot(0)
	var again := RoomLayout.item_slot(RoomLayout.ITEM_SLOTS)
	assert_true(again.distance_to(first) > 0.5)
	assert_true(again.length() > first.length())


func test_arriving_through_a_door_puts_your_back_to_it() -> void:
	var from_parent := RoomLayout.arrival(RoomLayout.exit_slot())
	assert_eq(from_parent["facing"], Vector3.FORWARD, "a new arrival faces north")
	assert_almost_eq(from_parent["position"].z, HALF_DEPTH - RoomLayout.ARRIVAL_DISTANCE)
	var from_east := RoomLayout.arrival(RoomLayout.door_slot(1, 3))
	assert_eq(from_east["facing"], Vector3.LEFT)
	assert_almost_eq(from_east["position"].x, HALF_WIDTH - RoomLayout.ARRIVAL_DISTANCE)


func test_arriving_never_lands_within_reach_of_the_door_just_used() -> void:
	assert_true(RoomLayout.ARRIVAL_DISTANCE > RoomView.DOOR_REACH + 0.5)


func test_monsters_start_along_the_far_wall() -> void:
	for index in 4:
		var spot := RoomLayout.monster_slot(index)
		assert_true(spot.z < -HALF_DEPTH * 0.5, "monster %d" % index)
		assert_true(absf(spot.x) < HALF_WIDTH - Monster.WALL_MARGIN)
	assert_ne(RoomLayout.monster_slot(0), RoomLayout.monster_slot(1))


func test_clamp_inside_keeps_a_point_off_the_walls() -> void:
	var clamped := RoomLayout.clamp_inside(Vector3(99, 1.5, -99), 1.0)
	assert_eq(clamped, Vector3(HALF_WIDTH - 1.0, 1.5, -HALF_DEPTH + 1.0))
	assert_eq(RoomLayout.clamp_inside(Vector3(1, 0, 2), 1.0), Vector3(1, 0, 2))
