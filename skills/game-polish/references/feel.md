# Game feel

## Order of work
Response, then motion, then impact, then decoration. Effects on top of laggy input make it worse.

**Response**: something must change on the frame the button, key or finger goes down. Look for work hidden behind a tween, input read in the wrong callback, or a drag
threshold that is too large. `input_devices/buffering/agile_event_flushing` can help on Android when several physics steps run per frame.
On a PC, V-Sync and an uncapped frame rate decide much of the delay, and mouse movement has to arrive unsmoothed.
**Forgiveness**: remember an early input for about 100 ms (buffer), allow about 80 to 100 ms of coyote time, and make hit areas slightly generous in the player's favour.

## Shape of an action
Anticipation, acknowledgement, impact, resolution, recovery. Fast player actions skip anticipation (put it on enemies and big events). Recovery must be
interruptible.

## Starting values
| Effect | Start | Too much looks like |
| :- | :- | :- |
| Button or grab response | Scale to 0.94 in 50 ms, back over 120 ms | The UI feels rubbery |
| Move or snap | 80 to 150 ms, ease out cubic | Waiting for pieces to arrive |
| Squash and stretch | 10 to 20%, keep the area constant, settle in 200 ms | Objects look like liquid |
| Hit pause | 30 to 60 ms, big events only | The game stutters |
| Screen shake | 4 to 8 px at a 720 base, decay in 150 to 250 ms | Can't read the board |
| Particles | 8 to 20 per small event, 0.3 to 0.6 s | Hides the next decision |
| Score pop | Rise 40 px, 500 ms, near the cause | Numbers pile up |
| Haptic tick, phone | 10 to 20 ms; big event 30 to 50 ms | Constant buzzing |
| Controller rumble | Weak 0.2 to 0.4 for 80 ms; big event strong 0.6 for 150 to 250 ms (`Input.start_joy_vibration`) | A numb hand |
| Fail to retry | Under 1 s, one tap | The player leaves |

Scale strength by importance: if a normal match gets shake, a huge chain has nowhere to go. Grow combos through pitch, size and colour before count.

## Godot
- Animate the sprite, not the physics body or the container. Squash around a pivot at the contact point.
- Kill the running tween before starting another. `TRANS_BACK` and `TRANS_ELASTIC` for a bounce, `TRANS_CUBIC` with `EASE_OUT` for most movement.
- Shake the camera offset with decaying noise, not random jumps per frame. Keep the HUD still.
- Hit pause: freeze the actors involved, or use `Engine.time_scale` with a timer that ignores time scale (`create_timer(t, true, false, true)`). Never leave it set after a scene change.
- `CPUParticles2D` for small bursts; `GPUParticles2D` for many. Pool or cap bursts that can overlap, and warm up the first use so shader compilation doesn't hitch.

## Audio
- Layer an impact: a short transient, a body, and a quiet tail. Match length to the animation.
- Vary pitch by about 5% and rotate two or three samples for frequent sounds (`AudioStreamRandomizer`). Raise the pitch a semitone per combo step, and cap it.
- Limit how many copies of one sound play at once (`max_polyphony`). Buses: Music, SFX, UI. Duck music by 3 to 6 dB under big moments.
- The game must work muted. Phone speakers lose anything below about 200 Hz; on a PC there are headphones, so bass and stereo place count, and separate volume settings are expected.

## Comfort and cost
- Reduced motion: turn off shake, flashes and zooms, and keep fades and colour. No more than three flashes a second.
- Haptics: a separate switch, off respected everywhere. Don't vibrate continuously.
- Cap concurrent effects, and stop animating when idle. Constant full-rate motion on a static menu drains a battery and spins up fans.

## Playtest the change
With `addons/godotkit_devtools` in the game, keep the old and new values as two presets and switch between them while it runs (`<kit>/skills/game-verify/references/devtools.md`). Values go into the source when the user asks for it.

Have the user do the action 20 times with the old and new values, not told which is which if possible. Ask which felt more responsive, not
which looked nicer. If they can't tell, keep the cheaper one.
