extends TestCase
## ShaderClock.beat: the value that moves dither patterns from frame to frame.


func test_the_pattern_stands_still_without_blending() -> void:
	for n in 5:
		check_eq(ShaderClock.beat(n, false), 0.0)


func test_a_few_frames_fill_the_pattern_evenly() -> void:
	var seen: Array[float] = []
	for n in range(1019, 1035):  # across the wrap of the counter
		var b := ShaderClock.beat(n, true)
		check(b >= 0.0 and b < 1.0, "in 0..1")
		seen.append(b)
	seen.sort()
	for i in range(1, seen.size()):
		check(seen[i] - seen[i - 1] < 0.2, "a gap of %.2f" % (seen[i] - seen[i - 1]))
