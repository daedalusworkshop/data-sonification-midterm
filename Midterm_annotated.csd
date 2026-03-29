<CsoundSynthesizer>
<CsOptions>
-o dac
</CsOptions>

; =====================================================================
; MIDTERM — Annotated Study Version
; =====================================================================
;
; This piece is a two-layer texture:
;
;   Layer 1 — A sustained harmonic drone (instr 1)
;             Built from the overtone series of C2, with slow
;             independent amplitude wobbles on each partial.
;
;   Layer 2 — Hundreds of short "grains" derived from a real audio
;             recording (instr 2). Each grain carries the pitch,
;             loudness, and position of one detected note-onset from
;             that recording.
;
;   Master bus (instr 99) — Everything written by instrs 1 and 2
;             goes through a shared audio channel called "bus",
;             then gets compressed and reverb-drenched before output.
;
; The piece unfolds over 68 seconds. The drone runs the entire time.
; The grains start immediately (time 0) and keep arriving until just
; past 60 s. Both fade out together via a 10-second tail in instr 99.

<CsInstruments>

; =====================================================================
; GLOBAL SETTINGS
; =====================================================================
;
; sr = 48000        — sample rate: 48,000 samples per second (studio
;                     quality; CD is 44,100)
; ksmps = 64        — control period: Csound recomputes k-rate
;                     variables every 64 samples (~1.3 ms).
;                     Smaller = smoother envelopes, higher CPU cost.
; nchnls = 1        — one output channel (mono)
; 0dbfs = 1         — amplitude scale: 1.0 = 0 dBFS (full scale).
;                     All amplitude values below are in this 0–1 range.

sr     = 48000
ksmps  = 64
nchnls = 1
0dbfs  = 1


; =====================================================================
; GLOBAL CONSTANTS (defined with #define so they read like labels)
; =====================================================================
;
; These are the named numbers used throughout the instruments.
; Putting them here lets you change a value once and have it
; propagate everywhere. The $ prefix recalls the value.
;
;   FREQ_LOW / FREQ_HIGH — the bottom and top of the pitch range
;                          that instr 2 maps raw sensor data onto.
;                          C2 (65.41 Hz) to C7 (2093 Hz) — roughly
;                          five octaves.
;
;   AMP_SCALE — the peak amplitude ceiling for one grain (0.3 = −10 dB).
;               Keeps individual grains from clipping before the
;               compressor can catch them.
;
;   DECAY_DUR — defined but not directly used in any instrument below.
;               Likely left from an earlier design sketch (5.5 s decay).
;
;   MAKEUP_GAIN — gain applied after compression (2.5×).
;                 Compression reduces loud peaks; makeup gain
;                 restores the overall level.
;
;   COMP_KNEE_LO / COMP_KNEE_HI — the soft-knee window of the
;                 compressor in dB (60–72 dB). Signals below 60 dB
;                 are not compressed; above 72 dB they are fully
;                 compressed; between those values the transition is
;                 smooth (the "knee").
;
;   COMP_RATIO — 4:1 compression ratio. For every 4 dB above the
;                threshold, only 1 dB comes through. Tames peaks
;                without sounding like hard limiting.
;
;   REVERB_SIZE — reverbsc room size parameter (0–1). 0.98 is a huge,
;                 cathedral-sized space. Very long decay tail.
;
;   REVERB_CUTOFF — reverbsc's internal low-pass filter frequency
;                   (Hz). 3000 Hz rolls off high-frequency content
;                   inside the reverb, making it sound warmer/darker.
;
;   REVERB_MIX — wet/dry blend (0.8 = 80% reverb, 20% dry).
;                Almost entirely wet — the piece lives in the reverb.

#define FREQ_LOW    #65.41#
#define FREQ_HIGH   #2093.0#
#define AMP_SCALE   #0.3#
#define DECAY_DUR   #5.5#

#define MAKEUP_GAIN  #2.5#
#define COMP_KNEE_LO #60#
#define COMP_KNEE_HI #72#
#define COMP_RATIO   #4#
#define REVERB_SIZE   #0.98#
#define REVERB_CUTOFF #3000#
#define REVERB_MIX    #0.8#


; =====================================================================
; INSTR 2 — One "grain" from recorded audio data
; =====================================================================
;
; This instrument plays one short pitched event — a single note-onset
; detected in a real recording. The score contains ~1,600 of these,
; each triggered at a precise time with its own pitch and amplitude.
;
; Each note in the score looks like:
;   i2   <start_time>  6   <p4_amp>  <p5_sensor>
;        ↑             ↑   ↑         ↑
;        instr 2       dur loudness  raw pitch value (from recording)
;
; Every grain is exactly 6 seconds long — long enough for slow
; attack + sustain + decay. The grains overlap heavily.
;
; PARAMETERS:
;   p3 = duration (always 6 s in this score)
;   p4 = amplitude in arbitrary units (can be negative — see below)
;   p5 = raw pitch value from the original sensor/analysis (80–28969)

instr 2

  ; ------------------------------------------------------------------
  ; AMPLITUDE MAPPING
  ; ------------------------------------------------------------------
  ;
  ; The score's p4 values are in a custom unit range roughly −1 to 3.
  ; We need to turn that into a 0dbfs amplitude (0.0 to ~AMP_SCALE).
  ;
  ; The formula normalises p4 into [0, 1] by using the known range:
  ;   min p4 ≈ −0.98   →  (p4 + 0.98) maps −0.98→0, 2.85→3.83
  ;   denominator 2.85 + 0.98 = 3.83  so the result is 0–1
  ; Then multiply by AMP_SCALE (0.3) to keep grains below full scale.
  ;
  ; The second line clamps negative results to 0 (ternary: if < 0, use 0).
  ; This handles the occasional negative p4 values in the score — those
  ; grains are essentially silent rather than "inverted loud".

  iamt  = (p4 + 0.98) / (2.85 + 0.98) * $AMP_SCALE.
  iamt  = (iamt < 0 ? 0 : iamt)

  ; ------------------------------------------------------------------
  ; PITCH MAPPING — raw sensor value → Hz → snapped to pentatonic
  ; ------------------------------------------------------------------
  ;
  ; Step 1: Clamp the raw sensor value to the valid range [81, 28969].
  ;         Values outside that range would produce frequencies below
  ;         FREQ_LOW or above FREQ_HIGH.

  ifraw  = (p5 <    81 ?    81 : (p5 > 28969 ? 28969 : p5))

  ; Step 2: Logarithmic frequency mapping.
  ;         The sensor range is mapped onto [FREQ_LOW, FREQ_HIGH] on a
  ;         log scale (equal-ratio spacing, like a piano keyboard).
  ;
  ;   Formula:  freq = FREQ_LOW × (FREQ_HIGH/FREQ_LOW)^( log(ifraw/80) / log(28970/80) )
  ;
  ;   Why log? Because human pitch perception is logarithmic. Equal
  ;   sensor steps should feel like equal musical intervals, not equal
  ;   Hz jumps. This is the same math that converts MIDI note numbers
  ;   to Hz: each octave doubles the frequency.

  ifreq  = $FREQ_LOW. * exp(log($FREQ_HIGH. / $FREQ_LOW.) * log(ifraw / 80) / log(28970 / 80))

  ; Step 3: Convert Hz → MIDI note number.
  ;   MIDI 69 = A4 = 440 Hz. Every 12 semitones = one octave = ×2 in Hz.
  ;   imidi = 69 + 12 × log2(freq / 440)

  imidi     = 69 + 12 * log(ifreq / 440) / log(2)

  ; Step 4: Extract octave (ioct) and scale degree (ideg, 0–11 semitones).
  ;   int() truncates toward zero, giving the octave number.
  ;   The remainder is the pitch class within that octave (0=C, 2=D, etc.).

  ioct      = int(imidi / 12)
  ideg      = imidi - ioct * 12

  ; Step 5: Find the nearest note in the pentatonic scale.
  ;   The five degrees used are 0, 2, 4, 7, 9 (C D E G A — a major
  ;   pentatonic scale, with C=0). This snaps every grain to one of
  ;   these five pitch classes, no matter what the sensor value was.
  ;
  ;   The logic is a chain of comparisons: start by assuming the
  ;   nearest candidate is degree 0 (C). Then compare against each
  ;   other degree in turn, keeping whichever is closer to ideg.
  ;
  ;   id0 = |ideg − 0|   how far is the raw pitch from C?
  ;   id2 = |ideg − 2|   how far from D?   etc.
  ;
  ;   isnap begins at the winning degree between 0 and 2, then
  ;   progressively challenges 4, 7, 9. The final isnap is the
  ;   closest pentatonic degree.

  id0       = abs(ideg - 0)
  id2       = abs(ideg - 2)
  id4       = abs(ideg - 4)
  id7       = abs(ideg - 7)
  id9       = abs(ideg - 9)
  isnap     = (id0  <= id2  ? 0  : 2)
  isnap     = (abs(ideg - isnap) <= id4  ? isnap : 4)
  isnap     = (abs(ideg - isnap) <= id7  ? isnap : 7)
  isnap     = (abs(ideg - isnap) <= id9  ? isnap : 9)

  ; Step 6: Rebuild the final MIDI note from snapped octave + degree,
  ;         then convert back to Hz for the oscillator.
  ;   The snapped frequency will be one of the five pentatonic pitches
  ;   in whichever octave the original sensor pitch fell in.

  imidi_s   = ioct * 12 + isnap
  ifreq     = 440 * exp(log(2) * (imidi_s - 69) / 12)

  ; ------------------------------------------------------------------
  ; AMPLITUDE ENVELOPE
  ; ------------------------------------------------------------------
  ;
  ; linseg draws a piecewise-linear envelope:
  ;   0 → iamt in 0.6 s   (attack: slow fade in)
  ;   iamt for 0.4 s       (short sustain at peak)
  ;   iamt → 0 in 5.0 s   (long decay — most of the 6-second note)
  ;
  ; This slow attack means consecutive grains blend into each other:
  ; the next grain has started growing before this one has peaked.
  ; That continuous crossfading is what gives the texture its
  ; seamless, flowing quality — there are no hard note boundaries.

  kenv  linseg  0, 0.6, iamt, 0.4, iamt, 5.0, 0

  ; ------------------------------------------------------------------
  ; CLICK SUPPRESSION ENVELOPE
  ; ------------------------------------------------------------------
  ;
  ; Even with a slow linseg envelope, Csound can produce a tiny
  ; DC-offset click when an instrument instance starts or stops
  ; (because the oscillator phase begins mid-cycle). aclick is a
  ; separate fast ramp that multiplies the audio, ensuring:
  ;   — 5 ms fade-in at the very start
  ;   — the middle stays at 1.0 (no effect)
  ;   — 5 ms fade-out right at the end
  ;
  ; This is standard practice: always gate your output with a short
  ; ramp to prevent audible clicks on note boundaries.

  aclick linseg 0, 0.005, 1, p3 - 0.01, 1, 0.005, 0

  ; ------------------------------------------------------------------
  ; DETUNED UNISON (chorus / "fat" oscillators)
  ; ------------------------------------------------------------------
  ;
  ; Instead of one oscillator, two are used — one tuned slightly sharp,
  ; one slightly flat. The slight pitch difference causes slow beating
  ; between them (constructive/destructive interference), making the
  ; sound pulse and shimmer even on sustained notes.
  ;
  ; idetup = 1.00173 → +3 cents sharp  (1 cent = 1/100 semitone)
  ; idetdn = 0.99827 → −3 cents flat
  ;
  ; Both oscillators use function table 1 (a custom waveform defined
  ; in the score section). They share the kenv amplitude envelope,
  ; scaled to 0.55 each — two at 0.55 sum to at most 1.1 when in
  ; phase, but average closer to 0.77 due to the beating, keeping
  ; levels safe.

  idetup  = 1.00173
  idetdn  = 0.99827
  aup   oscili  kenv * 0.55, ifreq * idetup, 1
  adn   oscili  kenv * 0.55, ifreq * idetdn, 1

  ; Combine the two oscillators and apply the click suppressor.
  asig  = (aup + adn) * aclick

  ; Send the result to the shared audio bus instead of directly to
  ; the output. chnmix adds asig to whatever is already in "bus" —
  ; all simultaneously active grains accumulate here together.

  chnmix asig, "bus"
endin


; =====================================================================
; INSTR 1 — The harmonic drone
; =====================================================================
;
; This instrument runs the entire 68 seconds of the piece (see score).
; It synthesises a rich, slowly breathing drone built on the overtone
; series of C2 (65.41 Hz). This is additive synthesis by hand:
; each partial is one oscillator, tuned to a whole-number multiple
; of C2, summed together.
;
; The partials used — and their relationship to C2:
;
;   iC2 = 65.41 Hz    = 1 × C2    (fundamental — the root)
;   iG2 = 65.41 × 3/2 = 98.1 Hz  = 3rd harmonic's sub — actually G2
;                                   (a perfect fifth above C2)
;   iC3 = 65.41 × 2   = 130.8 Hz = 2nd harmonic — octave of C2
;   iE3 = 65.41 × 5/2 = 163.5 Hz = 5th harmonic — major third
;   iG3 = 65.41 × 3   = 196.2 Hz = 3rd harmonic — perfect fifth
;   iC4 = 65.41 × 4   = 261.6 Hz = 4th harmonic — two octaves up
;
; Two overtone doublings are added for brightness:
;   iC2 × 2 = C3  (av1h, soft extra shimmer on C2)
;   iC3 × 2 = C4  (av3h, soft extra shimmer on C3)
;
; Together these spell out a C major chord spread across three
; octaves. The result is a slowly evolving, slightly luminous
; sustained chord — more like a distant organ or string cluster
; than a sharp attack instrument.

instr 1
  idur    = p3
  ifade   = 8      ; seconds for fade-in and fade-out

  ; Master fade envelope: 8 s ramp up → hold → 8 s ramp down.
  ; Multiplied into every partial below so the drone rises and
  ; falls gently at the start and end of the piece.

  kmaster linseg 0, ifade, 1, idur - ifade*2, 1, ifade, 0

  ; ------------------------------------------------------------------
  ; LFO BANK — six independent slow oscillators
  ; ------------------------------------------------------------------
  ;
  ; Each partial gets its own LFO (Low Frequency Oscillator) that
  ; slowly wobbles its amplitude. This is what makes the drone
  ; "breathe" — you hear the partials drifting in and out of
  ; prominence independently, giving a living, organic quality.
  ;
  ; All LFOs use function table 2 (a pure sine wave, f2 in score).
  ; Their rates are all different primes of a fraction of 1 Hz,
  ; so they never synchronise — the beating pattern never repeats
  ; in a noticeable cycle:
  ;
  ;   klfo1: ±0.12 amplitude, 0.07 Hz (14-second cycle)
  ;   klfo2: ±0.10 amplitude, 0.11 Hz  (9-second cycle)
  ;   klfo3: ±0.09 amplitude, 0.05 Hz (20-second cycle)
  ;   klfo4: ±0.08 amplitude, 0.13 Hz  (8-second cycle)
  ;   klfo5: ±0.11 amplitude, 0.09 Hz (11-second cycle)
  ;   klfo6: ±0.07 amplitude, 0.06 Hz (17-second cycle)
  ;
  ; The LFO amplitude is added to a fixed bias amplitude in each
  ; partial (e.g. 0.08 + klfo1 ranges from −0.04 to +0.20).
  ; A negative instantaneous value would just phase-cancel a bit —
  ; the total summed drone never goes silent.

  klfo1   oscili 0.12, 0.07, 2
  klfo2   oscili 0.10, 0.11, 2
  klfo3   oscili 0.09, 0.05, 2
  klfo4   oscili 0.08, 0.13, 2
  klfo5   oscili 0.11, 0.09, 2
  klfo6   oscili 0.07, 0.06, 2

  ; Frequency definitions (see explanation above)
  iC2 = 65.41
  iG2 = iC2 * 3/2
  iC3 = iC2 * 2
  iE3 = iC2 * 5/2
  iG3 = iC2 * 3
  iC4 = iC2 * 4

  ; ------------------------------------------------------------------
  ; PARTIAL OSCILLATORS
  ; ------------------------------------------------------------------
  ;
  ; Each av# is one partial of the drone chord.
  ; Amplitude = kmaster × (fixed_bias + lfo_wobble)
  ;
  ; The bias values are set so higher partials are quieter — a natural
  ; rolloff shape. The LFO amplitudes are proportionally smaller too.
  ;
  ;   av1 (C2)  bias 0.08, lfo ±0.12  → dynamic range 0 to 0.20
  ;   av2 (G2)  bias 0.18, lfo ±0.10  → 0.08 to 0.28  (loudest partial)
  ;   av3 (C3)  bias 0.18, lfo ±0.09  → 0.09 to 0.27
  ;   av4 (E3)  bias 0.13, lfo ±0.08  → 0.05 to 0.21
  ;   av5 (G3)  bias 0.13, lfo ±0.11  → 0.02 to 0.24
  ;   av6 (C4)  bias 0.10, lfo ±0.07  → 0.03 to 0.17
  ;
  ; Two fixed overtone doublings (no LFO — they are subtle accents):
  ;   av1h (C3)  fixed at 0.10
  ;   av3h (C4)  fixed at 0.07

  av1 oscili kmaster * (0.08 + klfo1), iC2, 1
  av2 oscili kmaster * (0.18 + klfo2), iG2, 1
  av3 oscili kmaster * (0.18 + klfo3), iC3, 1
  av4 oscili kmaster * (0.13 + klfo4), iE3, 1
  av5 oscili kmaster * (0.13 + klfo5), iG3, 1
  av6 oscili kmaster * (0.10 + klfo6), iC4, 1

  av1h oscili kmaster * 0.10, iC2 * 2, 1
  av3h oscili kmaster * 0.07, iC3 * 2, 1

  ; Sum all partials and send to the shared audio bus.
  ; Like instr 2, the drone does NOT write directly to the output —
  ; it goes through the bus so instr 99 can process it together
  ; with the grains.

  adrone = av1 + av2 + av3 + av4 + av5 + av6 + av1h + av3h
  chnmix adrone, "bus"
endin


; =====================================================================
; INSTR 99 — Master bus: compressor + reverb + output + fade
; =====================================================================
;
; This instrument runs alongside everything else for 68 seconds.
; It does not generate sound — it processes what arrives on "bus".
;
; The number 99 is a convention: high instrument numbers are often
; used for global/utility instruments so they don't clash with the
; "musical" instruments (1, 2, 3 …).

instr 99

  ; Read the accumulated audio from the shared bus channel.
  ; All running instances of instr 1 and instr 2 have been mixing
  ; into "bus" since the last k-period. abus is the sum of everything.

  abus    chnget  "bus"

  ; ------------------------------------------------------------------
  ; DYNAMIC COMPRESSION
  ; ------------------------------------------------------------------
  ;
  ; compress is Csound's built-in compressor/limiter.
  ; Arguments: compress(asig, acomp, thresh, low_knee, high_knee,
  ;                      ratio, attack, release, lookahead)
  ;
  ;   asig / acomp — same signal used for both input and sidechain
  ;                  (the signal controls its own compression)
  ;   0            — threshold below which NO compression happens
  ;   COMP_KNEE_LO — soft-knee start: 60 dB
  ;   COMP_KNEE_HI — soft-knee end:   72 dB
  ;   COMP_RATIO   — 4:1 above the knee
  ;   0.01 s       — attack time (how fast compression engages)
  ;   0.2 s        — release time (how fast it lets go)
  ;   0.05 s       — lookahead (allows pre-compression before peaks)
  ;
  ; Why compress here? With ~1,600 grains overlapping, some moments
  ; accumulate a lot of energy and others are sparse. The compressor
  ; smooths out those peaks so the reverb tail doesn't suddenly
  ; explode in volume, and keeps the piece at a consistent loudness.

  acmp    compress abus, abus, 0, $COMP_KNEE_LO., $COMP_KNEE_HI., $COMP_RATIO., 0.01, 0.2, 0.05

  ; Apply makeup gain after compression restores overall level.
  adry    = acmp * $MAKEUP_GAIN.

  ; ------------------------------------------------------------------
  ; REVERB
  ; ------------------------------------------------------------------
  ;
  ; reverbsc is a high-quality algorithmic reverb (based on Sean
  ; Costello's Freeverb-style design). It always outputs stereo
  ; (awetL, awetR) even though we're working in mono. We average
  ; the two channels to get a mono wet signal.
  ;
  ; REVERB_SIZE = 0.98 → very large room. Decay is many seconds.
  ; REVERB_CUTOFF = 3000 Hz → internal low-pass filter; high
  ;   frequencies decay faster than low frequencies, mimicking
  ;   how real rooms absorb treble. The result sounds warmer.
  ;
  ; The mix formula:
  ;   amix = adry × (1 − 0.8) + awet × 0.8
  ;        = adry × 0.2        + awet × 0.8
  ;
  ; 80% of what you hear is the reverb tail; 20% is the direct signal.
  ; This is an extremely wet setting — the piece essentially lives
  ; inside the reverb. Individual grains lose their hard edges and
  ; merge into a continuous wash of sound.

  awetL, awetR  reverbsc adry, adry, $REVERB_SIZE., $REVERB_CUTOFF.
  awet    = (awetL + awetR) * 0.5
  amix    = adry * (1 - $REVERB_MIX.) + awet * $REVERB_MIX.

  ; ------------------------------------------------------------------
  ; MASTER FADE-OUT
  ; ------------------------------------------------------------------
  ;
  ; linseg: hold 1.0 for 58 seconds, then ramp to 0 over 10 seconds.
  ; The score runs to t=68 s; this fade begins at t=58 s and reaches
  ; silence right at the end. The grains themselves stop arriving
  ; around t=60 s — so this fade catches whatever reverb tail is still
  ; decaying and brings it gracefully to silence.

  kfade   linseg  1, 58, 1, 10, 0
  out     amix * kfade

  ; IMPORTANT: clear the bus after reading it each k-period.
  ; Without this, the audio from instr 2 and instr 1 would accumulate
  ; across k-cycles instead of being fresh each time. Every k-period:
  ;   1. instr 1 and instr 2 mix their audio into "bus"
  ;   2. instr 99 reads the bus (chnget), processes it, outputs it
  ;   3. instr 99 clears the bus (chnclear) ready for the next cycle
  ; The instrument numbering ensures 99 runs last each cycle.

  chnclear "bus"
endin

</CsInstruments>

<CsScore>

; =====================================================================
; FUNCTION TABLES
; =====================================================================
;
; f1 — Custom waveform for the grain oscillators and drone partials.
;
;   f1  0  4096  10  <harmonic_amplitudes…>
;
;   GEN10 fills a wavetable by summing sine harmonics.
;   Each number after the table size is the relative amplitude of
;   harmonic 1, 2, 3, … (partial 1 = fundamental, 2 = octave, etc.)
;
;   f1's amplitudes:
;     H1:  1.000   (fundamental — full strength)
;     H2:  0.622   (octave — strong second harmonic)
;     H3:  0.091   (12th — weak)
;     H4:  0.109   (two octaves — moderate)
;     H5:  0.018
;     H6:  0.009
;     H7:  0.004
;     H8:  0.010
;     H9:  0.002
;     H10–H14: very small (0.001 or less)
;
;   This rolloff shape gives the oscillators a slightly reedy,
;   organ-like tone — not a pure sine (too plain), not a sawtooth
;   (too harsh). The strong H2 makes it sound hollow and open.
;   Every grain (instr 2) and every drone partial (instr 1) uses
;   this waveform, so there is timbral unity across both layers.
;
; f2 — Pure sine wave.
;   f2  0  4096  10  1
;   GEN10 with a single "1" = one harmonic at full strength = sine.
;   Used only by the LFOs in instr 1. A sine LFO produces a smooth,
;   continuously varying wobble with no abrupt direction changes.

f1 0 4096 10   1.000 0.622 0.091 0.109 0.018 0.009 0.004 0.010 0.002 0.001 0.001 0.000 0.001 0.001
f2 0 4096 10 1

; =====================================================================
; SUSTAINED INSTRUMENTS
; =====================================================================
;
; i1  0 68   — drone runs for 68 s starting at time 0
; i99 0 68   — master bus processor also runs for 68 s
;
; Both start at the same moment and end together. instr 99 must
; run concurrently with everything else so it can process the bus
; in real time.

i1  0 68
i99 0 68

; =====================================================================
; GRAIN EVENTS (instr 2) — ~1,600 lines
; =====================================================================
;
; FORMAT:   i2   <start>   6   <p4>   <p5>
;                  ↑        ↑    ↑      ↑
;              onset time  dur  amp   raw pitch
;
; START TIME: precise to 8 decimal places (sub-millisecond accuracy).
;   The times were extracted from a real audio recording — these are
;   the exact moments note onsets were detected. The irregular spacing
;   reflects the rhythm of the original performance, not a metronome.
;
;   Early section (t=0–5 s): sparse, a few widely spaced grains.
;   Dense section (t=15–27 s): many grains very close together —
;     sometimes 10+ grains within a single second.
;   Climax (t=25–50 s): extremely dense, with groups of events
;     separated by only hundredths of a second. This is where the
;     original performance was most active.
;   Late section (t=50–60 s): gradually sparser again — the texture
;     thins out, leaving space for the reverb tail.
;   Final event: exactly t=60.0 (a neat compositional ending point).
;
; AMPLITUDE (p4): values roughly from −1 to +3.
;   Negative values → clamped to 0 (silent grain).
;   Most values are 0.3–2.0. The largest values (2.5–2.9) appear
;   near the end of the piece — the last few grains are the loudest,
;   a kind of final surge before silence.
;
; RAW PITCH (p5): values from 80 to ~28970.
;   Small values (80–500) → mapped to the lower octaves (C2–C4 range).
;   Large values (10000+) → mapped to the upper register (C5–C7).
;   The pentatonic snapping in instr 2 means only five pitch classes
;   (C D E G A) ever sound, regardless of the raw value.
;
; READING THE DENSE CLUSTERS:
;   Lines like:
;     i2  19.93055338 6  0.1  4710
;     i2  19.93055338 6  0.1  4630
;   …have the same timestamp (or differ by <1 ms). These are
;   simultaneous grains — multiple note onsets at the same moment
;   in the original recording, or unison doublings. They create
;   brief surges of density (micro-clusters) that read as a single
;   complex event to the ear.
;
; WHY SO MANY EVENTS?
;   This is score-driven granular synthesis. Rather than using
;   Csound's grain opcode (which generates grains algorithmically),
;   each grain is individually scheduled in the score with its own
;   measured timing and pitch. This approach gives exact control
;   over when each event happens — the composer could prune, shift,
;   or retime individual grains. The density here (~26 grains/second
;   on average across 60 s) puts it at the boundary between
;   "many separate notes" and "continuous texture" — which is
;   exactly the perceptual blur the piece exploits.

i2     0.00000000 6    1.2 7300
i2     0.18695637 6    1.3 8100
i2     0.45093515 6    1.3 5550
i2     0.45253123 6    1.5 4190
i2     0.94459793 6    1.5 7930
i2     0.94612969 6    1.3 4390
i2     1.04143315 6    1.2 6300
i2     1.19985701 6      1 4270
i2     1.24662992 6      1 5470
i2     1.29042046 6    0.9 3110
i2     1.29042133 6    0.6 1260
i2     1.29042196 6      0 2230
i2     1.29042611 6    0.3 3310
i2     1.29042630 6    1.3 4400
i2     1.29042686 6    0.1 3240
i2     1.29042753 6    0.2 2070
i2     1.34074258 6    0.4 1450
i2     1.37060252 6    1.1 6480
i2     1.41270543 6    1.1 3300
i2     1.45070371 6    1.1 4030
i2     1.45895733 6    1.2 5490
i2     1.51267376 6    0.8 3940
i2     1.56523569 6    0.6 4210
i2     1.96011542 6    1.3 8560
i2     2.13719214 6      1 3700
i2     2.40704714 6    0.9 2830
i2     2.49331977 6      2 6850
i2     2.50300722 6    2.3 8080
i2     2.50303727 6    1.6 8410
i2     2.57076700 6    0.8 2600
i2     2.59246387 6    1.7 8560
i2     4.24124225 6    1.6 3780
i2     4.49182704 6    1.3 6630
i2     4.70013760 6    0.7 3910
i2     4.76945767 6    0.9 3410
i2     4.88864114 6      1 4610
i2     4.88939053 6    0.8 2820
i2     4.93662241 6    1.4 3760
i2     5.39668363 6    1.2 3200
i2     7.42868355 6    1.7 8140
i2     7.76644725 6    1.3 3460
i2     7.88062798 6    1.3 3060
i2     7.98009903 6    1.2 1250
i2     9.41726171 6      1 3770
i2     9.57426941 6    0.9 3060
i2    13.41645288 6    0.2 2160
i2    13.60205497 6    0.4 2900
i2    13.65314019 6    0.7 7850
i2    13.65992531 6    1.1 5290
i2    13.89038952 6    1.1 9320
i2    13.89039511 6    1.5 9270
i2    13.89045259 6    1.1 10360
i2    14.01188826 6    1.2 8020
i2    14.05269325 6    0.6 7480
i2    14.09525985 6    1.7 13900
i2    14.13306539 6      2 7160
i2    14.22140344 6    1.5 5700
i2    14.22143021 6    0.8 6340
i2    14.54228014 6    0.6 3680
i2    14.60991047 6    1.4 4950
i2    14.60992104 6    0.9 4300
i2    14.60993408 6    1.2 5110
i2    14.60994898 6    1.6 5910
i2    14.76465169 6      1 2970
i2    15.01178459 6    0.3 4610
i2    15.03587315 6    0.5 5650
i2    15.04228325 6    0.9 5860
i2    15.28138112 6      1 3810
i2    15.31353339 6    1.1 4060
i2    15.56389935 6    1.8 20270
i2    15.65948914 6    0.6 3770
i2    15.65949104 6    0.5 3770
i2    15.65949208 6    0.6 3810
i2    15.84683494 6    1.3 4120
i2    15.88462891 6    0.6 5130
i2    16.19130592 6    1.9 14280
i2    16.34890823 6    1.9 18170
i2    16.34890987 6    2.3 19640
i2    16.34894584 6    1.8 23390
i2    16.34894955 6    1.8 22490
i2    16.34895727 6    2.3 20420
i2    16.45195585 6    0.7 3550
i2    16.47487395 6    1.6 20350
i2    16.47488529 6    1.5 22490
i2    16.47488645 6    1.4 19450
i2    16.47489183 6    1.2 19270
i2    16.47489242 6    2.2 19470
i2    16.47489460 6    2.2 20070
i2    16.47490060 6    2.3 22600
i2    16.47490837 6    1.6 22270
i2    16.47900528 6    1.6 17420
i2    16.47907547 6    2.1 20670
i2    16.47909854 6    1.6 18890
i2    16.49514339 6      1 9130
i2    16.77677217 6    1.5 7670
i2    16.94935817 6    0.3 3050
i2    17.02607774 6    1.2 3750
i2    17.04046424 6    1.4 6460
i2    17.16783054 6      1 3060
i2    17.19764142 6    0.6 2860
i2    17.33651068 6    0.5 1910
i2    17.43853916 6    0.9 5610
i2    17.68525608 6    0.1 1800
i2    17.68525668 6    0.6 2020
i2    17.68542364 6    0.4 1490
i2    17.68542410 6    0.8 1210
i2    17.75145828 6    0.9 1110
i2    17.78636047 6    1.2 4890
i2    17.78786445 6    0.9 2330
i2    17.78804262 6    1.2 6120
i2    17.87533902 6    0.3 5520
i2    17.97560480 6    1.7 14340
i2    18.01656313 6    1.2 2840
i2    18.07088604 6    1.2 11130
i2    18.07089006 6    1.5 15390
i2    18.07089462 6    2.1 15810
i2    18.07090413 6    1.5 13350
i2    18.07090656 6    1.6 14300
i2    18.07161816 6    1.9 7850
i2    18.07231563 6    1.5 7540
i2    18.07267780 6    1.4 7830
i2    18.11229074 6    0.8 4570
i2    18.23577965 6    1.2 5270
i2    18.36277168 6    0.6 2790
i2    18.51281318 6    0.9 4800
i2    18.62397486 6    1.3 12950
i2    18.70112208 6      1 3790
i2    18.70112379 6    0.4 2390
i2    18.79264404 6    1.1 3090
i2    19.02494337 6      1 12340
i2    19.05875978 6    0.8 3510
i2    19.06224978 6    0.6 4090
i2    19.07830926 6    1.3 17470
i2    19.11365205 6      1 4200
i2    19.11365345 6    0.6 4700
i2    19.15630761 6    0.7 3210
i2    19.15630846 6      1 3500
i2    19.37532996 6    0.7 2610
i2    19.37535229 6    0.5 3360
i2    19.37535708 6    1.1 2820
i2    19.41502970 6    0.4 2270
i2    19.41705168 6    0.6 5370
i2    19.45110570 6    0.8 6200
i2    19.45688936 6    0.5 3530
i2    19.47533905 6    0.9 10740
i2    19.48965742 6    0.9 3580
i2    19.51638254 6    0.3 4740
i2    19.52138000 6    1.3 15650
i2    19.57344558 6    0.1 3700
i2    19.58166521 6    1.7 4830
i2    19.58167064 6    0.1 3500
i2    19.58217935 6    0.4 4890
i2    19.58430330 6    0.9 3310
i2    19.61229998 6   -0.1 2780
i2    19.61256268 6    0.2 2520
i2    19.67837568 6    1.2 8000
i2    19.69898173 6    0.2 4150
i2    19.69940779 6    0.2 3650
i2    19.71279648 6    1.1 14040
i2    19.71285173 6    0.9 18600
i2    19.72281575 6    1.3 5840
i2    19.78841843 6    1.1 2420
i2    19.81749985 6    0.3 2510
i2    19.82337100 6    0.9 2730
i2    19.89093085 6    0.3 2610
i2    19.93049759 6    0.8 5280
i2    19.93054564 6   -0.5 5110
i2    19.93054879 6    0.2 4540
i2    19.93055338 6    0.1 4710
i2    19.93055338 6    0.1 4630
i2    19.93056755 6    0.7 5150
i2    19.93058369 6    0.4 4850
i2    19.93058789 6    0.6 5060
i2    19.93059058 6    0.2 5100
i2    19.93076007 6    0.4 4940
i2    19.93076527 6    0.2 5050
i2    19.93077030 6    0.1 5550
i2    19.93078030 6    1.1 5020
i2    19.93078253 6    0.4 5180
i2    19.93078254 6    0.4 4990
i2    19.93078364 6    0.6 5240
i2    19.93078675 6    0.3 5400
i2    19.93138666 6    0.8 5360
i2    19.93138790 6    0.6 5200
i2    19.93139126 6    1.1 7780
i2    19.93140029 6    0.8 7350
i2    19.93153646 6    0.7 4260
i2    19.93228681 6    0.2 5240
i2    19.93228936 6    0.2 5540
i2    19.93229061 6   -0.1 5280
i2    19.93272207 6    0.8 5240
i2    19.93272354 6    0.5 4970
i2    19.93272881 6    0.4 5130
i2    19.93274425 6    0.2 5100
i2    19.93274499 6    0.7 4930
i2    19.93275477 6    0.4 5060
i2    19.93276907 6    0.2 5100
i2    19.93827752 6    0.6 5570
i2    19.93827978 6    0.1 5490
i2    19.95792799 6      1 4940
i2    19.95792843 6    0.8 4490
i2    19.95792940 6    0.5 4980
i2    19.95793611 6    1.3 4320
i2    19.98727603 6    0.6 790
i2    20.05180725 6      1 18250
i2    20.05181121 6      1 17670
i2    20.05182927 6    1.6 17870
i2    20.05184139 6    1.5 18870
i2    20.05186357 6    1.2 21000
i2    20.05187334 6    1.5 20880
i2    20.07837662 6      1 5700
i2    20.07847981 6    0.6 4370
i2    20.07905235 6   -0.1 2830
i2    20.07905505 6   -0.6 630
i2    20.07907335 6    0.5 2140
i2    20.07925274 6    0.4 3980
i2    20.10508620 6    0.4 5150
i2    20.10509301 6    0.2 5920
i2    20.12497581 6    0.3 5500
i2    20.12497965 6   -0.1 5530
i2    20.14393092 6    0.3 3420
i2    20.15075484 6    0.3 2450
i2    20.22419620 6    0.4 1560
i2    20.26055007 6    0.2 2400
i2    20.29209372 6    0.8 4890
i2    20.48292738 6    1.6 16000
i2    20.48332346 6    0.3 2490
i2    20.70799228 6    0.8 2260
i2    20.70799287 6    0.7 3520
i2    20.70799547 6    0.2 1610
i2    20.83925524 6    0.8 4510
i2    20.90691105 6    0.9 4040
i2    20.95377432 6    0.5 3620
i2    21.25750699 6    0.9 3550
i2    21.44307177 6    1.2 4680
i2    21.45121724 6    0.6 2940
i2    21.46625840 6    0.5 4160
i2    21.47016467 6    0.2 3080
i2    21.53002625 6    1.5 3240
i2    21.65657507 6    0.7 2470
i2    21.98063277 6    0.5 4060
i2    22.00665293 6    0.6 2250
i2    22.00665423 6      2 4060
i2    22.31065039 6    0.5 12420
i2    22.31066870 6    0.7 13550
i2    22.31069353 6    0.3 14080
i2    22.31069356 6    0.3 11410
i2    22.33246824 6      1 20500
i2    22.37812419 6    0.6 3010
i2    22.45813468 6    0.2 2840
i2    22.51787513 6    0.7 3130
i2    22.53606860 6    0.7 5250
i2    22.54103949 6    0.6 3330
i2    22.59876950 6    0.1 1620
i2    22.59876971 6    1.6 4450
i2    22.59877062 6    0.8 2860
i2    22.62177831 6    1.3 14360
i2    22.62177927 6    1.4 12790
i2    22.62178206 6    0.7 12120
i2    22.62180875 6    1.6 14940
i2    22.62180978 6    1.5 17200
i2    22.62181091 6    1.5 17420
i2    22.63658656 6    0.8 14160
i2    22.71855994 6    0.6 2490
i2    22.72683773 6    0.4 2310
i2    22.73062408 6    0.3 3260
i2    22.73595081 6    0.2 1810
i2    22.75024156 6    0.7 3070
i2    22.75259764 6    1.2 3610
i2    22.75985400 6    1.4 7660
i2    22.76974697 6      1 6980
i2    22.77921703 6    0.5 2860
i2    22.78650121 6    0.4 5730
i2    22.78668357 6    1.2 4240
i2    22.79407051 6    0.5 2690
i2    22.79562105 6    0.4 3220
i2    22.81269012 6    0.3 1980
i2    22.84145065 6    0.7 3190
i2    22.85765665 6   -0.1 1640
i2    22.85765719 6   -0.4 2080
i2    22.87795169 6    0.3 4570
i2    22.88651853 6    1.1 3170
i2    22.89131674 6    0.7 5040
i2    22.90390594 6      1 5190
i2    22.90523353 6    0.5 3400
i2    22.90565760 6    0.3 4420
i2    22.91241147 6    0.1 2990
i2    22.94900233 6   -0.2 1210
i2    23.00055696 6    0.5 2500
i2    23.00172452 6    0.7 3970
i2    23.02483683 6    0.7 2630
i2    23.02483861 6    0.4 2530
i2    23.02485674 6      1 2630
i2    23.05148061 6    0.7 2530
i2    23.05759688 6    0.5 3390
i2    23.06489966 6    1.6 1400
i2    23.08591481 6    0.3 2130
i2    23.08745161 6    0.3 2380
i2    23.10191207 6    0.3 80
i2    23.15325322 6    0.3 3180
i2    23.16860071 6    0.3 6070
i2    23.16860178 6   -0.1 5840
i2    23.18264383 6    0.4 2360
i2    23.22916954 6    0.7 3530
i2    23.25218803 6    0.4 4950
i2    23.25221761 6    0.3 5440
i2    23.27593880 6   -0.1 2070
i2    23.27593961 6      0 2230
i2    23.27633512 6    0.4 1470
i2    23.34562058 6    0.2 2840
i2    23.35675408 6   -0.1 1100
i2    23.35675625 6    0.3 2040
i2    23.35675757 6      0 1470
i2    23.35695344 6    0.4 2400
i2    23.40391497 6    1.1 2330
i2    23.41040744 6    1.3 2510
i2    23.41052029 6    0.9 4950
i2    23.41702947 6    0.3 2020
i2    23.51278675 6    0.7 3790
i2    23.59337223 6    1.2 3730
i2    23.69884119 6    0.6 7650
i2    23.90528536 6    0.8 3020
i2    23.98068950 6    0.5 4380
i2    23.99210253 6    0.9 4710
i2    24.06509234 6    0.6 2870
i2    24.09072240 6    1.2 2780
i2    24.09072314 6      1 4440
i2    24.09072432 6    1.4 1730
i2    24.09073982 6    0.8 3040
i2    24.14321738 6    0.2 1850
i2    24.27447040 6    0.2 2300
i2    24.27447176 6      0 2440
i2    24.31598391 6    0.2 5630
i2    24.31598459 6      0 6110
i2    24.37903668 6      1 7100
i2    24.54867377 6    1.1 8040
i2    24.94218526 6      2 3300
i2    25.00040290 6    0.2 2260
i2    25.24525719 6    0.3 6920
i2    25.46209395 6      1 3330
i2    25.48729340 6    0.1 2930
i2    25.48729443 6    0.8 3560
i2    25.48729736 6   -0.1 1870
i2    25.48729781 6    0.2 2860
i2    25.48735264 6    0.9 3300
i2    25.49577634 6   -0.1 4730
i2    25.49577733 6   -0.1 5370
i2    25.49577987 6    0.1 5170
i2    25.49583044 6   -0.1 3780
i2    25.56154342 6      1 1840
i2    25.64250231 6    0.7 2850
i2    25.73721173 6   -0.4 2910
i2    25.74186015 6   -0.2 2190
i2    25.74186837 6    0.2 2150
i2    25.75411901 6    1.1 5640
i2    25.76703332 6    1.2 13810
i2    25.85238832 6    0.4 1140
i2    25.89334967 6    1.7 24290
i2    25.89511722 6      0 2680
i2    25.89781708 6    0.6 4880
i2    25.89786457 6   -0.2 5210
i2    25.89839651 6    0.5 4840
i2    25.89840345 6    0.6 5020
i2    25.89841339 6    0.3 5500
i2    25.89847910 6    0.6 4840
i2    25.89848016 6    0.8 4270
i2    25.89850265 6    1.2 5290
i2    25.89850841 6    0.7 5090
i2    25.89855028 6      1 5530
i2    25.89868179 6    0.7 4290
i2    25.89869531 6      0 3540
i2    25.89886659 6    0.4 5180
i2    25.89889875 6    0.3 5010
i2    25.89893378 6   -0.1 3090
i2    25.89923257 6    0.2 4930
i2    25.89934294 6   -0.2 5130
i2    25.89938706 6   -0.1 3990
i2    25.89947158 6    0.4 5620
i2    25.89956044 6    0.3 4200
i2    25.90145607 6   -0.1 4780
i2    25.90145702 6      0 4480
i2    25.90248665 6    0.1 5290
i2    25.90296774 6    0.2 2930
i2    25.90296834 6      0 1900
i2    25.90296973 6      0 1960
i2    25.90297868 6   -0.2 1430
i2    25.91626561 6    0.1 3070
i2    25.91966830 6    0.8 6280
i2    25.91994735 6    0.5 6580
i2    25.92048713 6    0.1 6380
i2    25.95477602 6      0 2390
i2    25.95477749 6   -0.2 1850
i2    25.97214040 6    0.6 4160
i2    25.97216466 6    0.2 4060
i2    25.97703581 6      1 5990
i2    26.09341167 6    0.3 5650
i2    26.10579938 6    0.2 3870
i2    26.11493786 6    0.2 2640
i2    26.13596109 6      0 2890
i2    26.17183186 6    0.4 4230
i2    26.17184873 6      0 3890
i2    26.19408501 6    0.5 3300
i2    26.20683809 6    1.4 9570
i2    26.29511300 6      0 2860
i2    26.31535499 6    1.7 28970
i2    26.39606269 6    1.2 7670
i2    26.39608011 6    0.3 5930
i2    26.39624457 6    1.1 7520
i2    26.39630374 6    0.5 5380
i2    26.42930065 6   -0.3 5330
i2    26.42930135 6    0.4 5400
i2    26.42930401 6    0.8 5430
i2    26.48420119 6    1.3 14900
i2    26.54213571 6    0.7 2080
i2    26.74208577 6    1.1 16420
i2    26.94609372 6    1.3 6030
i2    26.98132378 6    0.8 2660
i2    27.14335225 6   -0.1 1510
i2    27.14335433 6    0.1 2840
i2    27.14336176 6    1.2 3190
i2    27.14336264 6    1.9 3280
i2    27.14336402 6    0.5 3240
i2    27.14336479 6    0.4 2370
i2    27.14336520 6    0.8 2970
i2    27.14336693 6    0.3 2710
i2    27.14336767 6    0.9 3220
i2    27.14337088 6    0.3 1950
i2    27.14337989 6    0.7 2830
i2    27.14338137 6    0.3 2010
i2    27.36914649 6    1.6 21740
i2    27.38112008 6    0.2 3120
i2    27.38727977 6    0.1 2770
i2    27.38729266 6   -0.2 4240
i2    27.38729862 6    0.3 4290
i2    27.38730553 6    0.3 3130
i2    27.44273254 6      0 2170
i2    27.45398704 6   -0.1 2150
i2    27.45398758 6    0.6 3330
i2    27.50234051 6    1.8 19860
i2    27.54688858 6    0.3 4350
i2    27.54830291 6    0.6 5310
i2    27.54911529 6    0.5 5090
i2    27.56220657 6    1.1 5880
i2    27.56329267 6      2 6710
i2    27.56422609 6    1.3 4180
i2    27.57281221 6    1.5 8270
i2    27.57626075 6      1 5750
i2    27.65031127 6      1 14890
i2    27.71575965 6      0 3640
i2    28.27930106 6    0.4 1890
i2    28.49585059 6    1.1 4460
i2    28.52771839 6    0.8 3130
i2    28.64394621 6    0.9 5640
i2    28.74437279 6    0.5 5520
i2    28.82587003 6    0.4 4580
i2    28.83873298 6    1.5 15960
i2    28.86662278 6   -0.2 1500
i2    28.86663622 6   -0.3 470
i2    28.86663900 6    0.2 1480
i2    28.86679096 6   -0.2 1700
i2    28.86679377 6   -0.2 1210
i2    29.01792689 6    1.6 19930
i2    29.15189067 6    0.1 3730
i2    29.16426547 6   -0.6 1760
i2    29.16426654 6    0.3 2200
i2    29.19863987 6    0.4 9700
i2    29.19864266 6   -0.2 14720
i2    29.19864618 6    0.5 11610
i2    29.19865504 6      1 12910
i2    29.19866155 6    0.8 12700
i2    29.31007010 6    0.5 4300
i2    29.55831848 6      1 4990
i2    29.65179067 6      1 12260
i2    29.65179292 6    0.8 10390
i2    30.01690861 6    1.2 4880
i2    30.92850789 6    1.2 3780
i2    30.94214555 6      1 2570
i2    30.98046494 6    0.7 4240
i2    31.00042753 6    0.3 2730
i2    31.01935901 6    0.8 3330
i2    31.01936114 6    0.4 2230
i2    31.01937090 6    0.2 1760
i2    31.01937723 6    0.5 1020
i2    31.14760656 6    0.4 4680
i2    31.14783199 6    0.7 3980
i2    31.17265740 6      1 7390
i2    31.17324881 6      1 7680
i2    31.17497843 6    0.8 5950
i2    31.21344739 6    0.2 6290
i2    31.21471053 6    0.3 3510
i2    31.22200562 6    1.4 7270
i2    31.22594332 6    0.3 5230
i2    31.22594408 6    0.7 2090
i2    31.22594544 6    0.2 1350
i2    31.22888059 6    0.8 5650
i2    31.28285089 6    1.2 4180
i2    31.28287232 6    0.4 3560
i2    31.36618125 6    0.5 3990
i2    31.36618285 6      0 3620
i2    31.36832519 6    0.3 1810
i2    31.36954967 6    0.4 2990
i2    31.43157744 6      1 5090
i2    31.44345147 6    0.3 5270
i2    31.46927089 6    0.6 3570
i2    31.47541895 6    0.4 3270
i2    31.47887683 6    0.7 6940
i2    31.48340281 6      1 5480
i2    31.50480336 6    0.4 3350
i2    31.56027123 6    0.3 860
i2    31.56041072 6    0.8 2310
i2    31.58173377 6    0.1 1010
i2    31.59545967 6    0.2 1570
i2    31.59545997 6   -0.1 2710
i2    31.59546497 6    0.3 3750
i2    31.59546559 6    0.4 2160
i2    31.68581983 6    0.4 1730
i2    31.82374796 6    0.6 2970
i2    31.86225313 6    0.1 1720
i2    31.93279848 6    1.4 5350
i2    31.93280564 6    0.4 5530
i2    31.93300056 6    0.5 4420
i2    31.93800986 6   -0.3 1300
i2    31.95902666 6    0.1 6530
i2    31.95920679 6    0.3 5910
i2    31.95920727 6    0.3 3890
i2    31.95927230 6   -0.2 1810
i2    31.95927266 6   -0.2 2020
i2    31.95932736 6   -0.2 3240
i2    31.95932786 6   -0.2 2400
i2    31.96671522 6    0.1 4020
i2    32.05398681 6    0.8 15280
i2    32.06272162 6   -0.5 3790
i2    32.07650242 6    0.4 240
i2    32.08328554 6   -0.2 610
i2    32.16189442 6    0.5 680
i2    32.22482470 6      0 1140
i2    32.26371557 6    1.5 14790
i2    32.27192735 6    0.1 1580
i2    32.27193776 6    0.2 1740
i2    32.31557462 6    1.4 2760
i2    32.35883497 6    0.1 3360
i2    32.36395717 6    0.3 2290
i2    32.36395777 6    1.1 3490
i2    32.36414853 6   -0.1 1400
i2    32.36419897 6    0.7 2740
i2    32.36420076 6    0.1 690
i2    32.51904957 6    0.5 2190
i2    32.54106735 6    0.2 2520
i2    32.71003379 6    0.8 5780
i2    32.71236807 6    1.1 7850
i2    32.71378921 6    1.3 6350
i2    32.72733086 6    1.2 7680
i2    32.73921011 6    0.9 7720
i2    32.74554529 6    0.9 7490
i2    32.75258589 6    1.2 6700
i2    32.75557769 6    0.6 6760
i2    32.75557879 6    0.3 8190
i2    32.75630092 6    1.2 3620
i2    32.75837715 6    1.1 6650
i2    32.77404742 6    0.7 5060
i2    32.83220628 6    0.5 2040
i2    33.13598872 6    1.3 2780
i2    33.47496830 6      0 6170
i2    33.47496947 6    0.8 5620
i2    33.48688146 6    1.5 16900
i2    33.50353155 6    0.5 3530
i2    33.70565319 6    0.7 3650
i2    33.75386085 6    0.3 14110
i2    33.75386322 6    1.3 16010
i2    33.87575562 6      1 13220
i2    33.87575706 6    1.3 15930
i2    33.99992390 6    0.2 2430
i2    34.28573802 6   -0.2 2220
i2    34.52510814 6    0.7 2600
i2    34.65146829 6    0.2 1690
i2    34.70152732 6    0.4 6610
i2    34.82442902 6    0.1 2990
i2    34.82443004 6    0.2 560
i2    34.85233003 6    0.2 2320
i2    34.92512712 6      0 2630
i2    35.02982665 6    0.3 1750
i2    35.05773935 6    0.1 1730
i2    35.12965798 6    0.6 3800
i2    35.16888903 6    0.2 2820
i2    35.28778062 6    0.1 3280
i2    35.28778119 6    0.7 2550
i2    35.32666247 6    0.9 3390
i2    35.59809133 6    0.1 3650
i2    35.64724364 6    0.4 5380
i2    35.65021638 6    0.9 3590
i2    35.74490681 6    0.8 4720
i2    35.74805957 6    0.8 5370
i2    35.74841941 6    0.8 6790
i2    35.83219839 6    0.7 3850
i2    35.87897278 6      0 2850
i2    35.96428893 6    1.1 5690
i2    35.96868059 6      1 5300
i2    36.17134195 6    0.6 3320
i2    36.21668562 6    0.8 8190
i2    36.24434544 6    0.8 6380
i2    36.26310046 6    1.2 7990
i2    36.26608739 6    0.8 7370
i2    36.27888588 6    1.5 8270
i2    36.27921551 6    1.2 8470
i2    36.27924509 6      1 8440
i2    36.27934352 6      2 9190
i2    36.28183757 6    1.1 7780
i2    36.28537569 6    1.5 6380
i2    36.28570176 6    1.1 7470
i2    36.29730924 6    2.5 8060
i2    36.29734660 6    0.7 7310
i2    36.29755288 6    0.6 6500
i2    36.32217436 6    0.8 5740
i2    36.32222376 6    0.9 7160
i2    36.33288861 6    1.5 6030
i2    36.35352177 6    0.6 5940
i2    36.50617815 6    0.4 5810
i2    36.60767306 6    0.3 3390
i2    36.62040940 6    0.5 3850
i2    37.08040341 6    0.9 2780
i2    37.08040400 6    0.4 1740
i2    37.55245367 6      0 3390
i2    37.69481977 6    0.2 3570
i2    37.73613862 6    0.1 3210
i2    37.96175850 6    0.4 3910
i2    38.22428149 6    0.4 4500
i2    38.22428336 6      0 5070
i2    38.58859649 6      0 3350
i2    38.60587099 6    0.6 2940
i2    38.60587156 6    1.2 4630
i2    38.83909518 6    1.5 6830
i2    38.89101214 6    1.7 19580
i2    38.89101707 6      2 20650
i2    38.89114706 6    2.1 18210
i2    38.89131699 6    2.6 17910
i2    38.89132334 6    2.1 19800
i2    38.89133335 6    1.9 18320
i2    39.12030144 6    1.5 16270
i2    39.13145191 6    0.8 3720
i2    39.23719477 6    0.3 3020
i2    39.23797135 6    0.7 12980
i2    39.25058299 6    1.6 23670
i2    39.32181310 6    0.3 4000
i2    39.43175550 6    0.4 3980
i2    39.50431278 6    1.6 22160
i2    39.50756390 6    2.2 21050
i2    39.58409427 6    2.2 4160
i2    39.58410707 6    0.8 2980
i2    39.58410755 6      1 4100
i2    39.58411398 6    0.3 3950
i2    39.60498325 6    0.4 1810
i2    39.62064920 6    0.4 3880
i2    39.62094182 6      0 2680
i2    39.63695157 6    0.1 2610
i2    39.63695250 6    0.3 4490
i2    39.63709733 6    0.1 3430
i2    39.63713164 6    0.8 7000
i2    39.63716164 6    0.6 7090
i2    39.64875213 6    0.5 5650
i2    39.68973074 6   -0.2 1330
i2    39.71836234 6    0.2 2950
i2    39.83586461 6    0.1 2630
i2    39.83587935 6    0.3 2860
i2    39.83686744 6    0.6 2980
i2    39.83699523 6   -0.1 3220
i2    39.83708445 6    1.2 7070
i2    39.83832428 6    0.3 3860
i2    39.85252760 6    0.1 3310
i2    39.85253945 6    0.2 3370
i2    39.85254091 6   -0.1 3440
i2    39.85269111 6   -0.1 3090
i2    39.87355181 6    0.3 3440
i2    39.95468894 6    1.1 14770
i2    39.95469325 6      1 7570
i2    40.04616959 6    0.9 8280
i2    40.08729005 6    0.5 3790
i2    40.19352600 6    1.3 16790
i2    40.52670656 6    0.7 3840
i2    40.75087210 6   -0.3 2000
i2    40.76253985 6    0.5 15650
i2    40.93616489 6    0.1 3960
i2    40.93616558 6    0.3 4280
i2    40.93616675 6      0 3830
i2    40.93617024 6   -0.3 4400
i2    40.98198823 6    1.6 20640
i2    41.05614571 6    0.8 23100
i2    41.15207215 6   -0.2 1090
i2    41.29279374 6    1.7 20750
i2    41.40187632 6   -0.1 2920
i2    41.40600411 6    0.6 13560
i2    41.46169938 6    0.9 2930
i2    41.52773704 6    0.2 5160
i2    41.55232588 6   -0.5 1270
i2    41.57061430 6    1.1 6000
i2    41.57180616 6    0.7 5820
i2    41.57544299 6    0.5 5110
i2    41.58192041 6    0.5 5550
i2    41.58612612 6    0.6 5350
i2    41.58709617 6    0.4 5980
i2    41.58775314 6    0.3 5160
i2    41.58861338 6   -0.1 4480
i2    41.58902671 6    1.4 6320
i2    41.59219482 6    0.4 5270
i2    41.59636905 6    1.1 7250
i2    41.59700053 6    0.1 4380
i2    41.68076762 6    0.4 4740
i2    42.18041421 6    0.2 2320
i2    42.19674531 6    0.4 5510
i2    42.19674739 6   -0.5 5620
i2    42.40638601 6    0.6 4010
i2    42.42718815 6    0.2 3110
i2    42.45368244 6    0.7 14090
i2    42.49541496 6   0.04 19630
i2    42.49545544 6   0.42 16900
i2    42.49546316 6   0.79 20320
i2    42.81431395 6   0.63 12680
i2    42.81431832 6   0.69 15080
i2    42.81433015 6   0.55 12550
i2    42.81434304 6   0.61 12360
i2    42.86054566 6   0.85 4420
i2    43.38805112 6  -0.03 3670
i2    43.53558295 6   0.63 16210
i2    43.53558721 6   1.18 13760
i2    43.53559118 6   0.74 12500
i2    43.53559455 6      1 8260
i2    43.53559742 6   0.75 13020
i2    43.53560005 6   1.32 13390
i2    43.53560196 6   0.57 11380
i2    43.53560556 6   0.72 14480
i2    43.67258738 6   0.86 19250
i2    43.85800312 6   0.76 6650
i2    43.95750578 6   0.04 1270
i2    43.95750592 6    0.1 2900
i2    44.01771061 6    0.1 2170
i2    44.01771322 6  -0.42 1090
i2    44.19817472 6    0.3 7230
i2    44.25913979 6   0.33 13620
i2    44.31328947 6  -0.16 3430
i2    44.35272284 6  -0.21 2940
i2    44.35272478 6   0.41 2600
i2    44.35273311 6  -0.13 2400
i2    44.58255586 6  -0.25 5010
i2    45.18585391 6   0.39 4050
i2    45.21171266 6   0.06 4940
i2    45.23469738 6   1.24 6210
i2    45.24249527 6   0.62 5370
i2    45.25950847 6  -0.59 4470
i2    45.25976653 6  -0.13 5260
i2    45.26543276 6   0.15 5130
i2    45.27404103 6  -0.03 5370
i2    45.27425825 6    0.5 5320
i2    45.27700539 6   0.59 5590
i2    45.27701856 6  -0.55 3490
i2    45.27984425 6   -0.1 10190
i2    45.27986178 6   0.69 17140
i2    45.28120876 6   0.34 5370
i2    45.28317487 6   0.37 5410
i2    45.29134837 6   1.02 5530
i2    45.30407418 6   0.21 15810
i2    45.32313441 6   0.95 3230
i2    45.38382015 6  -0.42 21870
i2    45.51175529 6   0.63 13310
i2    45.51178229 6   0.58 15000
i2    45.51187888 6  -0.03 16290
i2    45.51191369 6  -0.22 9890
i2    45.51191503 6  -0.18 11180
i2    45.51197303 6  -0.06 11270
i2    45.51197608 6   0.19 10690
i2    45.51198173 6   0.05 10890
i2    45.51198461 6  -0.21 15170
i2    45.51207050 6   0.22 15910
i2    45.53883561 6   -0.3 4050
i2    45.83533998 6   0.34 3010
i2    45.83534047 6   0.67 3380
i2    45.84284605 6   0.12 13300
i2    45.84284923 6  -0.16 9590
i2    45.84285078 6   0.18 14150
i2    45.84286536 6   0.49 21870
i2    45.84286861 6   0.51 14600
i2    45.84287151 6    0.3 14250
i2    45.85749496 6    0.7 4200
i2    45.95803954 6      1 15430
i2    46.09058522 6  -0.04 3130
i2    46.10061738 6   0.19 13090
i2    46.10062140 6   0.36 10450
i2    46.10065461 6   1.34 14640
i2    46.12496604 6   0.24 13730
i2    46.12496883 6   0.12 13480
i2    46.12503504 6   0.25 13530
i2    46.41223832 6   0.88 23500
i2    46.41225189 6   0.11 20340
i2    46.41226306 6   0.19 23420
i2    46.51597536 6  -0.08 3800
i2    46.57186109 6  -0.42 17550
i2    46.59277909 6  -0.87 2820
i2    46.59278787 6  -0.54 2810
i2    46.62699393 6  -0.36 3560
i2    46.63013167 6   0.05 4160
i2    46.71119221 6   -0.4 9090
i2    46.75985681 6  -0.25 1620
i2    46.76418435 6  -0.37 3180
i2    46.76419246 6  -0.15 3400
i2    46.76419312 6   0.49 3530
i2    46.76419901 6  -0.13 3020
i2    46.76420186 6  -0.77 2600
i2    46.76420219 6  -0.15 3100
i2    46.76420279 6  -0.06 3120
i2    46.76420944 6  -0.48 4030
i2    46.76420998 6  -0.48 3770
i2    46.76421225 6  -0.26 3570
i2    46.76421283 6  -0.16 2780
i2    46.76422146 6  -0.52 3200
i2    46.76422255 6  -0.67 2960
i2    46.76424337 6  -0.08 2700
i2    46.76424844 6  -0.54 2970
i2    46.76424939 6   -0.4 2660
i2    46.95978038 6  -0.38 4360
i2    46.96936943 6   0.16 4330
i2    46.96961967 6   -0.1 3870
i2    47.06114272 6   0.36 4500
i2    47.07389152 6  -0.41 3340
i2    47.11886616 6  -0.37 16810
i2    47.11886680 6   0.14 13400
i2    47.15910844 6  -0.04 4510
i2    47.23384504 6  -0.31 3310
i2    47.23522336 6   0.21 3570
i2    47.24335403 6   0.29 5950
i2    47.24402452 6   0.19 3560
i2    47.25716310 6   -0.2 6230
i2    47.27033097 6    0.7 6020
i2    47.27486432 6   0.89 6360
i2    47.27689870 6   0.34 5590
i2    47.27882238 6   0.11 4700
i2    47.28072490 6   1.88 7510
i2    47.28149536 6   0.73 4170
i2    47.28153606 6   0.68 1810
i2    47.28173003 6    2.3 8090
i2    47.28235186 6   0.14 4590
i2    47.28306083 6   0.35 5040
i2    47.28333775 6   0.05 3530
i2    47.28398974 6   0.37 5580
i2    47.28460852 6   -0.2 4920
i2    47.28464596 6   0.86 6400
i2    47.28471883 6  -0.64 4600
i2    47.28670475 6   0.91 5530
i2    47.29174803 6   1.65 8250
i2    47.29367057 6   2.79 7980
i2    47.33605297 6   0.61 7370
i2    47.33608642 6  -0.25 6980
i2    47.33608689 6  -0.41 7360
i2    47.33614798 6  -0.56 7090
i2    47.33618489 6  -0.48 7320
i2    47.33641604 6   0.98 7290
i2    47.33645242 6  -0.69 7700
i2    47.33679951 6   0.87 8290
i2    47.33699047 6  -0.17 7720
i2    47.33700351 6  -0.29 7820
i2    47.33724591 6   0.41 7860
i2    47.33742892 6   -0.1 7520
i2    47.33789796 6  -0.31 7180
i2    47.33805134 6   0.44 7430
i2    47.33806458 6  -0.53 7080
i2    47.33810537 6   -0.6 7940
i2    47.33811526 6  -0.53 7460
i2    47.33869164 6  -0.04 6620
i2    47.42418861 6   0.73 17700
i2    47.42419534 6   0.72 17870
i2    47.54679859 6   0.72 16860
i2    47.57440409 6   0.45 12800
i2    47.59758104 6   0.12 2880
i2    47.59758200 6   0.38 3210
i2    47.60306065 6   0.64 3080
i2    47.61595202 6   0.54 16470
i2    47.61749381 6   0.77 2840
i2    47.77023118 6  -0.01 5710
i2    47.81279755 6  -0.31 2400
i2    47.97156795 6    1.2 3150
i2    47.98414115 6   0.38 4510
i2    48.01727808 6   0.46 9480
i2    48.28259114 6  -0.25 2740
i2    48.28260807 6   0.04 2950
i2    48.28262677 6  -0.48 3160
i2    48.28264963 6  -0.34 3000
i2    48.35119439 6   0.29 3320
i2    48.38853090 6   0.81 3080
i2    48.42982454 6  -0.49 2640
i2    48.45466476 6   0.17 3930
i2    48.45467549 6  -0.39 3120
i2    48.45469112 6  -0.16 4510
i2    48.45469258 6  -0.25 3700
i2    48.45478762 6  -0.33 1910
i2    48.48115469 6   0.54 5030
i2    48.49431221 6   0.71 2830
i2    48.49432405 6   0.67 3650
i2    48.50113488 6  -0.06 3540
i2    48.53297933 6   0.16 11540
i2    48.53301617 6   0.42 15120
i2    48.54745331 6   0.47 3940
i2    48.54747513 6   -0.5 3460
i2    48.54748881 6   0.63 3900
i2    48.54749504 6  -0.32 1760
i2    48.54762205 6  -0.32 4020
i2    48.54762710 6  -0.31 3710
i2    48.54762904 6  -0.34 2360
i2    48.54768744 6   0.09 3850
i2    48.54772465 6   0.11 3930
i2    48.54776753 6  -0.07 3720
i2    48.54777046 6    0.1 2960
i2    48.54777995 6  -0.26 3540
i2    48.54778102 6  -0.56 4100
i2    48.54779276 6   0.69 3940
i2    48.54780327 6  -0.34 3500
i2    48.54780599 6   0.54 3710
i2    48.54780941 6   0.41 3620
i2    48.54781514 6   -0.1 3740
i2    48.54781570 6  -0.31 3910
i2    48.54783669 6   1.34 4450
i2    48.54784206 6   0.75 3880
i2    48.54789764 6    0.8 4140
i2    48.54791460 6  -0.41 4210
i2    48.54791700 6  -0.38 3350
i2    48.54796814 6   0.06 3210
i2    48.54819158 6  -0.38 3660
i2    48.54893981 6  -0.21 4390
i2    48.54936673 6  -0.53 3870
i2    48.54996480 6  -0.49 4270
i2    48.55014474 6  -0.57 3830
i2    48.55018809 6  -0.48 4030
i2    48.55035392 6  -0.12 3450
i2    48.55040724 6  -0.08 3800
i2    48.55130753 6  -0.41 4040
i2    48.55130788 6   0.01 3400
i2    48.58096222 6  -0.54 4160
i2    48.58107098 6  -0.49 4280
i2    48.58217856 6   0.06 4170
i2    48.58896796 6   0.15 2520
i2    48.59358896 6   0.41 2590
i2    48.59888491 6   0.84 4030
i2    48.65594443 6   0.36 3240
i2    48.69357122 6   0.06 5340
i2    48.82415782 6   0.47 3950
i2    48.82441002 6   0.68 3310
i2    48.82503676 6   0.13 3680
i2    48.85868024 6  -0.26 1500
i2    48.86996491 6  -0.31 15690
i2    48.87903936 6  -0.39 5950
i2    48.95638069 6   0.08 3120
i2    48.95638981 6   0.33 2730
i2    48.95639045 6  -0.25 2730
i2    48.95642727 6  -0.45 1950
i2    48.95643558 6  -0.24 3020
i2    48.95643845 6   -0.6 2260
i2    48.95644310 6  -0.68 3760
i2    48.95644909 6  -0.55 2050
i2    48.96996565 6  -0.47 3550
i2    49.00507804 6  -0.59 4380
i2    49.00507979 6  -0.54 3720
i2    49.00518289 6  -0.36 4530
i2    49.00523751 6  -0.17 4210
i2    49.00526636 6  -0.39 4500
i2    49.00529647 6  -0.46 2490
i2    49.00575639 6  -0.54 4110
i2    49.04323175 6   0.13 7340
i2    49.05901901 6  -0.08 6110
i2    49.09813217 6  -0.54 3160
i2    49.13237144 6   0.17 2060
i2    49.16053458 6  -0.57 1270
i2    49.16053543 6  -0.47 1530
i2    49.21824024 6  -0.04 22320
i2    49.22643613 6  -0.55 3480
i2    49.23154408 6   -0.6 2680
i2    49.25333709 6   0.07 4700
i2    49.27545544 6   0.04 3340
i2    49.28376337 6  -0.66 2560
i2    49.28728586 6   -0.4 1230
i2    49.28728893 6  -0.49 1960
i2    49.30395201 6  -0.05 4220
i2    49.32240280 6   0.26 3640
i2    49.32778263 6  -0.23 4180
i2    49.34192737 6   0.08 3020
i2    49.35110583 6  -0.68 2600
i2    49.35398828 6   -0.8 1730
i2    49.36030463 6   0.07 2480
i2    49.37232200 6   0.54 9750
i2    49.37392034 6  -0.47 2030
i2    49.37392843 6  -0.13 2930
i2    49.37397103 6  -0.71 2690
i2    49.37922092 6   0.31 4140
i2    49.39379290 6  -0.23 2820
i2    49.39379334 6   0.25 1770
i2    49.39389483 6   0.35 11200
i2    49.40579369 6  -0.43 5110
i2    49.44206510 6  -0.04 3580
i2    49.49502178 6  -0.18 4640
i2    49.50535337 6  -0.29 10100
i2    49.58478158 6   0.24 5190
i2    49.58784778 6  -0.03 5390
i2    49.59148702 6  -0.43 3480
i2    49.59369470 6  -0.15 4340
i2    49.59372221 6  -0.38 3820
i2    49.59372254 6  -0.25 3500
i2    49.59372365 6  -0.85 3990
i2    49.60529722 6   0.35 6100
i2    49.60939301 6   0.54 6190
i2    49.61307205 6   0.76 7150
i2    49.61510178 6   0.49 7770
i2    49.61546972 6   0.16 7390
i2    49.62001752 6   0.12 5140
i2    49.62251203 6  -0.72 4160
i2    49.62293129 6   0.59 5370
i2    49.63011086 6  -0.39 5490
i2    49.64730422 6  -0.48 2970
i2    49.64839460 6   0.28 3300
i2    49.64839520 6   0.39 3190
i2    49.66652798 6   0.93 8470
i2    49.66666256 6   0.32 10100
i2    49.66710702 6  -0.42 3690
i2    49.67134299 6   1.45 9110
i2    49.67162654 6   0.04 1020
i2    49.72687982 6  -0.14 3810
i2    49.74889014 6   0.03 5460
i2    49.75934481 6  -0.08 4750
i2    49.77194644 6    0.1 3100
i2    49.77196949 6   0.66 2740
i2    49.77197028 6   0.75 3220
i2    49.77197550 6   0.73 3010
i2    49.77199921 6   1.38 2790
i2    49.77202316 6   0.17 3230
i2    49.77202398 6  -0.21 1460
i2    49.77202438 6  -0.02 3420
i2    49.77202717 6  -0.27 2340
i2    49.77202834 6   0.33 3160
i2    49.77203261 6   0.11 2430
i2    49.77207913 6   0.56 2840
i2    49.77209720 6   0.26 2180
i2    49.77209720 6   0.44 2300
i2    49.77211184 6   0.07 2260
i2    49.77225961 6   0.42 3400
i2    49.77226130 6   0.36 3260
i2    49.77226430 6   0.06 2160
i2    49.77227063 6   0.73 3190
i2    49.77229473 6   1.47 3130
i2    49.77229685 6   0.93 2490
i2    49.77230049 6   0.82 2890
i2    49.77231539 6   0.79 3080
i2    49.77232550 6  -0.16 1950
i2    49.77244745 6    0.2 2290
i2    49.77250985 6  -0.25 2200
i2    49.77258914 6  -0.02 2690
i2    49.77268699 6  -0.19 1900
i2    49.77274490 6   0.05 2290
i2    49.77277303 6   0.49 2960
i2    49.77291520 6  -0.15 2540
i2    49.77291627 6  -0.06 2260
i2    49.77291682 6   0.85 2270
i2    49.77292401 6   0.42 2850
i2    49.77731609 6   0.34 2810
i2    49.80049231 6   0.13 4720
i2    49.83251027 6  -0.19 3480
i2    49.84942080 6   0.34 3240
i2    49.87000512 6   0.26 2120
i2    49.87020261 6  -0.18 2550
i2    49.88219966 6   -0.2 2340
i2    49.90473233 6   -0.5 5710
i2    49.90473340 6  -0.33 5920
i2    49.90473634 6  -0.25 5740
i2    49.90474274 6  -0.41 6050
i2    49.90475240 6   0.21 5380
i2    49.93087128 6   0.45 3690
i2    49.95311934 6  -0.34 310
i2    49.95938706 6   0.16 2780
i2    49.96206015 6  -0.29 3640
i2    49.97876828 6   0.05 4190
i2    50.05662159 6    0.4 3270
i2    50.11022494 6   0.27 2370
i2    50.13251590 6   0.11 1330
i2    50.13361558 6    0.5 3090
i2    50.13376229 6   1.16 5340
i2    50.13443250 6   0.08 2390
i2    50.19429810 6  -0.07 3000
i2    50.19432304 6  -0.05 3100
i2    50.19482187 6   0.72 13410
i2    50.19503180 6  -0.12 2870
i2    50.19544292 6   0.11 5370
i2    50.20493598 6  -0.21 2980
i2    50.20796174 6  -0.14 5630
i2    50.20840699 6  -0.04 5160
i2    50.30021648 6  -0.38 3740
i2    50.30113626 6   0.24 4400
i2    50.32714220 6  -0.55 4100
i2    50.32714361 6  -0.59 4690
i2    50.33398221 6  -0.04 3060
i2    50.33566205 6  -0.01 2310
i2    50.33566228 6   0.09 2240
i2    50.33566711 6  -0.07 2340
i2    50.33566790 6    0.4 2690
i2    50.33567344 6   0.63 2460
i2    50.33567378 6   0.99 2760
i2    50.33567493 6   1.49 2680
i2    50.33567790 6   0.27 1990
i2    50.33568070 6   0.09 2230
i2    50.33568213 6   0.22 2410
i2    50.33569108 6    1.5 3160
i2    50.33569573 6   0.64 2510
i2    50.33571746 6   0.04 2430
i2    50.34905468 6   0.38 2450
i2    50.35376432 6  -0.28 3360
i2    50.36036336 6  -0.29 910
i2    50.39588247 6   0.16 2780
i2    50.41505441 6   0.73 4470
i2    50.43799833 6   0.37 2940
i2    50.48736442 6   0.12 2190
i2    50.52263541 6  -0.36 3540
i2    50.53689508 6   0.11 2440
i2    50.54644724 6  -0.03 2900
i2    50.58977498 6  -0.04 2970
i2    50.59008779 6      0 2810
i2    50.59010774 6   -0.3 1770
i2    50.59016884 6   0.37 3250
i2    50.69611959 6  -0.59 3680
i2    50.69969122 6   0.76 3390
i2    50.76154654 6   0.13 1700
i2    50.76155169 6  -0.06 6510
i2    50.77100892 6  -0.11 3330
i2    50.84985983 6   0.87 3870
i2    50.85308095 6   0.09 4490
i2    50.93536722 6   -0.5 3830
i2    50.95271053 6  -0.62 1160
i2    50.95348429 6   0.69 5890
i2    50.95349666 6  -0.77 2230
i2    50.95350870 6   1.31 6380
i2    50.95399940 6  -0.77 2960
i2    50.95465318 6   0.06 3530
i2    50.95549601 6  -0.53 1310
i2    50.95570572 6  -0.49 2000
i2    50.95736252 6   0.03 2320
i2    50.95847919 6  -0.14 1800
i2    50.95859931 6  -0.21 1010
i2    50.95862252 6  -0.17 1590
i2    50.95873319 6  -0.13 4470
i2    50.95890919 6  -0.79 910
i2    50.96110103 6   0.34 4880
i2    50.96149381 6   0.68 5900
i2    50.96200070 6   0.41 5230
i2    50.96202049 6  -0.56 4050
i2    50.96745850 6   0.43 5300
i2    50.96809236 6  -0.06 5350
i2    50.97374620 6   0.55 8070
i2    50.97580085 6   2.32 8630
i2    50.97790727 6    0.1 5230
i2    50.97799528 6   0.33 5220
i2    50.98365727 6   0.32 4460
i2    50.98669319 6   2.85 8170
i2    51.03050923 6  -0.52 4570
i2    51.08428260 6   0.85 3960
i2    51.26101894 6  -0.21 6900
i2    51.26102274 6   -0.7 6210
i2    51.30613790 6  -0.13 21310
i2    51.30615690 6   0.09 24050
i2    51.30733182 6  -0.21 1380
i2    51.31322655 6  -0.61 1990
i2    51.32478487 6   0.15 3990
i2    51.34960402 6  -0.65 5870
i2    51.58651157 6  -0.68 3460
i2    51.62443333 6  -0.02 14190
i2    51.62443673 6   0.12 11980
i2    51.83733367 6   -0.1 2560
i2    51.83733669 6  -0.31 3090
i2    51.83733760 6   0.37 3610
i2    51.83733919 6   0.68 3170
i2    51.83734459 6  -0.46 1960
i2    51.93047555 6   1.34 15670
i2    52.09437161 6  -0.14 4960
i2    52.11923816 6  -0.43 17880
i2    52.11924336 6   0.48 17780
i2    52.20514701 6  -0.71 3530
i2    52.21238804 6   0.17 7320
i2    52.21240326 6  -0.13 9430
i2    52.23178740 6  -0.51 1630
i2    52.43964725 6  -0.46 14650
i2    52.49162099 6  -0.42 5870
i2    52.49475878 6  -0.37 3480
i2    52.52787392 6  -0.38 2030
i2    52.52788052 6  -0.76 2110
i2    52.64839416 6   0.06 3390
i2    52.72775253 6  -0.81 3060
i2    52.74053513 6  -0.05 2640
i2    52.74821638 6  -0.55 3720
i2    52.74843438 6  -0.36 1790
i2    52.75617082 6   0.71 2130
i2    52.75617115 6    1.6 3680
i2    52.75617467 6    0.2 7710
i2    52.75618482 6    0.4 3360
i2    52.75619081 6  -0.14 1520
i2    52.79754774 6   0.67 2840
i2    52.82245450 6   0.34 5270
i2    52.82285686 6  -0.25 5490
i2    52.82286475 6   0.83 5230
i2    53.03412557 6  -0.17 10440
i2    53.05131308 6  -0.79 18230
i2    53.33324519 6  -0.04 7590
i2    53.35997908 6  -0.02 3950
i2    53.36014397 6  -0.98 2830
i2    53.37475939 6   1.19 7430
i2    53.37479439 6   0.42 7490
i2    53.37481346 6  -0.25 7500
i2    53.37580653 6   1.16 8010
i2    53.37583494 6  -0.11 7170
i2    53.37613348 6   0.57 7400
i2    53.37630264 6   0.84 7990
i2    53.37636233 6    0.3 7440
i2    53.37784940 6   1.62 7640
i2    53.37790579 6   0.94 7710
i2    53.37799594 6   0.68 7580
i2    53.37814275 6   1.21 7700
i2    53.41604308 6   0.36 3210
i2    53.41608056 6   0.43 3420
i2    53.41608200 6  -0.22 2390
i2    53.47242460 6   1.12 4330
i2    53.57241378 6  -0.29 4150
i2    53.57248641 6  -0.57 1890
i2    53.59494505 6   0.32 2590
i2    53.59494644 6   0.28 700
i2    53.59495592 6   0.45 2260
i2    53.59501573 6    0.6 1850
i2    53.59501911 6   0.38 2000
i2    53.59502589 6   1.04 2150
i2    53.61261845 6  -0.24 13770
i2    53.61267253 6   0.15 14430
i2    53.71271983 6   0.76 4060
i2    53.92559604 6  -0.81 4080
i2    53.93088500 6   -0.9 3310
i2    53.95863699 6      0 4430
i2    54.01544373 6   0.06 2970
i2    54.13904189 6   0.12 3570
i2    54.13904377 6    0.1 3790
i2    54.15122270 6   0.48 5300
i2    54.15122451 6      1 14030
i2    54.15126645 6   0.72 13720
i2    54.19939024 6   0.29 17690
i2    54.19939375 6   0.43 16020
i2    54.19939571 6   0.51 16590
i2    54.19939805 6   0.16 14860
i2    54.19990436 6  -0.18 2980
i2    54.20053161 6   0.15 5450
i2    54.20718853 6   0.03 2860
i2    54.23717248 6  -0.57 11590
i2    54.23718955 6  -0.31 12110
i2    54.23720082 6  -0.56 11560
i2    54.32506235 6      0 2790
i2    54.33532299 6  -0.48 2050
i2    54.33532918 6  -0.31 2320
i2    54.36927178 6  -0.65 2380
i2    54.38460716 6   0.38 11730
i2    54.38461498 6   0.93 17980
i2    54.38462622 6  -0.05 12210
i2    54.38463102 6   0.18 16070
i2    54.49261250 6   0.19 15670
i2    54.54167464 6   0.14 3830
i2    54.65609306 6  -0.56 4140
i2    54.65644166 6  -0.43 3010
i2    54.65645789 6   0.26 2470
i2    54.65648658 6   0.01 2490
i2    54.70514845 6  -0.09 4350
i2    54.73506065 6   0.14 5460
i2    54.73656983 6   0.83 16720
i2    54.83839360 6  -0.08 15490
i2    54.83841539 6  -0.38 15330
i2    54.89718557 6   1.22 6160
i2    54.89718698 6   0.58 7050
i2    54.89719039 6  -0.03 5140
i2    54.89719098 6   0.16 5180
i2    54.89720603 6  -0.15 5280
i2    54.89721944 6  -0.14 5610
i2    54.89809403 6    1.1 20740
i2    54.89809595 6   0.65 13680
i2    54.89810293 6   0.72 12910
i2    54.97728336 6  -0.12 3150
i2    54.97728441 6  -0.01 3130
i2    54.97728510 6   -0.2 3710
i2    54.97755234 6   -0.4 3340
i2    54.98602380 6  -0.19 3610
i2    54.99265241 6  -0.37 2330
i2    55.24406807 6  -0.57 2600
i2    55.31003411 6   0.01 1580
i2    55.31058517 6  -0.27 2210
i2    55.42889949 6  -0.17 14640
i2    55.47040492 6  -0.77 2630
i2    55.47040702 6  -0.62 3210
i2    55.47042619 6    0.2 3410
i2    55.47046128 6   -0.2 1430
i2    55.59140038 6    1.3 15640
i2    55.59393138 6   0.31 2610
i2    55.59393965 6  -0.06 2730
i2    55.59394577 6  -0.43 2630
i2    55.63366264 6   1.44 13530
i2    55.63367055 6   1.13 13950
i2    55.63367194 6   1.31 15420
i2    55.63367582 6   0.85 12440
i2    55.63367724 6   1.58 15650
i2    55.63369136 6   0.59 13290
i2    55.63370608 6   0.69 15420
i2    55.63373740 6   0.91 15450
i2    55.63620272 6   0.17 15380
i2    55.63623105 6   0.08 14950
i2    55.65525307 6  -0.54 5600
i2    55.80956129 6   0.16 3600
i2    56.02990672 6  -0.49 3270
i2    56.03698809 6  -0.42 16250
i2    56.03857729 6  -0.47 5550
i2    56.04610950 6   -0.5 1290
i2    56.07647250 6  -0.09 4640
i2    56.08377428 6   0.18 23690
i2    56.08500349 6  -0.56 12050
i2    56.08500553 6  -0.64 9070
i2    56.08501152 6  -0.21 10150
i2    56.08502983 6  -0.26 11190
i2    56.08503455 6  -0.56 10560
i2    56.08504688 6   0.99 15110
i2    56.11100399 6  -0.13 1900
i2    56.11100706 6   0.07 3010
i2    56.11104235 6  -0.21 2990
i2    56.11934501 6  -0.34 2970
i2    56.13667346 6  -0.42 6400
i2    56.14482775 6   0.29 5890
i2    56.14599599 6  -0.02 3370
i2    56.17211173 6  -0.73 4460
i2    56.20489906 6  -0.35 4910
i2    56.20495952 6   0.09 3920
i2    56.20496490 6   -0.6 3980
i2    56.20500819 6  -0.44 5460
i2    56.20500915 6  -0.08 3930
i2    56.20501208 6  -0.35 4450
i2    56.20503706 6   0.62 3360
i2    56.20503976 6   0.07 3610
i2    56.20504152 6    0.1 5320
i2    56.20988729 6   0.86 6420
i2    56.21109609 6   0.54 5270
i2    56.21145129 6   0.23 14390
i2    56.21606881 6    2.3 8380
i2    56.22117275 6  -0.55 3410
i2    56.22179742 6  -0.43 5240
i2    56.22852919 6   0.53 8740
i2    56.23128808 6  -0.13 3860
i2    56.23185409 6  -0.86 930
i2    56.23259173 6  -0.11 4450
i2    56.23265312 6  -0.01 5530
i2    56.23309940 6   0.73 6330
i2    56.23360709 6  -0.27 1740
i2    56.23667630 6  -0.26 1510
i2    56.24232617 6   0.21 4580
i2    56.24373778 6   0.42 5110
i2    56.24542270 6   0.13 1630
i2    56.24678621 6   0.32 3260
i2    56.24679054 6  -0.01 940
i2    56.24679086 6   0.18 1170
i2    56.24679190 6   0.43 3820
i2    56.25097200 6  -0.22 4100
i2    56.27074112 6   0.06 3960
i2    56.27536954 6    2.4 8460
i2    56.27573907 6  -0.77 2410
i2    56.28910338 6  -0.36 5460
i2    56.29534889 6  -0.33 5290
i2    56.31161937 6  -0.11 3760
i2    56.31178029 6  -0.44 4320
i2    56.31427201 6   1.19 5370
i2    56.31640494 6   -0.4 5430
i2    56.31658221 6   0.65 4880
i2    56.31712596 6   0.83 7420
i2    56.31719704 6  -0.67 6960
i2    56.31911129 6  -0.06 5300
i2    56.31927464 6   0.91 5150
i2    56.31952015 6   0.84 7340
i2    56.32131408 6   0.55 6220
i2    56.32158249 6  -0.26 5040
i2    56.32240294 6    1.2 8630
i2    56.32412864 6   1.33 7350
i2    56.32509499 6    1.3 8660
i2    56.32522605 6      0 7360
i2    56.32855146 6  -0.58 7120
i2    56.32976430 6  -0.69 7520
i2    56.33059236 6  -0.58 15840
i2    56.33496182 6  -0.44 5990
i2    56.34001453 6  -0.98 3820
i2    56.34039439 6   1.52 7310
i2    56.34527038 6   0.94 6090
i2    56.35118726 6  -0.52 4850
i2    56.35183976 6  -0.68 3130
i2    56.35219077 6  -0.58 1220
i2    56.35856378 6   1.11 15830
i2    56.37641930 6   1.83 7100
i2    56.39744568 6   0.49 3170
i2    56.40465812 6  -0.41 730
i2    56.43123455 6  -0.39 2760
i2    56.44996229 6  -0.32 3270
i2    56.46375698 6  -0.18 770
i2    56.46974268 6  -0.26 4210
i2    56.47152350 6  -0.22 7210
i2    56.47912507 6  -0.03 3440
i2    56.47954544 6   -0.7 430
i2    56.48013898 6  -0.07 11310
i2    56.48015243 6  -0.03 15040
i2    56.48016919 6  -0.09 14730
i2    56.48612017 6   0.04 4680
i2    56.48674517 6  -0.31 4380
i2    56.48793331 6   -0.4 700
i2    56.48873724 6  -0.53 850
i2    56.49778556 6  -0.14 3120
i2    56.51917724 6    0.1 4250
i2    56.55043424 6  -0.57 3040
i2    56.55334082 6  -0.11 1610
i2    56.56436904 6   0.44 960
i2    56.56462210 6   1.26 6660
i2    56.56525982 6   0.02 1450
i2    56.56682697 6   0.85 5250
i2    56.57455690 6   1.52 6100
i2    56.57911186 6   0.63 1370
i2    56.57913209 6   0.45 1760
i2    56.58307543 6  -0.31 1420
i2    56.60193977 6   1.04 5610
i2    56.60791255 6  -0.49 3730
i2    56.60796318 6   0.19 3650
i2    56.63335431 6   0.39 2910
i2    56.63336275 6   0.37 2810
i2    56.65682493 6  -0.62 3410
i2    56.66804397 6  -0.28 3070
i2    56.76419647 6  -0.27 4560
i2    56.82850537 6  -0.42 3680
i2    56.82859236 6  -0.08 550
i2    56.85353115 6      0 2290
i2    56.89786807 6   0.27 5160
i2    56.91765175 6   0.89 18010
i2    56.91976359 6  -0.46 6690
i2    56.98348912 6   0.75 3370
i2    57.10939689 6   1.01 1190
i2    57.10939715 6   0.11 1630
i2    57.10939851 6   1.25 1460
i2    57.12174419 6  -0.15 2210
i2    57.17101742 6   0.38 2380
i2    57.17130226 6   0.73 3320
i2    57.17145552 6   0.02 2500
i2    57.20401955 6  -0.14 1820
i2    57.22423739 6   0.05 3780
i2    57.25667045 6   0.31 2490
i2    57.27391959 6   -0.3 3040
i2    57.32496890 6  -0.28 3750
i2    57.42212201 6  -0.16 2250
i2    57.42492696 6  -0.64 3430
i2    57.43651145 6  -0.51 1960
i2    57.47491915 6  -0.36 3730
i2    57.48991803 6   0.31 3000
i2    57.53538081 6  -0.45 4150
i2    57.53628459 6  -0.38 3130
i2    57.59476841 6  -0.24 8360
i2    57.59476945 6  -0.29 8270
i2    57.68551864 6  -0.69 2590
i2    57.68647479 6   -0.4 7080
i2    57.68653027 6  -0.47 7580
i2    57.68685820 6  -0.23 3220
i2    57.68746836 6  -0.25 7660
i2    57.69105951 6  -0.04 4440
i2    57.69118892 6  -0.67 5130
i2    57.75508213 6   0.12 3090
i2    57.78789824 6  -0.52 15450
i2    57.79606728 6  -0.71 5830
i2    57.92415366 6  -0.15 4260
i2    57.97491429 6  -0.33 2380
i2    57.97523992 6  -0.38 2850
i2    58.00293880 6  -0.27 1770
i2    58.00526750 6   0.47 3860
i2    58.01506346 6   0.16 3460
i2    58.05052001 6  -0.08 2430
i2    58.05055245 6  -0.06 1900
i2    58.07103878 6  -0.13 4660
i2    58.07367144 6  -0.51 3660
i2    58.08181767 6  -0.43 2100
i2    58.08437740 6  -0.54 3610
i2    58.08544423 6  -0.45 1250
i2    58.12204063 6   0.88 18510
i2    58.12206250 6  -0.33 17750
i2    58.12582394 6  -0.32 5210
i2    58.15589684 6  -0.23 3170
i2    58.15735702 6  -0.38 5460
i2    58.15908246 6  -0.24 5180
i2    58.16352275 6   0.02 7630
i2    58.16383651 6   2.38 8100
i2    58.16446323 6  -0.09 2070
i2    58.22193493 6   0.71 13840
i2    58.22194268 6   1.19 14390
i2    58.22194817 6   0.94 13880
i2    58.22197660 6   0.45 16510
i2    58.22199583 6  -0.02 14410
i2    58.22201288 6   0.03 16300
i2    58.22208669 6    0.4 13720
i2    58.22209732 6   0.58 14480
i2    58.22211335 6  -0.04 14010
i2    58.22212979 6  -0.16 13050
i2    58.22215497 6   0.99 15220
i2    58.22445641 6   0.39 11900
i2    58.22445950 6   -0.6 11770
i2    58.26439829 6  -0.07 3160
i2    58.27749354 6  -0.67 1840
i2    58.27751887 6  -0.21 1830
i2    58.32240257 6  -0.21 3270
i2    58.32396731 6  -0.59 4100
i2    58.35837094 6  -0.68 2090
i2    58.38001317 6  -0.77 2240
i2    58.38308586 6   0.66 16140
i2    58.40274115 6  -0.83 1910
i2    58.44097373 6  -0.15 3100
i2    58.44105369 6  -0.21 5180
i2    58.44124711 6  -0.49 4420
i2    58.44132151 6  -0.67 3710
i2    58.44151069 6  -0.36 3000
i2    58.44151138 6   -0.2 3330
i2    58.44160133 6  -0.26 3200
i2    58.44488658 6  -0.09 16420
i2    58.46076513 6  -0.29 4420
i2    58.46597603 6  -0.32 4950
i2    58.46692983 6  -0.41 3430
i2    58.50577882 6  -0.45 2110
i2    58.51124173 6   0.97 16110
i2    58.51392057 6  -0.17 2890
i2    58.54399142 6  -0.37 3070
i2    58.59430578 6  -0.51 1510
i2    58.60378473 6  -0.63 9630
i2    58.60379415 6  -0.35 10690
i2    58.60379745 6  -0.73 11530
i2    58.60381880 6  -0.43 15880
i2    58.60382366 6  -0.32 14580
i2    58.60383101 6  -0.47 15850
i2    58.60384189 6   0.41 9380
i2    58.69749879 6      0 3740
i2    58.69750096 6  -0.12 3680
i2    58.83091050 6   0.37 5380
i2    58.84150990 6  -0.67 1760
i2    58.87041595 6  -0.37 2980
i2    58.87186622 6   0.02 3750
i2    58.87186650 6   0.57 3180
i2    58.89395227 6  -0.08 3860
i2    58.89441841 6  -0.27 3170
i2    58.90841155 6  -0.27 3000
i2    58.90954397 6  -0.11 7160
i2    58.91100785 6    0.3 7120
i2    58.91117267 6  -0.59 7130
i2    58.91471684 6  -0.61 6720
i2    58.92130654 6   0.73 17410
i2    58.93958637 6  -0.44 7260
i2    58.98200425 6  -0.58 2280
i2    58.99884347 6   0.47 7030
i2    59.01734582 6  -0.13 1930
i2    59.10890340 6  -0.27 2690
i2    59.11877240 6   0.09 6070
i2    59.16847428 6  -0.58 960
i2    59.21909475 6  -0.04 12390
i2    59.21944609 6  -0.36 21670
i2    59.21945402 6   -0.6 18490
i2    59.21945782 6   -0.5 24330
i2    59.21946671 6  -0.72 22560
i2    59.43448668 6  -0.06 2670
i2    59.45061632 6   0.58 2150
i2    59.45637981 6  -0.13 15120
i2    59.55006941 6   0.27 5880
i2    59.61012703 6   0.05 2970
i2    59.67297686 6  -0.36 23290
i2    59.67298992 6  -0.37 23270
i2    59.67299216 6   -0.1 22470
i2    59.67906409 6   0.17 13410
i2    59.67906826 6   0.27 13140
i2    59.67907148 6   0.51 14830
i2    59.67907992 6    0.6 13810
i2    59.67908110 6   0.16 14370
i2    59.67909198 6   0.21 14710
i2    59.70273393 6   0.41 4870
i2    59.70275775 6   0.39 5120
i2    59.70436762 6   1.15 3500
i2    59.70439505 6   0.58 5010
i2    59.70439689 6   0.66 4910
i2    59.70442022 6   0.73 6470
i2    59.70452709 6  -0.18 5220
i2    59.70461301 6  -0.39 4550
i2    59.70461366 6   0.06 4430
i2    59.70468097 6  -0.46 4470
i2    59.70468903 6  -0.33 4010
i2    59.70471107 6  -0.42 5000
i2    59.70476036 6   0.21 4790
i2    59.70476379 6    0.3 5000
i2    59.70482255 6  -0.42 4820
i2    59.70553363 6   -0.4 4830
i2    59.70555335 6  -0.18 4840
i2    59.70561660 6  -0.14 4690
i2    59.70622030 6  -0.31 4500
i2    59.70622886 6  -0.25 4310
i2    59.70656123 6   0.49 5060
i2    59.70763831 6  -0.15 4630
i2    59.70797582 6   -0.1 3780
i2    59.70912160 6   0.93 4710
i2    59.71457199 6   0.08 4890
i2    59.71459015 6  -0.18 4190
i2    59.71462544 6  -0.07 4710
i2    59.72562225 6  -0.35 1380
i2    59.78462794 6   0.62 5310
i2    59.79143478 6   0.66 1810
i2    59.93865274 6  -0.02 1300
i2    59.93865384 6  -0.25 1960
i2    59.96236265 6  -0.18 4500
i2    59.98216852 6  -0.46 2510
i2    59.98709579 6   1.31 13270
i2    59.98711047 6   0.49 17660
i2    59.98711922 6   1.14 16790
i2    60.00000000 6    0.2 1170   ; ← final grain, exactly at 60 s

e
</CsScore>
</CsoundSynthesizer>
