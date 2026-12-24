class_name FeltWords
extends RefCounted
## What the air feels like, in a word, and what makes it so (13 §4.4), as
## text keys.

## Felt temperature below which each word holds; above the last: "felt.warm".
const WORDS := [
	[0.0, "felt.freezing"], [10.0, "felt.cold"], [18.0, "felt.cool"], [26.0, "felt.comfortable"]
]
## From these on a condition is worth a word: wetness and rain (0..1), wind
## that reaches the body (m/s), warmth of fires (degrees C).
const WET := 0.2
const RAIN := 0.05
const WIND_MS := 4.0
const FIRE_C := 1.0


static func word(felt_c: float) -> String:
	for w: Array in WORDS:
		if felt_c < float(w[0]):
			return w[1]
	return "felt.warm"


## The conditions of `v` that count now, the most pressing first.
static func conditions(v: Vitals) -> Array[String]:
	var out: Array[String] = []
	if v.wetness >= WET:
		out.append("cond.wet")
	if v.rain_on >= RAIN:
		out.append("cond.rain")
	var c := v.climate
	if c == null or v.thermal == null:
		return out
	if c.wind_eff_ms >= WIND_MS:
		out.append("cond.wind")
	if v.thermal.shelter_c(c.shelter, c.enclosure) > 0.0:
		out.append("cond.sheltered")
	if c.fire_c >= FIRE_C:
		out.append("cond.fire")
	return out
