class_name MusicFade extends Resource

## How the background music gets from one song to the next.
##
## The old song fades out over [member fade_out]. The new one starts
## [member new_song_delay] seconds after the old one began fading, and fades in over
## [member fade_in]. A delay of 0 is a crossfade; a delay as long as [member fade_out]
## lets the old song fade out completely before the new one starts.
##
## To make one: right-click in the FileSystem dock, [b]Create New > Resource[/b],
## pick [b]MusicFade[/b] and save it as a [code].tres[/code] (the presets live in
## [code]res://Sounds/Music/Fades/[/code]). Then drag it into any MusicFade slot in the
## inspector, or preload it in code and pass it to [method MusicManager.fade_to].
##
## This only describes a fade. [MusicFader] is what carries one out.

## Seconds the old song takes to go from full volume to silent. 0 cuts it off.
@export_range(0.0, 10.0, 0.05, "or_greater", "suffix:s") var fade_out := 1.0

## Seconds after the old song starts fading before the new one starts playing, from its
## beginning.
@export_range(0.0, 10.0, 0.05, "or_greater", "suffix:s") var new_song_delay := 0.0

## Seconds the new song takes to go from silent to full volume. 0 starts it at full volume.
@export_range(0.0, 10.0, 0.05, "or_greater", "suffix:s") var fade_in := 1.0

## The shape of a fade: volume from 0 (silent) to 1 (full) along the fade, left to
## right. A fade-in follows it forwards, a fade-out backwards. Draw it from 0 on the
## left up to 1 on the right.
##
## Leave it empty for an even crossfade, where the two songs together stay at a steady
## loudness.
@export var shape : Curve

## The volume [param progress] of the way through a fade-in, from 0 (silent) to 1 (full).
## A fade-out is the same thing backwards: [code]volume_at(1.0 - progress)[/code].
func volume_at(progress: float) -> float:
	progress = clampf(progress, 0.0, 1.0)
	if shape == null:
		return sin(progress * PI * 0.5)
	return clampf(shape.sample_baked(progress), 0.0, 1.0)
