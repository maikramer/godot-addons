extends SceneTree
var bad := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		bad += 1
		push_error(message)


# Every half hour from the previous implementation. Only transitions and
# selected physical observations need storing to replay both seasons.
func compare_climates() -> void:
	var baseline: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://tests/weather_reference.json")
	)
	var states := 0
	for month in baseline:
		var winter := int(month) == 1
		for profile in baseline[month]:
			var kernel := ElementsKernel.new()
			var row: Dictionary = baseline[month][profile]
			var query: Dictionary = {
				"profile": profile,
				"month": int(month),
				"latitude": 69 if winter else (-36 if profile == "Tropical" else 50),
				"longitude": -10 if winter else 0,
				"seed": 1217 if winter else 317
			}
			var expected := ""
			for i in range(384 if winter else 192):
				query.hours = i * .5
				var state := kernel.request(query)
				expected = row.transitions.get(str(i), expected)
				check(
					state.weather == expected, "%s month %s at %s" % [profile, month, query.hours]
				)
				states += 1
				for sample in row.samples:
					if sample[0] != i:
						continue
					var actual := [
						state.temperature_c,
						state.wetness,
						state.snow_depth_m,
						state.sky.ambient_lux,
						state.sky.altitude,
						state.sky.illuminated
					]
					for j in actual.size():
						var target: float = sample[j + 1]
						check(
							absf(actual[j] - target) < .0001 * maxf(1, absf(target)),
							"Climate sample %s %s %s field %d" % [profile, month, i, j]
						)
	check(states == 2880, "Complete climate baseline")


func _init() -> void:
	compare_climates()
	var k := ElementsKernel.new()
	var full := k.request({"hours": 0, "day": 29, "preset": "Clear"})
	var phys := k.request(
		{"hours": 0, "day": 29, "preset": "Clear", "moon_gain": 1., "night_gain": 1.}
	)
	check(full.hour == 0. and full.sky.altitude < -16., "Midnight")
	check(
		full.sky.ev == phys.sky.ev and full.sky.meter == phys.sky.meter and full.sky.ev == 8.,
		"Physical metering"
	)
	check(
		(
			full.sky.moon_lux == phys.sky.moon_lux
			and full.sky.moon_light_lux > 4000.
			and phys.sky.moon_light_lux < .32
		),
		"Lunar gain"
	)
	check(full.sky.ambient_lux > 1499. and phys.sky.ambient_lux < .001, "Night floor")
	var ambient_only := k.request({"hours": 0, "day": 29, "preset": "Clear", "moon_gain": 1.})
	check(
		(
			is_equal_approx(ambient_only.sky.cloud_luma, phys.sky.cloud_luma)
			and full.sky.cloud_luma > phys.sky.cloud_luma
		),
		"Only moon gain illuminates clouds"
	)
	check(absf(full.sky.illuminated - .989425) < .00001, "Lunar phase on 29 June")
	var midday := k.request({"hours": 12, "day": 21, "preset": "Clear"})
	check(midday.sky.altitude > 63. and midday.sky.altitude < 64., "Solstice at latitude 50")
	check(
		(
			midday.sky.moon_altitude > 2.
			and midday.sky.moon_light_lux > 0.
			and midday.sky.moon_light_lux < midday.sky.moon_lux * 20000.
		),
		"Moon low above horizon at noon"
	)
	var leap := k.request({"year": 2024, "month": 2, "day": 28, "hours": 25.25})
	check(leap.date.day == 29. and leap.hour == 1.25, "Leap day")
	var k2 := ElementsKernel.new()
	var plan: Array = k2.request({"op": "forecast", "count": 168}).forecast
	k2.request({})
	for i in plan.size():
		check(k2.request({"hours": 9. + i}).weather == plan[i], "Forecast")
	for profile in ["Temperate", "Tundra", "Desert", "Alpine", "Tropical"]:
		for name in [
			"Clear",
			"PartlyCloudy",
			"Overcast",
			"Fog",
			"Drizzle",
			"Rain",
			"Thunderstorm",
			"Snow",
			"Blizzard",
			"DustStorm"
		]:
			var r := k.request({"profile": profile, "preset": name})
			check(r.weather == name and is_finite(r.sky.ev) and r.visibility_m > 0., profile + name)
	k.request({"op": "reset"})
	k.request({"preset": "Clear", "hours": 0})
	k.request({"preset": "Rain", "transition": 3600, "hours": 1})
	var half := k.request({"preset": "Rain", "hours": 1.5})
	check(is_equal_approx(half.precipitation_mm_h, 2.), "Continuous transition")
	var data := k.request({"op": "save"})
	var corrupted: Dictionary = JSON.parse_string(data.data)
	corrupted.strikes.need = -1e8
	check(
		k.request({"op": "restore", "data": JSON.stringify(corrupted)}).has("error"),
		"Invalid schedule"
	)
	var restored := ElementsKernel.new()
	check(restored.request({"op": "restore", "data": data.data}).ok, "Restore")
	for backend in [k, restored]:
		var after: Dictionary = backend.request({"preset": "Rain", "hours": 2})
		check(after.precipitation_mm_h == 4. and after.wetness > 0., "Wetness")
	var bolt := k.request({"op": "bolt", "height": 800})
	check(bolt.channels.size() > 1 and bolt.times.size() > 1, "Lightning")
	check(
		k.moon_map().size() == 512 * 256 and k.star_map().size() == 2048 * 1024 * 3, "Atlas bytes"
	)
	check(k.wind_at(Vector3.ZERO, 0., Vector2.RIGHT, 1., 1.) == Vector3.ZERO, "Wind boundary")
	var legacy := ElementsKernel.new()
	var snapshot := FileAccess.get_file_as_string("res://tests/weather_snapshot.json")
	check(
		legacy.request({"op": "restore", "data": snapshot}).get("ok", false),
		"Restore prior snapshot"
	)
	var open: Dictionary = legacy.request({"op": "history"}).today
	check(
		open.observed_hours == 12 and is_equal_approx(open.mean_temperature_c, 17.329052),
		"Weighted hours"
	)
	open.observed_hours = 0
	legacy.request({"preset": "Rain", "hours": 21})
	check(
		legacy.request({"op": "history"}).today.observed_hours == 13,
		"Resume without sharing history"
	)
	legacy.request({"preset": "Rain", "hours": 24})
	var history := legacy.request({"op": "history"})
	check(
		(
			history.today == null
			and history.summary.observed_hours == 16
			and history.summary.precipitation_mm == 64
		),
		"Close at midnight"
	)
	legacy.request({"preset": "Rain", "hours": 3})
	check(legacy.request({"op": "history"}).days.is_empty(), "Rewind")
	var reference := legacy.request({"op": "bolt", "height": 50, "seed": "42"})
	check(
		(
			reference.times.size() == 3
			and is_equal_approx(reference.amplitudes[1], .23015761)
			and is_equal_approx(reference.channels[0][2][1][1], 7.9666157)
		),
		"Seeded lightning"
	)
	var surface := k.request(
		{
			"domain": "land",
			"op": "material",
			"color": [.31, .44, .18],
			"normal": [.8, .6, 0],
			"snow": .65,
			"rain": .8,
			"time": .43,
			"pool": .94,
			"x": -.6,
			"z": .18,
			"wet": .78,
			"roughness": .62,
			"metallic": .1
		}
	)
	check(
		(
			is_equal_approx(surface.normal[2], .0844231)
			and is_equal_approx(surface.reflectance[0], .36234018)
			and is_equal_approx(surface.roughness, .47502202)
		),
		"Wet material, rain ripples and snow on slopes"
	)
	print("Kernel failures ", bad)
	quit(int(bad > 0))
