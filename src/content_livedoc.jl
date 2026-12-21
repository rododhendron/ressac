# Live documentation: a thin always-visible row showing the doc of the
# word under the cursor (pattern side OR synth side). Pluto-notebook
# style. Also: a richer `:synth-guide` modal explaining how to write
# SuperCollider SynthDefs in the side panel.

"""
    _SC_UGEN_DOCS

SuperCollider UGen + method docs used by the live-doc widget when
the user's cursor is on a SCD identifier. Curated to the most useful
building blocks for the live SynthDef workflow.
"""
const _SC_UGEN_DOCS = Dict{String,String}(
    # Oscillators
    "SinOsc"     => "SinOsc.ar(freq, phase=0, mul=1, add=0) — pure sine wave. Use for sub bass, fundamental tones.",
    "Saw"        => "Saw.ar(freq) — bandlimited sawtooth. Harmonics-rich, classic synth lead/bass material.",
    "Pulse"      => "Pulse.ar(freq, width=0.5) — square/pulse wave with adjustable duty cycle.",
    "LFTri"      => "LFTri.ar(freq) — non-bandlimited triangle. Light, hollow tone.",
    "VarSaw"     => "VarSaw.ar(freq, iphase=0, width=0.5) — saw with variable shape.",
    "Blip"       => "Blip.ar(freq, numharm=200) — band-limited impulse, harmonics-controlled.",
    "WhiteNoise" => "WhiteNoise.ar(mul=1) — flat-spectrum noise.",
    "PinkNoise"  => "PinkNoise.ar(mul=1) — natural-sounding noise (-3dB/oct).",
    "BrownNoise" => "BrownNoise.ar(mul=1) — deep rumble noise (-6dB/oct).",
    "Dust"       => "Dust.ar(density) — random impulses per sec.",
    "Dust2"      => "Dust2.ar(density) — bipolar (-1..1) random impulses.",
    "GrayNoise"  => "GrayNoise.ar(mul=1) — flat noise via bit-flipping; cheaper than WhiteNoise.",
    "ClipNoise"  => "ClipNoise.ar(mul=1) — sample-and-hold +1/-1 noise (extreme harsh).",
    "Crackle"    => "Crackle.ar(chaosParam=1.5, mul=1) — chaotic noise via x_{n+1} = abs(c·x_n − x_{n-1}).",
    "Impulse"    => "Impulse.ar/.kr(freq, phase=0) — non-bandlimited single-sample impulse train.",
    "Formant"    => "Formant.ar(fundfreq, formfreq, bwfreq) — formant-shaped oscillator.",
    "Klang"      => "Klang.ar(specificationsArrayRef, freqscale=1, freqoffset=0) — bank of fixed sine oscs.",
    # Chaos generators
    "LorenzL"    => "LorenzL.ar(freq, s=10, r=28, b=2.667) — Lorenz attractor (linear).",
    "HenonC"     => "HenonC.ar(freq, a=1.4, b=0.3) — Hénon map (cubic interp).",
    "LogisticN"  => "LogisticN.ar(chaosParam=3.0, freq=1000) — logistic map x' = c·x·(1−x).",
    "StandardN"  => "StandardN.ar(freq, k=1.0) — Chirikov standard map.",
    "LatoocarfianC" => "LatoocarfianC.ar(freq, a=1, b=3, c=0.5, d=0.5) — Latoocarfian (Pickover) attractor.",
    "LinCongC"   => "LinCongC.ar(freq, a=1.1, c=0.13, m=1.0) — linear congruential generator.",
    "QuadC"      => "QuadC.ar(freq, a=1.0, b=-1.0, c=-0.75) — quadratic map.",
    "FBSineC"    => "FBSineC.ar(freq, im=1, fb=0.1, a=1.1, c=0.5) — feedback sine.",
    "GbmanC"     => "GbmanC.ar(freq) — Gingerbreadman attractor.",
    "CuspC"      => "CuspC.ar(freq, a=1.0, b=1.9) — cusp catastrophe map.",
    # LFOs (control-rate)
    "LFSaw"      => "LFSaw.kr(freq) — low-frequency saw, for modulation.",
    "LFNoise0"   => "LFNoise0.kr(freq) — stepped random LFO.",
    "LFNoise1"   => "LFNoise1.kr(freq) — linear-interpolated random LFO.",
    "LFNoise2"   => "LFNoise2.kr(freq) — quadratic-interpolated random LFO.",
    "LFPulse"    => "LFPulse.kr(freq) — square LFO.",
    # Filters
    "LPF"        => "LPF.ar(in, freq) — second-order lowpass.",
    "RLPF"       => "RLPF.ar(in, freq, rq) — resonant lowpass (rq = 1/Q, 0=open, 1=no resonance).",
    "HPF"        => "HPF.ar(in, freq) — highpass filter.",
    "RHPF"       => "RHPF.ar(in, freq, rq) — resonant highpass.",
    "BPF"        => "BPF.ar(in, freq, rq) — bandpass.",
    "MoogFF"     => "MoogFF.ar(in, freq, gain=2) — 4-pole Moog ladder filter, has self-oscillation.",
    "Resonz"     => "Resonz.ar(in, freq, bwr=1) — narrow resonator.",
    # Envelopes — generic + per-shape
    "EnvGen"     => "EnvGen.kr(env, gate=1, doneAction:0) — envelope generator. doneAction:2 frees the synth at end.",
    "Env"        => "Env(levels, times, curves) — generic envelope spec. See Env.<shape> for the named presets.",
    "Env.adsr"   => "Env.adsr(attack, decay, sustainLevel, release, peak=1, curve=-4) — classic attack/decay/sustain/release; gated.",
    "Env.asr"    => "Env.asr(attack, sustainLevel, release, curve=-4) — attack/sustain/release; gated, no decay phase.",
    "Env.dadsr"  => "Env.dadsr(delay, attack, decay, sustainLevel, release, peak=1, curve=-4) — adsr preceded by a silent delay.",
    "Env.perc"   => "Env.perc(attack, release, level=1, curve=-4) — percussive: rise to level then exp decay. No sustain.",
    "Env.linen"  => "Env.linen(attack, sustain, release, level=1, curve=:lin) — linear ramp up, hold, ramp down. Length = a+s+r.",
    "Env.sine"   => "Env.sine(dur, level=1) — half-sine bump over `dur` seconds.",
    "Env.cutoff" => "Env.cutoff(release, level=1, curve=:lin) — sustain until gate, then fade over `release`.",
    "Env.pairs"  => "Env.pairs([[time,level], …], curve=:lin) — breakpoint envelope from (time, level) tuples.",
    "Line"       => "Line.kr(start, end, dur) — linear ramp.",
    "XLine"      => "XLine.kr(start, end, dur) — exponential ramp (start must be non-zero).",
    # Routing / output
    "Out"        => "Out.ar(bus, sig) — write to an audio bus.",
    "OffsetOut"  => "OffsetOut.ar(bus, sig) — sample-accurate output. Use in SuperDirt synths.",
    "Pan2"       => "Pan2.ar(in, pos=0) — stereo panner, pos -1..1.",
    "DirtPan"    => "DirtPan.ar(sig, numChans, pan) — SuperDirt-aware panner that handles routing.",
    "ReplaceOut" => "ReplaceOut.ar(bus, sig) — overwrite the bus (effects pipelines).",
    # FX
    "FreeVerb"   => "FreeVerb.ar(in, mix=0.33, room=0.5, damp=0.5) — simple stereo reverb.",
    "JPverb"     => "JPverb.ar(in, t60=1, damp=0, size=1) — high-quality reverb.",
    "DelayN"     => "DelayN.ar(in, maxdelay, delay) — uninterpolated delay.",
    "DelayC"     => "DelayC.ar(in, maxdelay, delay) — cubic-interpolated delay.",
    "CombC"      => "CombC.ar(in, maxdelay, delay, decay) — comb-filter delay.",
    "AllpassC"   => "AllpassC.ar(in, maxdelay, delay, decay) — allpass delay (reverb building block).",
    "Decimator"  => "Decimator.ar(in, rate=44100, bits=24) — bit/sample-rate reducer (lofi).",
    "DelayL"     => "DelayL.ar(in, maxdelay, delay) — linearly-interpolated delay.",
    "CombN"      => "CombN.ar(in, maxdelay, delay, decay) — uninterpolated comb delay.",
    "CombL"      => "CombL.ar(in, maxdelay, delay, decay) — linear-interp comb delay.",
    "AllpassN"   => "AllpassN.ar(in, maxdelay, delay, decay) — uninterpolated allpass delay.",
    "AllpassL"   => "AllpassL.ar(in, maxdelay, delay, decay) — linear-interp allpass delay.",
    "Allpass"    => "Allpass.ar(in, ...) — generic allpass family (use AllpassC/L/N for concrete).",
    "GVerb"      => "GVerb.ar(in, roomsize=10, revtime=3, damping=0.5) — modeled-room reverb.",
    "Decay"      => "Decay.ar(in, decayTime=1.0) — exp decay of impulses; turns triggers into envelopes.",
    "Decay2"     => "Decay2.ar(in, attackTime=0.01, decayTime=1.0) — Decay with attack ramp; no click.",
    # Filters extras
    "BRF"        => "BRF.ar(in, freq, rq) — band-reject (notch) filter.",
    "LeakDC"     => "LeakDC.ar(in, coef=0.995) — strip DC offset from an audio signal.",
    "Median"     => "Median.ar(length, in) — median of last `length` samples; removes spikes.",
    "Slope"      => "Slope.kr(in) — sample-to-sample slope (derivative) of the input.",
    "Ramp"       => "Ramp.kr(in, lagTime) — single-sample linear ramp toward each new input value.",
    "Lag"        => "Lag.kr(in, lagTime=0.1) — exp smoothing (RC lag) — softens parameter jumps.",
    "Lag2"       => "Lag2.kr(in, lagTime=0.1) — two cascaded Lags; smoother than Lag.",
    "Lag3"       => "Lag3.kr(in, lagTime=0.1) — three cascaded Lags; smoothest.",
    "BLowPass"   => "BLowPass.ar(in, freq=1200, rq=1) — biquad lowpass.",
    "BHiPass"    => "BHiPass.ar(in, freq=1200, rq=1) — biquad highpass.",
    "BPeakEQ"    => "BPeakEQ.ar(in, freq=1200, rq=1, db=0) — biquad peaking EQ.",
    "BLowShelf"  => "BLowShelf.ar(in, freq=1200, rs=1, db=0) — biquad low shelf.",
    "BHiShelf"   => "BHiShelf.ar(in, freq=1200, rs=1, db=0) — biquad high shelf.",
    # LFO extras
    "LFCub"      => "LFCub.kr(freq) — cubic-interpolated quasi-sine LFO.",
    "LFPar"      => "LFPar.kr(freq) — parabolic LFO (smoother than triangle).",
    # Spatial extras
    "LinPan2"    => "LinPan2.ar(in, pos=0) — linear stereo pan (no power compensation).",
    "Balance2"   => "Balance2.ar(left, right, pos=0, level=1) — fade between two channels.",
    "Rotate2"    => "Rotate2.ar(xIn, yIn, pos=0) — rotate a stereo image in the plane.",
    "Splay"      => "Splay.ar(inArray, spread=1, level=1, center=0) — spread N signals across stereo.",
    "Mix"        => "Mix(array) — sum every signal in `array` into a single channel.",
    # Triggers / pitch
    "Trig"       => "Trig.kr(in, dur=0.1) — emit a high value for `dur` on rising edge.",
    "TDelay"     => "TDelay.kr(in, dur) — re-emit triggers delayed by `dur` seconds.",
    "PitchShift" => "PitchShift.ar(in, windowSize=0.2, pitchRatio=1, …) — granular pitch shifter.",
    "FreqShift"  => "FreqShift.ar(in, freq=0, phase=0) — single-sideband frequency shifter.",
    "Vibrato"    => "Vibrato.ar(freq=440, rate=6, depth=0.02, delay=0) — built-in vibrato oscillator.",
    # Buffers
    "PlayBuf"    => "PlayBuf.ar(numChannels, bufnum, rate=1, trigger=1, startPos=0, loop=0, doneAction=0) — sample playback.",
    "BufRd"      => "BufRd.ar(numChannels, bufnum, phase=0, loop=1, interpolation=2) — read a buffer at an arbitrary phase.",
    "GrainBuf"   => "GrainBuf.ar(numChannels, trigger, dur, sndbuf, rate=1, pos=0, interp=2, pan=0, envbufnum=-1, maxGrains=512) — granular playback.",
    "Warp1"      => "Warp1.ar(numChannels, bufnum, pointer=0, freqScale=1, windowSize=0.2, envbufnum=-1, overlaps=8, …) — multi-grain time/pitch warp.",
    # Rate conversion
    "A2K"        => "A2K.kr(in) — audio-rate → control-rate (decimate).",
    "K2A"        => "K2A.ar(in) — control-rate → audio-rate (upsample).",
    # Math / shaping
    "tanh"        => "method .tanh — saturate input via hyperbolic tangent. Good cheap distortion.",
    "Tanh"        => "Tanh.ar(in) — UGen wrapper for .tanh; soft saturator, classic drive.",
    "SoftClipper" => "SoftClipper.ar(in) — quadratic soft clip — less harmonics than tanh.",
    "CubicDistort"=> "CubicDistort.ar(in) — cubic transfer function for asymmetric drive.",
    "Clip"        => "Clip.ar(in, lo=-1, hi=1) — UGen wrapper for .clip(lo, hi).",
    "Fold"        => "Fold.ar(in, lo=-1, hi=1) — UGen wrapper for .fold; wave folder.",
    "Wrap"        => "Wrap.ar(in, lo=-1, hi=1) — UGen wrapper for .wrap; modulo wrap.",
    "clip"        => "method .clip(lo, hi) — hard-clip the value.",
    "fold"        => "method .fold(lo, hi) — wave folding.",
    "wrap"        => "method .wrap(lo, hi) — wrap modulo.",
    "range"       => "method .range(lo, hi) — remap a -1..1 signal to lo..hi.",
    # Common syntax
    "SynthDef"   => "SynthDef(\\name, { |params| ... }).add — register a synth graph. Params become OSC keys.",
    "doneAction" => "Envelope completion action. 0=do nothing, 2=free this synth (use to auto-cleanup).",
    "ar"         => "method .ar — audio-rate UGen output (44.1 kHz). Use for the audible signal path.",
    "kr"         => "method .kr — control-rate UGen output (~700 Hz). Use for modulation/envelopes — cheaper.",
    "add"        => "method .add — register the SynthDef with the local server (~scsynth).",
    "play"       => "method .play — start a Routine or Pattern.",
    "interpret"  => "String method — eval the contents as sclang. Used by /dirt/evalSC to install synthdefs.",
)

"""
    _SYNTH_GUIDE_LINES

Long-form guide opened by `:synth-guide`. Same modal mechanism as
`:dsl` (j/k défiler, q fermer).
"""
const _SYNTH_GUIDE_LINES = String[
    "── Écrire un SynthDef dans Ressac — guide rapide ──",
    "",
    "1. Amène un son dans le texte :   :synth mywob",
    "   Un bloc @synth de départ s'écrit sous le curseur.",
    "",
    "2. Écoute-le :                    T  (ou :test)",
    "   Joue le synth comme il sonnera dans un pattern (freq/sustain/gain",
    "   pilotés par SuperDirt) — ce que produira `@d1 p\"mywob\"`.",
    "",
    "3. Itère :                        édite → T → édite → T → …",
    "   Le s.sync côté serveur garantit que le nouveau SynthDef est",
    "   enregistré avant chaque lecture : chaque T joue la dernière version.",
    "",
    "4. Range-le :                     :save          (sous son nom ; Espace W aussi)",
    "                                   :save autrenom (sous un autre nom)",
    "   Écrit plugins/user-synths/<nom>.jl et enregistre une entrée :synth",
    "   visible dans la librairie et la complétion. U l'utilise dans un pattern.",
    "",
    "── Anatomie d'un SynthDef ──",
    "",
    "SynthDef(\\name, { |out, pan = 0, freq = 220, sustain = 1, gain = 0.5,",
    "                  attack = 0.01, release = 0.4,",
    "                  rate = 4, cutoff = 800, q = 0.3|",
    "    var lfo, osc, filt, env, sig;",
    "    lfo  = SinOsc.kr(rate).range(cutoff - 600, cutoff + 600);",
    "    osc  = Saw.ar(freq);",
    "    filt = RLPF.ar(osc, lfo, q);",
    "    env  = EnvGen.kr(Env.linen(attack, sustain, release), doneAction: 2);",
    "    sig  = filt * env * gain;",
    "    OffsetOut.ar(out, DirtPan.ar(sig, ~dirt.numChannels, pan));",
    "}).add;",
    "",
    "Les paramètres de la liste |...| :",
    "  - deviennent des clés OSC pilotables depuis Ressac (set(:rate, 8) etc.)",
    "  - SuperDirt écrase toujours freq/sustain/gain — leurs défauts ne",
    "    s'entendent qu'avec :test-raw. Le reste (cutoff/rate/q/…) s'entend",
    "    avec T et reste sous ton contrôle dans les patterns.",
    "",
    "── UGens à connaître ──",
    "",
    "Oscillateurs (audio, la matière) :",
    "  SinOsc.ar(freq)   sinus — pur, parfait pour le sub",
    "  Saw.ar(freq)      dent-de-scie — brillante, riche en harmoniques (leads, basses)",
    "  Pulse.ar(freq, w) carrée/pulse — w règle le rapport cyclique",
    "  LFNoise1.ar(freq) bruit aléatoire interpolé",
    "",
    "LFOs (contrôle, modulent d'autres paramètres) :",
    "  SinOsc.kr(rate).range(lo, hi)   — balancement doux entre lo et hi",
    "  LFNoise1.kr(rate).range(lo, hi) — marche aléatoire",
    "",
    "Filtres :",
    "  LPF.ar(in, freq)         — passe-bas, coupe doucement les aigus",
    "  RLPF.ar(in, freq, rq)    — passe-bas résonant (rq bas = plus de résonance)",
    "  HPF.ar(in, freq)         — passe-haut, enlève le grondement grave",
    "  MoogFF.ar(in, freq, 2)   — échelle Moog, peut auto-osciller",
    "",
    "Enveloppes (le volume dans le temps) :",
    "  EnvGen.kr(Env.perc(0.01, 0.5))            — percussive courte",
    "  EnvGen.kr(Env.linen(att, sustain, rel))   — quasi ADSR",
    "  EnvGen.kr(Env.adsr(att, dec, sus, rel))   — ADSR complète",
    "  Mets toujours `doneAction: 2` pour que le synth se libère à la fin.",
    "",
    "Routage :",
    "  OffsetOut.ar(out, DirtPan.ar(sig, ~dirt.numChannels, pan))",
    "  ↑ la sortie SuperDirt standard — stéréo, précise à l'échantillon, pannable.",
    "",
    "── Conseils pour débuter en design sonore ──",
    "",
    "Commence petit : un oscillateur + une enveloppe. Une note propre d'abord.",
    "Puis un LPF :   `RLPF.ar(osc, cutoff)`. Cutoff bas = plus sombre.",
    "Puis module :   un LFO sur le cutoff pour du mouvement.",
    "Puis sature :   `.tanh` ou `(sig * 2).clip(-1,1)` pour du grain.",
    "Puis réverb :   `FreeVerb.ar(sig, 0.3, 0.7)` si tu ne veux pas passer",
    "                par le send room de SuperDirt.",
    "",
    "Boucle de travail :",
    "  1. :synth monnom         — écrit le modèle dans le texte",
    "  2. T                     — écoute",
    "  3. change une ligne à la fois, T après chaque changement",
    "  4. content ?  :save      — le range dans la réserve",
    "  5. U                     — l'utilise dans un pattern (ou écris @d1 p\"monnom\")",
    "",
    "── Exemples ──",
    "",
    "Sub (propre, profond) :",
    "  SinOsc.ar(freq) * EnvGen.kr(Env.linen(0.005, sustain, 0.05), doneAction:2)",
    "",
    "Wobble (LFO sur le cutoff) :",
    "  RLPF.ar(Saw.ar(freq), SinOsc.kr(4).range(200, 2000), 0.3)",
    "",
    "Nappe (attaque lente, douce) :",
    "  Mix(SinOsc.ar([freq, freq*1.005, freq*0.995])) * EnvGen.kr(Env.linen(0.5, sustain, 1.5))",
    "",
    "q ou Esc ferme ce guide.",
]

"""
    _GUIDE_REFERENCE_LINES

Partie « référence » de l'aide `?` (après les sections de touches, qui
sont générées depuis le registre) : mini-notation, chaîne d'effets,
commandes ex, sessions, tap/piano.
"""
const _GUIDE_REFERENCE_LINES = String[
    "",
    "▓ MINI-NOTATION dans p\"…\"",
    "  p\"bd hh sn hh\"     — séquence de 4 pas (une mesure)",
    "  p\"bd ~ sn ~\"       — `~` est un silence",
    "  p\"[bd hh] sn\"      — groupe dans un pas (subdivise)",
    "  p\"<bd sn cp>\"      — alterne, un par cycle",
    "  p\"bd*4\"            — répète dans le temps (4 coups dans un pas)",
    "  p\"bd!3\"            — répète le pas (3 pas séparés)",
    "  p\"bd(3,8)\"         — rythme euclidien : 3 coups sur 8 pas",
    "  p\"bd:2\"            — variante (ex. banque bd n°2)",
    "  combiner : p\"<[bd*2] sn> ~ bd ~\"",
    "",
    "▓ CHAÎNE D'EFFETS (opérateur |>)",
    "  @d1 p\"bd hh\" |> gain(0.8) |> lpf(2000) |> pan(0.3)",
    "  gain / speed / lpf / hpf / pan / n / room / delay / shape / set",
    "  gain × | lpf min | hpf max | speed × | le reste écrase",
    "",
    "▓ COMMANDES (:)",
    "  :q                   — quitter",
    "  :cps <x>             — tempo (cycles par seconde)",
    "  :synth <nom>         — ouvre le synth dans une pane (le crée s'il n'existe pas)",
    "  :lib                 — librairie de synths (intégrés + utilisateur)",
    "  :sculpt [nom]        — sculpter un synth DSL (knobs sur l'onde)",
    "  :vsplit explorer     — explorateur génétique de synths",
    "  :sccode  /  :sc      — parcourir sccode.org",
    "  :browse              — sons : samples / instruments / synths",
    "  :doc <nom>           — docstring + exemples",
    "  :scale list          — gammes enregistrées (pat |> scale(s))",
    "  :starter <genre>     — charge un starter pack",
    "  :mute dN / :unmute dN / :solo dN",
    "  :scope amp|wave|spectrum|off",
    "  :theme <nom>         — change de thème",
    "  :reload-config       — recharge ./ressac.toml",
    "  :hush / :panic       — tout arrêter (doux / brutal)",
    "  :safety on|off       — limiteur + DC block + HPF 10 Hz",
    "  :wiki / :help        — wiki intégré / cette aide",
    "  :dsl                 — guide du DSL de synthèse",
    "  :snip / :snippets    — snippets (Enter insère)",
    "  :pause               — fige le rendu pour copier du texte",
    "  :keydebug            — journalise chaque touche",
    "  :copylogs            — copie le journal dans le presse-papier",
    "",
    "▓ SESSIONS & FICHIERS",
    "  :w <nom>             — écrit la session (le texte, sons compris) dans sessions/<nom>.txt",
    "  :e <nom>             — ouvre une session",
    "  :sessions            — liste les sessions",
    "  Après :e, presse E pour tout évaluer.",
    "",
    "▓ TAP / PIANO",
    "  :tap [sample]        — tape un rythme, Enter le pose en @dN p\"…\"",
    "                         (détecte la période, règle cps, évalue)",
    "  :tap-strict [sample] — idem sans détection de boucle",
    "  :bpm / :tap-tempo    — tape 2+ temps pour régler cps",
    "  :piano [synth]       — le clavier joue des demi-tons",
    "  :piano-rec [synth]   — idem + enregistre dans une ligne @dN",
    "",
    "▓ UN SON (le curseur dans un bloc @synth)",
    "  :synth <nom>         — l'amener dans le texte",
    "  :save / :save <nom>  — le ranger dans la réserve (Espace W)",
    "  :back                — refermer sa DOC, à droite",
]

# ---------------------------------------------------------------------
# Live-doc widget
# ---------------------------------------------------------------------

"""
    _word_under_cursor(line, col) -> String

Extract the identifier-like word at byte position `col` in `line`.
More permissive than the autocomplete extractor: allows `.method`
chains so `SinOsc.ar` is one token (then we split if needed).
"""
function _word_under_cursor(line::AbstractString, col::Integer)
    isempty(line) && return ""
    n = lastindex(line)
    col = clamp(col, 1, n)
    # Walk backward while the char is identifier-ish (letters/digits/_/.).
    start_col = col
    while start_col > 1
        prev = prevind(line, start_col)
        prev >= 1 && _is_ugen_char(line[prev]) || break
        start_col = prev
    end
    end_col = col - 1
    j = col
    while j <= n && _is_ugen_char(line[j])
        end_col = j
        j = nextind(line, j)
    end
    end_col < start_col && return ""
    return String(line[start_col:end_col])
end

_is_ugen_char(c::AbstractChar) =
    isletter(c) || isdigit(c) || c == '_' || c == '.'

"""
    _lookup_livedoc(word) -> Union{Nothing, String}

Try `_DOCS` registry first (covers params, combinators, mini-notation,
plus everything plugins ship under `[docs]`), then `_SC_UGEN_DOCS` (SC
UGens), then strip a `.method` suffix and try the head. Returns
`nothing` if no entry.
"""
function _lookup_livedoc(word::AbstractString)
    isempty(word) && return nothing
    w = String(word)
    # 0. Demandée depuis le texte d'un son : la fonction du langage des sons,
    #    même quand un mot des patterns porte le même nom (`saw`, `tri`…).
    startswith(w, _DSL_PREFIX) && return _dsl_doc(_dsl_bare(w))
    # 1. Plugin / user-contributed docs (last-wins highest priority).
    e = lookup_doc(w)
    e !== nothing && return e.short
    # 2. DSL-specific entries — for things we built ourselves with
    #    no SC counterpart (chan, amp, the @synth macro, etc.).
    # 3. DSL function → its own signature (what one types in `@synth`),
    #    the description of the UGen it wraps, and the SC form for reference.
    d = _dsl_doc(w)
    d !== nothing && return d
    # 4. Direct SC UGen lookup (when the user writes SinOsc / LPF
    #    verbatim in a Sig string).
    doc = get(_SC_UGEN_DOCS, w, nothing)
    doc !== nothing && return doc
    if occursin('.', w)
        head, _ = split(w, '.'; limit=2)
        doc = get(_SC_UGEN_DOCS, String(head), nothing)
        doc !== nothing && return doc
        e_head = lookup_doc(String(head))
        e_head !== nothing && return e_head.short
        _, tail = split(w, '.'; limit=2)
        doc = get(_SC_UGEN_DOCS, String(tail), nothing)
        doc !== nothing && return doc
    end
    return nothing
end

# ── Les fonctions du langage des sons ───────────────────────────────
# Une fiche demandée depuis le texte d'un son porte ce préfixe : `dsl:saw`
# est le `saw(freq)` de `@synth`, `saw` le signal des patterns.
const _DSL_PREFIX = "dsl:"
_dsl_bare(name::AbstractString) = startswith(name, _DSL_PREFIX) ? String(name[(length(_DSL_PREFIX) + 1):end]) : String(name)

_dsl_function(w::AbstractString) = begin
    s = Symbol(w)
    (Base.isidentifier(s) && isdefined(SynthDSL, s) && s in names(SynthDSL)) || return nothing
    f = getfield(SynthDSL, s)
    f isa Function ? f : nothing
end

"""
    _dsl_signature(name) -> Union{Nothing,String}

Ce qu'on écrit dans un son, lu sur les méthodes de la fonction : ses
arguments (les facultatifs entre crochets), ses mots-clés. Une fonction qui
prend le signal en premier s'écrit après un `|>` — c'est le `|>` qui le lui
donne : `… |> rlpf(cutoff, [q])`.
"""
function _dsl_signature(name::AbstractString)
    f = _dsl_function(name)
    f === nothing && return nothing
    best = nothing; shortest = typemax(Int)
    for mth in methods(f)
        args = Base.method_argnames(mth)[2:end]
        any(a -> a === Symbol("") || startswith(String(a), "#"), args) && continue
        shortest = min(shortest, length(args))
        if best === nothing || length(args) > length(best[1])
            types = Base.unwrap_unionall(mth.sig).parameters
            best = (args, Base.kwarg_decl(mth), length(types) > 1 && types[2] == SynthDSL.SigLike)
        end
    end
    best === nothing && return nothing
    (args, kws, stage) = best
    shown = String[]
    for (i, a) in enumerate(args)
        (stage && i == 1) && continue
        push!(shown, i > shortest ? "[$a]" : String(a))
    end
    kw = [String(k) for k in kws if !startswith(String(k), "#")]
    call = "$name($(join(shown, ", "))$(isempty(kw) ? "" : "; " * join(kw, ", ")))"
    return stage ? "… |> $call" : call
end

"""
    _dsl_doc(name) -> Union{Nothing,String}

La fiche d'une fonction du langage des sons : sa signature telle qu'on
l'écrit dans `@synth`, ce qu'elle fait, et — pour mémoire — l'UGen
SuperCollider qu'elle habille (dont les arguments ne sont PAS les siens :
le signal `in` arrive par le `|>`).
"""
function _dsl_doc(name::AbstractString)
    w = String(name)
    sig = _dsl_signature(w)
    own = get(_DSL_DOCS, w, nothing)
    sc = haskey(_DSL_TO_SCUGEN, w) ? get(_SC_UGEN_DOCS, _DSL_TO_SCUGEN[w], nothing) : nothing
    (sig === nothing && own === nothing && sc === nothing) && return nothing
    own !== nothing && return own
    sig === nothing && return sc
    sc === nothing && return "`$sig` — a function of the sound language (`@synth`)."
    parts = split(sc, " — "; limit = 2)
    what = length(parts) == 2 ? String(parts[2]) : String(sc)
    scsig = length(parts) == 2 ? String(parts[1]) : _DSL_TO_SCUGEN[w]
    piped = startswith(sig, "…") ? " The signal comes through the `|>`: it is not an argument you write." : ""
    return "`$sig` — $what\nIn SuperCollider: `$scsig`.$piped"
end

# ── DSL → SC UGen mapping ───────────────────────────────────────────
# Snake-case DSL wrapper name → the primary SC UGen it wraps. For
# functions that compose multiple UGens (the env_* family wrapping
# both `EnvGen` and `Env.<shape>`), prefer the MORE SPECIFIC name
# (Env.linen rather than EnvGen) so the user gets the per-shape doc.
const _DSL_TO_SCUGEN = Dict{String,String}(
    # Oscillators
    "sin_osc"     => "SinOsc",
    "saw"         => "Saw",
    "pulse"       => "Pulse",
    "tri"         => "LFTri",
    "square"      => "LFPulse",
    "var_saw"     => "VarSaw",
    "blip"        => "Blip",
    "formant"     => "Formant",
    "klang"       => "Klang",
    "impulse_ar"  => "Impulse",
    "impulse_kr"  => "Impulse",
    # Noise
    "white"       => "WhiteNoise",
    "pink"        => "PinkNoise",
    "brown"       => "BrownNoise",
    "gray"        => "GrayNoise",
    "clip_noise"  => "ClipNoise",
    "crackle"     => "Crackle",
    "dust"        => "Dust",
    "dust2"       => "Dust2",
    "lf_noise0"   => "LFNoise0",
    "lf_noise1"   => "LFNoise1",
    "lf_noise2"   => "LFNoise2",
    # Chaos
    "lorenz"      => "LorenzL",
    "henon"       => "HenonC",
    "logistic"    => "LogisticN",
    "standard_map"=> "StandardN",
    "latoo"       => "LatoocarfianC",
    "lincong"     => "LinCongC",
    "quad"        => "QuadC",
    "fbsine"      => "FBSineC",
    "gbman"       => "GbmanC",
    "cusp"        => "CuspC",
    # LFOs (control-rate)
    "lfo"         => "SinOsc",
    "lfo_saw"     => "LFSaw",
    "lfo_tri"     => "LFTri",
    "lfo_pulse"   => "LFPulse",
    "lf_cub"      => "LFCub",
    "lf_par"      => "LFPar",
    # Ramps / lags
    "line"        => "Line",
    "x_line"      => "XLine",
    "ramp_kr"     => "Ramp",
    "lag_kr"      => "Lag",
    "lag2_kr"     => "Lag2",
    "lag3_kr"     => "Lag3",
    # Filters
    "low_pass"    => "LPF",
    "high_pass"   => "HPF",
    "band_pass"   => "BPF",
    "band_reject" => "BRF",
    "rlpf"        => "RLPF",
    "rhpf"        => "RHPF",
    "moog_ff"     => "MoogFF",
    "leak_dc"     => "LeakDC",
    "median"      => "Median",
    "slope_kr"    => "Slope",
    # Biquad
    "b_low_pass"  => "BLowPass",
    "b_high_pass" => "BHiPass",
    "b_peak_eq"   => "BPeakEQ",
    "b_low_shelf" => "BLowShelf",
    "b_high_shelf"=> "BHiShelf",
    # Delays / combs / allpass
    "delay_n"     => "DelayN",
    "delay_l"     => "DelayL",
    "delay_c"     => "DelayC",
    "comb_n"      => "CombN",
    "comb_l"      => "CombL",
    "comb_c"      => "CombC",
    "allpass_n"   => "AllpassN",
    "allpass_l"   => "AllpassL",
    "allpass_c"   => "AllpassC",
    # Reverb / decay
    "free_verb"   => "FreeVerb",
    "g_verb"      => "GVerb",
    "decay"       => "Decay",
    "decay2"      => "Decay2",
    # FX
    "chorus"      => "DelayC",      # implemented as modulated delay
    "flanger"     => "DelayC",
    "phaser"      => "Allpass",
    # Granular
    "grain_buf"   => "GrainBuf",
    "warp1"       => "Warp1",
    # Spatial
    "stereo_pan"  => "Pan2",
    "stereo_pan_lin" => "LinPan2",
    "stereo_balance" => "Balance2",
    "stereo_rotate"  => "Rotate2",
    "splay"       => "Splay",
    "mix_sigs"    => "Mix",
    # Distortion / shaping
    "tanh_drive"  => "Tanh",
    "soft_clip"   => "SoftClipper",
    "cubic"       => "CubicDistort",
    "clip"        => "Clip",
    "fold"        => "Fold",
    "wrap"        => "Wrap",
    "decimator"   => "Decimator",
    # Envelopes — point at Env.<shape> for the specific doc.
    "env_perc"    => "Env.perc",
    "env_linen"   => "Env.linen",
    "env_adsr"    => "Env.adsr",
    "env_asr"     => "Env.asr",
    "env_cutoff"  => "Env.cutoff",
    "env_sine"    => "Env.sine",
    "env_dadsr"   => "Env.dadsr",
    "env_pairs"   => "Env.pairs",
    # Triggers
    "trig_kr"     => "Trig",
    "t_delay"     => "TDelay",
    "pitch_shift" => "PitchShift",
    "freq_shift"  => "FreqShift",
    "vibrato_sig" => "Vibrato",
    # Rate converters
    "to_kr"       => "A2K",
    "to_ar"       => "K2A",
    # Buffer reads
    "play_buf"    => "PlayBuf",
    "buf_rd"      => "BufRd",
)

# ── DSL-specific docs ───────────────────────────────────────────────
# For DSL constructs that have no direct SC counterpart — wrappers
# that bake multiple UGens, value combinators, the @synth macro, etc.
const _DSL_DOCS = Dict{String,String}(
    "@synth" => "@synth :name (params...) begin <Sig pipeline> end — declares an SC SynthDef compiled from a DSL pipeline.",
    "Sig"    => "Sig(\"<raw SC code>\") — escape hatch: wraps arbitrary SC in a Sig to keep going in the DSL.",
    "chan"   => "chan(elems...) — emits an SC multichannel array `[a, b, …]` as a single Sig. Combine with `.+` for per-channel arithmetic.",
    "amp"    => "amp(x) — amplitude multiplication in a pipe: `sig |> amp(0.5)` = `sig * 0.5`.",
    "offset" => "offset(x) — additive offset in a pipe: `sig |> offset(0.1)`.",
    "abs_sig"=> "abs_sig(s) — absolute value of a Sig (`s.abs` in SC).",
    "sqrt_sig"=> "sqrt_sig(s) — square root (`s.sqrt` in SC).",
    "pow_sig" => "pow_sig(s, n) — raises a Sig to a power (`s.pow(n)` in SC).",
    "sc_arg"  => "sc_arg(x) — renders a Julia value (Sig / Symbol / Real / Array) as SC source. Used by every DSL wrapper.",
    "ugen"    => "sig |> ugen(:Name, args...; rate=\"ar\") — an SC UGen without a DSL wrapper, the signal as first argument (`ugen(:RLPF, 800, 0.3)`).",
    "shared" => "shared(x) — the signal x, read as many times as you like: every read hears the same one. Needed for a noise or a chaos you split then recombine: b = shared(white()); (b |> low_pass(400)) + (b |> high_pass(4000)).",
    "tanh_drive" => "sig |> tanh_drive(k) — soft saturation: the signal is multiplied by k then passed through tanh (`(sig * k).tanh` in SC). k = 1 rounds it off, k = 4 growls.",
    "fold2"   => "sig |> fold2(a) — symmetric wave folding: whatever exceeds ±a folds back towards the centre (`.fold2` in SC). Distortion rich in odd harmonics.",
    "clip2"   => "sig |> clip2(a) — hard symmetric clipping at ±a (`.clip2` in SC). Harsher than tanh_drive.",
    "round_q" => "sig |> round_q(q) — quantises the signal in steps of q (`.round(q)` in SC): staircase, gentle bit-crush.",
    "feedback"=> "feedback(fb -> chain) — feedback loop: `fb` is the block's output from the previous turn (LocalIn / LocalOut, one block of delay).",
    "safe"    => "sig |> safe(level=0.95) — output safety: Sanitize (NaN/inf), LeakDC, Limiter at `level`. Appended to the chain by the export.",
    "midicps" => "midicps(note) — MIDI note → frequency in Hz (`.midicps` in SC); accepts a Sig, a control or a number.",
    "cpsmidi" => "cpsmidi(freq) — frequency in Hz → MIDI note (`.cpsmidi` in SC).",
    "demand_seq" => "demand_seq([v1, v2, …]; repeats=:inf) — Demand sequence (Dseq) to be read by a Demand/Duty: values in order, looping.",
    "demand_white" => "demand_white(low, high) — Demand white noise (Dwhite): a random value between low and high on every demand.",
    "t_rand"  => "t_rand(low, high, trig) — TRand.kr: draws a random value between low and high on every trigger of `trig`.",
    "build_synth" => "build_synth(:name, sig; params, pan, auto_env, auto_gain, gate) — compiles a Sig into SC SynthDef source (what @synth does before sending).",
    "synth_source" => "synth_source(:name, sig; …) — the SC source of a synth without sending it: to read what the DSL generates.",
    "play_synth" => "play_synth(:name, sig; alias, out, …) — compiles the synth, sends it as `out` says (by default: install and play once on SC), and registers it for patterns (called by @synth).",
    "SynthOutput" => "SynthOutput(; mode, osc, audition, capture) — where play_synth sends a compiled sound: :play (install and play once), :install (define without playing), :capture (send nothing, push the drone variant into `capture`).",
    "with_synth_output" => "with_synth_output(f, out::SynthOutput) — runs f(); every @synth evaluated meanwhile, in this task or a task started inside it, sends its sound as `out` says.",
    "synth_output" => "synth_output() — the SynthOutput in force: the nearest with_synth_output, else play once on the live session.",
    "on_synth_compiled!" => "on_synth_compiled!(f) — f(name, params, alias) is called for every sound play_synth compiles (Ressac plugs the synth registry in here).",
    "drone_def_name" => "drone_def_name(:name) — the SC name of a synth's gated twin (`:name_drone`), the one a drone holds.",
    "build_drone_synth" => "build_drone_synth(:name, sig; …) — the gated variant of a synth: same chain, Env.asr on `gate`, `release` as an argument.",
    "register_synth!" => "register_synth!(entry::SynthEntry) — installs a synth in the global registry (called by @synth).",
    "env"     => "env(levels, times; curve=:lin) — builds a raw SC Env spec as a Sig. Feed it to env_gen for full control.",
    "env_gen" => "env_gen(sig, envspec; gate=1, level_scale=1, level_bias=0, time_scale=1, done_action=2) — raw EnvGen.kr wrapper, exposes every argument. Pipe: `sig |> env_gen(e)`.",
)

"""
    _livedoc_line(m)

A single-row widget showing the live doc for the word under the
cursor. Empty when no doc is found. Always rendered between footer
and logs so the user has docs at a glance.
"""
# The RessacApp path renders livedoc inline via the editor's hint strip
# and the DOC pane (see app_livedoc.jl), on top of the pure helpers
# `_word_under_cursor` + `_lookup_livedoc` defined above.
