package steamworks

import "core:testing"

@(test)
store_result_matches_only_the_clients_complete_callback :: proc(t: ^testing.T) {
	APP_ID :: 1_234_567
	USER :: 17
	stored := User_Stats_Stored{game_id = u64(APP_ID) | (u64(1) << 32), result = 1}
	message := Callback_Message{user = USER, id = 1102, data = &stored, size = 12}

	testing.expect_value(t, store_result(message, APP_ID, USER), Store_Result.Stored)
	testing.expect_value(t, store_result(message, APP_ID + 1, USER), Store_Result.None)
	testing.expect_value(t, store_result(message, APP_ID, USER + 1), Store_Result.None)
	message.user = 0
	testing.expect_value(t, store_result(message, APP_ID, USER), Store_Result.Stored)
	stored.result = 8
	testing.expect_value(t, store_result(message, APP_ID, USER), Store_Result.Rejected)
	stored.result = 3
	testing.expect_value(t, store_result(message, APP_ID, USER), Store_Result.Retry)
	message.size = 11
	testing.expect_value(t, store_result(message, APP_ID, USER), Store_Result.None)
}

@(test)
inactive_client_has_no_steam_side_effects :: proc(t: ^testing.T) {
	client: Client
	name: cstring = "ACH_TEST"
	unlocked, ok := get_achievement(&client, name)
	testing.expect(t, !unlocked && !ok)
	testing.expect(t, !set_achievement(&client, name))
	testing.expect(t, !store_stats(&client))
	testing.expect_value(t, pump(&client), Store_Result.None)
	shutdown(&client)
}
