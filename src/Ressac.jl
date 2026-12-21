"""
    Ressac

Live coding musical environment in Julia. TidalCycles-inspired DSL with a
real-time scheduler that drives SuperCollider/SuperDirt over OSC.

The full design is in `docs/journal/20260518_plan_dev.md`.
"""
module Ressac

# Module-wide Tachikoma alias, hoisted here so every file can write
# TK.CodeEditor / TK.Rect.
using Tachikoma
using Random
const TK = Tachikoma

# ─── Core domain — pure pattern types + algebra, no I/O ───────────
include("paths.jl")              # _config_dir / _cache_dir / _project_dir
module Patterns
using Random: Random
include("core_patterns.jl")      # Pattern{T}, Event{T}, query
include("core_mininotation.jl")  # the p"…" / "…" parser
include("core_combinators.jl")   # fast/slow/jux/every/sometimes/…
include("core_algebra.jl")       # stack/cat/mask
include("core_tuning.jl")        # Scale, scale_to_semitones, registry
include("core_controls.jl")      # gain/lpf/hpf/pan/n/set/pump/…
include("core_tidal.jl")         # le reste du vocabulaire Tidal (fix, bite, ur, …)
include("core_maths.jl")         # courbes, lois de probabilité, suites, hauteurs
include("mix_helpers.jl")        # duck / avoid / band / fan / declash / clashes
end # module Patterns
# Tout ce que définit `Patterns`, nommé un à un : le reste de Ressac (et les
# tests, par `Ressac.x`) les voit comme avant. `import` et pas `using` :
# d'autres couches leur ajoutent des méthodes. Liste à tenir à jour quand
# un fichier core_*.jl définit un nouveau nom : FF-SOUS-MODULES
# (test/test_architecture.jl) échoue sur un nom oublié.
import .Patterns:
    @p_str, AltNode, AtomNode, ChordNode, ControlMap, ControlPattern, DegradeNode,
    EuclidNode, Event, MNode, MToken, MWeight, ParseState, Pattern, PolyNode,
    RandomAltNode, RepeatNode, Scale, SeqNode, SessionContext, SilenceNode, SlowNode,
    _BUILTIN_12EDO_SCALES, _CHORD_TABLE, _CONTROL_STRUCT, _Catable, _CycleChain,
    _HELD_LOOKBACK, _INSTANT, _MN_PUNCT, _NOTE_BASE, _PREVIEW_KEY, _SCALES,
    _SCALE_OWNERS, _SCALE_PLAYER, _SESSION_FALLBACK, _SESSION_KEY, _SH_F64, _SH_INC,
    _SH_RAT, _SH_SEED, _SH_SYM, _SH_TUP, _SUPERDIRT_PARAM_HELPERS, _advance!,
    _alt_node, _alt_voice, _apply_control_pattern, _arg_int, _arg_num, _arg_rat,
    _arith, _arith_num, _arp_key, _arp_order, _as_bool_pattern, _as_pattern, _atom_int,
    _band_edge, _bands_overlap, _bite, _bool_steps, _build_pattern, _chain_at,
    _chord_node, _chunked, _combine, _continuous, _control_op, _control_struct,
    _ctrl_dict, _ctrl_eq, _ctrl_matches, _cycle_rand, _cycles, _duck_gain, _emit!,
    _euclidean_pulses, _event_at, _expect!, _filter_events, _held, _int,
    _lift_to_control, _live_cps, _mapvals, _mix64, _mul_speed, _nearest_onset,
    _node_span, _note_number, _num, _num_or, _num_pattern, _onset_in, _onsets_around,
    _overwrite, _parse_alt!, _parse_arg!, _parse_poly!, _parse_seq_or_chord!,
    _parse_seq_until!, _parse_unit!, _peek, _per_cycle_factor, _per_cycle_num, _pick,
    _push_step!, _rand01, _resolve_note, _resolve_value, _same_patterns,
    _scale_to_cents, _sci_exponent_end, _seq_node, _sh, _sh_elems, _sh_step, _signal,
    _slice_moved, _split_variant, _squeeze_cycle!, _squeeze_slice!, _stable_hash,
    _stack, _stochastic, _string_control_value, _struct_from_bools, _sym_num,
    _sym_word, _symbol_to_control_map, _take, _to_rat, _to_weight, _tokenize,
    _tomini_one, _truthy, _u01, _value_at, _value_to_control_map, _weighted_index,
    _when_cycle, _whole_cycle, _with_control_struct, _with_onset_rank, accelerate, add,
    almostAlways, almostNever, always, append, arp, arpeggiate, arpg, asciip, attack,
    avoid, band, bandf, bandq, begin_, bend, bernoulli, binary, binaryN, bite,
    bohlen_pierce, both, brak, brand, brandBy, cauchy, cents_to_ratio, channel, chew,
    choose, chooseBy, chop, chopp, chord_names, chunk, chunkBack, clashes, coarse,
    compress, compressRatio, compressThreshold, continued_fraction_scale, contrast,
    cosine, crush, curve, cut, cutoff, cycleChoose, declash, degrade, degradeBy,
    degree, delay, delayfeedback, delaytime, density, detune, discretise, drone, dry,
    duck, early, echo, echoWith, edo, end_, enhance, euclid, euclidFull, euclidInv,
    euclidOff, euclid_steps, every, expo, expramp, fan, fast, fastAppend, fastGap,
    fastcat, fastspread, fib, fibonacci_scale, firstOf, fit, fix, frappes, freq,
    from_cents, from_ratios, gain, gate, geom, ghost, ghostWith, golden_meantone,
    harmonics, hcutoff, hold, hpf, hresonance, hurry, hz_to_midi, ifp,
    in_preview_query, inside, irand, iter, iterBack, jux, juxBy, lastOf, late, layer,
    legato, leslie, leslierate, lesliespeed, linger, list_scales, logistic_map,
    lookup_scale, loop, loopAt, lpf, markov, mask, midi_to_hz, midinote, mono, msecs,
    mul, n, nCount, nTake, ncat, necklace, never, normal, note, nrun, nudge, octave,
    off, often, orbit, outside, overlay, palindrome, pan, pan2, panorbit, panspan,
    panwidth, parse_minino, pat, patvals, perlin, phaserdepth, phaserrate, pianoroll,
    pickF, pitch1, pitch2, pitch3, pitchwheel, ply, plyWith, poisson, press, pressBy,
    preview_query, primes_n, pump, punchcard, pure, quantise, query, ramp, rand_pat,
    randcat, randslice, range_pat, rangex, rarely, ratio_to_cents, register_scale!,
    release, resonance, rev, rolled, rolledBy, room, rot, run, runp, s, sTake, sampled,
    sampleloop, saw, scale, scale_stretch, scale_to_semitones, scan, scope, scramble,
    secs, segment, select, selectF, semitones, seq, session_context, set, sew, shape,
    shuffle, silence, sine, slice, slide, slot, slot_band, slow, slowAppend, slowcat,
    smash, smooth, someCycles, someCyclesBy, somecycles, somecyclesBy, sometimes,
    sometimesBy, sound, spaceOut, speed, speedup, spiral, splice, spread, spreadChoose,
    spreadf, spreadr, square, squeeze, squiz, stateful_pattern, stern_brocot, stitch,
    striate, striateBy, structPat, stut, stutWith, stutter, sub, substruct,
    superimpose, sustain, swing, swingBy, timeCat, toScale, tomini, transpose_cents,
    tremolodepth, tremolorate, tri, truncp, unDegradeBy, unfix, uniform, unit, up, ur,
    vibrato, vowel, walk, wchoose, wchooseBy, weave, weaveWith, wedge, when, whenT,
    whenmod, with_session_context, within, wrandcat, zoom

# ─── I/O primitives : la couche io, module Transport (A10) ────────
# `IO` est le type de Julia : le module s'appelle Transport. Il voit tout
# le domaine (Patterns) ; rien au-dessus.
module Transport
using Random: Random
import ..Patterns:
    @p_str, AltNode, AtomNode, ChordNode, ControlMap, ControlPattern, DegradeNode,
    EuclidNode, Event, MNode, MToken, MWeight, ParseState, Pattern, PolyNode,
    RandomAltNode, RepeatNode, Scale, SeqNode, SessionContext, SilenceNode, SlowNode,
    _BUILTIN_12EDO_SCALES, _CHORD_TABLE, _CONTROL_STRUCT, _Catable, _CycleChain,
    _HELD_LOOKBACK, _INSTANT, _MN_PUNCT, _NOTE_BASE, _PREVIEW_KEY, _SCALES,
    _SCALE_OWNERS, _SCALE_PLAYER, _SESSION_FALLBACK, _SESSION_KEY, _SH_F64, _SH_INC,
    _SH_RAT, _SH_SEED, _SH_SYM, _SH_TUP, _SUPERDIRT_PARAM_HELPERS, _advance!,
    _alt_node, _alt_voice, _apply_control_pattern, _arg_int, _arg_num, _arg_rat,
    _arith, _arith_num, _arp_key, _arp_order, _as_bool_pattern, _as_pattern, _atom_int,
    _band_edge, _bands_overlap, _bite, _bool_steps, _build_pattern, _chain_at,
    _chord_node, _chunked, _combine, _continuous, _control_op, _control_struct,
    _ctrl_dict, _ctrl_eq, _ctrl_matches, _cycle_rand, _cycles, _duck_gain, _emit!,
    _euclidean_pulses, _event_at, _expect!, _filter_events, _held, _int,
    _lift_to_control, _live_cps, _mapvals, _mix64, _mul_speed, _nearest_onset,
    _node_span, _note_number, _num, _num_or, _num_pattern, _onset_in, _onsets_around,
    _overwrite, _parse_alt!, _parse_arg!, _parse_poly!, _parse_seq_or_chord!,
    _parse_seq_until!, _parse_unit!, _peek, _per_cycle_factor, _per_cycle_num, _pick,
    _push_step!, _rand01, _resolve_note, _resolve_value, _same_patterns,
    _scale_to_cents, _sci_exponent_end, _seq_node, _sh, _sh_elems, _sh_step, _signal,
    _slice_moved, _split_variant, _squeeze_cycle!, _squeeze_slice!, _stable_hash,
    _stack, _stochastic, _string_control_value, _struct_from_bools, _sym_num,
    _sym_word, _symbol_to_control_map, _take, _to_rat, _to_weight, _tokenize,
    _tomini_one, _truthy, _u01, _value_at, _value_to_control_map, _weighted_index,
    _when_cycle, _whole_cycle, _with_control_struct, _with_onset_rank, accelerate, add,
    almostAlways, almostNever, always, append, arp, arpeggiate, arpg, asciip, attack,
    avoid, band, bandf, bandq, begin_, bend, bernoulli, binary, binaryN, bite,
    bohlen_pierce, both, brak, brand, brandBy, cauchy, cents_to_ratio, channel, chew,
    choose, chooseBy, chop, chopp, chord_names, chunk, chunkBack, clashes, coarse,
    compress, compressRatio, compressThreshold, continued_fraction_scale, contrast,
    cosine, crush, curve, cut, cutoff, cycleChoose, declash, degrade, degradeBy,
    degree, delay, delayfeedback, delaytime, density, detune, discretise, drone, dry,
    duck, early, echo, echoWith, edo, end_, enhance, euclid, euclidFull, euclidInv,
    euclidOff, euclid_steps, every, expo, expramp, fan, fast, fastAppend, fastGap,
    fastcat, fastspread, fib, fibonacci_scale, firstOf, fit, fix, frappes, freq,
    from_cents, from_ratios, gain, gate, geom, ghost, ghostWith, golden_meantone,
    harmonics, hcutoff, hold, hpf, hresonance, hurry, hz_to_midi, ifp,
    in_preview_query, inside, irand, iter, iterBack, jux, juxBy, lastOf, late, layer,
    legato, leslie, leslierate, lesliespeed, linger, list_scales, logistic_map,
    lookup_scale, loop, loopAt, lpf, markov, mask, midi_to_hz, midinote, mono, msecs,
    mul, n, nCount, nTake, ncat, necklace, never, normal, note, nrun, nudge, octave,
    off, often, orbit, outside, overlay, palindrome, pan, pan2, panorbit, panspan,
    panwidth, parse_minino, pat, patvals, perlin, phaserdepth, phaserrate, pianoroll,
    pickF, pitch1, pitch2, pitch3, pitchwheel, ply, plyWith, poisson, press, pressBy,
    preview_query, primes_n, pump, punchcard, pure, quantise, query, ramp, rand_pat,
    randcat, randslice, range_pat, rangex, rarely, ratio_to_cents, register_scale!,
    release, resonance, rev, rolled, rolledBy, room, rot, run, runp, s, sTake, sampled,
    sampleloop, saw, scale, scale_stretch, scale_to_semitones, scan, scope, scramble,
    secs, segment, select, selectF, semitones, seq, session_context, set, sew, shape,
    shuffle, silence, sine, slice, slide, slot, slot_band, slow, slowAppend, slowcat,
    smash, smooth, someCycles, someCyclesBy, somecycles, somecyclesBy, sometimes,
    sometimesBy, sound, spaceOut, speed, speedup, spiral, splice, spread, spreadChoose,
    spreadf, spreadr, square, squeeze, squiz, stateful_pattern, stern_brocot, stitch,
    striate, striateBy, structPat, stut, stutWith, stutter, sub, substruct,
    superimpose, sustain, swing, swingBy, timeCat, toScale, tomini, transpose_cents,
    tremolodepth, tremolorate, tri, truncp, unDegradeBy, unfix, uniform, unit, up, ur,
    vibrato, vowel, walk, wchoose, wchooseBy, weave, weaveWith, wedge, when, whenT,
    whenmod, with_session_context, within, wrandcat, zoom
include("io_notices.jl")         # threads de fond → journal de l'app
include("io_osc.jl")             # OSC wire format (encode/decode)
include("io_scheduler.jl")       # real-time loop + locked snapshots
include("io_scope.jl")           # écoute OSC 57121 : scope, mètres, réponses SC,
                                 # external OSC triggers
end # module Transport
# Ce que Transport définit (pas ce qu'il reprend de Patterns), nommé un à
# un comme pour Patterns ; FF-SOUS-MODULES vérifie que rien ne manque.
import .Transport:
    AudioIn, DEFAULT_SCHEDULER_HOOKS, NTP_UNIX_OFFSET, OSCBundle, OSCClient,
    OSCMessage, OrbitMeters, SCOPE_STATE, Scheduler, SchedulerHooks, ScopeFrame,
    ScopeState, _APP_SPECTROGRAM_HISTORY, _BUNDLE_HEADER, _CATCHUP_MAX, _CPS_MAX,
    _FAULT_QUEUE, _LIVE_SCHEDULER, _NOTICE_LOCK, _NOTICE_MAX, _NOTICE_QUEUE,
    _OSC_AD_HOC_HANDLERS, _OSC_AD_HOC_LOCK, _PEAK_HOLD_SEC, _SCOPE_CYCLE_ORDER,
    _SCOPE_LISTENER_ERROR, _SCOPE_LISTENER_RUNNING, _SCOPE_LISTENER_SOCKET,
    _SCOPE_LISTENER_TASK, _SCOPE_LISTEN_PORT, _SCOPE_RESERVOIR_CAPACITY, _SC_LAST_PING,
    _SC_LAST_SEEN, _SC_PING_EVERY, _SC_SILENT_AFTER, _SPECTROGRAM_LOCK,
    _app_scope_listener_loop, _app_scope_set!, _check_cps, _drain_faults!,
    _drain_notices!, _ensure_app_scope_listener!, _evict_faulty_slot!, _fire_observers,
    _force_directed_layout, _handle_audio_in!, _handle_external_set!,
    _handle_external_trigger!, _handle_orbit_rms!, _handle_synth_error!,
    _inject_orbit!, _notify!, _notify_fault!, _ntp_timestamp, _orbit_for_slot,
    _orbit_peak, _orbit_rms, _orbit_with, _osc_blob, _osc_closed, _osc_reply_handler,
    _osc_string, _read_arg!, _read_osc_string!, _release_observers, _route_unwired,
    _sc_ping!, _sc_state, _scope_publish!, _session_of, _set_observer, _ship_slot!,
    _spectrogram_push!, _spectrogram_snapshot, _step!, _stop_app_scope_listener!,
    _tick!, _typecode, _typetag, _write_arg!, audio_in, audio_in_level, decode_message,
    decode_packet, encode, fired_snapshot, hush!, live_scheduler, live_send,
    on_scheduler_fire!, on_slot_release!, orbit_meters, osc_reply_handler!,
    osc_reply_handler_remove!, pattern_get, pattern_keys, pattern_snapshot, play_now!,
    reset_orbit_meters!, schedule_pattern!, scope_frame, scope_type, scope_type!,
    send_osc, set_audio_in!, set_cps!, set_pattern!, set_scheduler_route!, start!,
    step_to!, stop!, unset_pattern!

# ─── Shared TUI helpers (used by autocomplete + modals + app) ─────
include("editor_fuzzy.jl")       # _fuzzy_score, _fuzzy_rank (complétion)
include("keymap.jl")             # registre de bindings (pur) — barre, aide, which-key

# ─── La couche synth, module Synth (A10) : DSL de synthèse, génome, GA ───
# Elle voit Patterns, Transport et les chemins de la racine ; rien au-dessus.
module Synth
using Random: Random, AbstractRNG
import ..Patterns:
    @p_str, AltNode, AtomNode, ChordNode, ControlMap, ControlPattern, DegradeNode,
    EuclidNode, Event, MNode, MToken, MWeight, ParseState, Pattern, PolyNode,
    RandomAltNode, RepeatNode, Scale, SeqNode, SessionContext, SilenceNode, SlowNode,
    _BUILTIN_12EDO_SCALES, _CHORD_TABLE, _CONTROL_STRUCT, _Catable, _CycleChain,
    _HELD_LOOKBACK, _INSTANT, _MN_PUNCT, _NOTE_BASE, _PREVIEW_KEY, _SCALES,
    _SCALE_OWNERS, _SCALE_PLAYER, _SESSION_FALLBACK, _SESSION_KEY, _SH_F64, _SH_INC,
    _SH_RAT, _SH_SEED, _SH_SYM, _SH_TUP, _SUPERDIRT_PARAM_HELPERS, _advance!,
    _alt_node, _alt_voice, _apply_control_pattern, _arg_int, _arg_num, _arg_rat,
    _arith, _arith_num, _arp_key, _arp_order, _as_bool_pattern, _as_pattern, _atom_int,
    _band_edge, _bands_overlap, _bite, _bool_steps, _build_pattern, _chain_at,
    _chord_node, _chunked, _combine, _continuous, _control_op, _control_struct,
    _ctrl_dict, _ctrl_eq, _ctrl_matches, _cycle_rand, _cycles, _duck_gain, _emit!,
    _euclidean_pulses, _event_at, _expect!, _filter_events, _held, _int,
    _lift_to_control, _live_cps, _mapvals, _mix64, _mul_speed, _nearest_onset,
    _node_span, _note_number, _num, _num_or, _num_pattern, _onset_in, _onsets_around,
    _overwrite, _parse_alt!, _parse_arg!, _parse_poly!, _parse_seq_or_chord!,
    _parse_seq_until!, _parse_unit!, _peek, _per_cycle_factor, _per_cycle_num, _pick,
    _push_step!, _rand01, _resolve_note, _resolve_value, _same_patterns,
    _scale_to_cents, _sci_exponent_end, _seq_node, _sh, _sh_elems, _sh_step, _signal,
    _slice_moved, _split_variant, _squeeze_cycle!, _squeeze_slice!, _stable_hash,
    _stack, _stochastic, _string_control_value, _struct_from_bools, _sym_num,
    _sym_word, _symbol_to_control_map, _take, _to_rat, _to_weight, _tokenize,
    _tomini_one, _truthy, _u01, _value_at, _value_to_control_map, _weighted_index,
    _when_cycle, _whole_cycle, _with_control_struct, _with_onset_rank, accelerate, add,
    almostAlways, almostNever, always, append, arp, arpeggiate, arpg, asciip, attack,
    avoid, band, bandf, bandq, begin_, bend, bernoulli, binary, binaryN, bite,
    bohlen_pierce, both, brak, brand, brandBy, cauchy, cents_to_ratio, channel, chew,
    choose, chooseBy, chop, chopp, chord_names, chunk, chunkBack, clashes, coarse,
    compress, compressRatio, compressThreshold, continued_fraction_scale, contrast,
    cosine, crush, curve, cut, cutoff, cycleChoose, declash, degrade, degradeBy,
    degree, delay, delayfeedback, delaytime, density, detune, discretise, drone, dry,
    duck, early, echo, echoWith, edo, end_, enhance, euclid, euclidFull, euclidInv,
    euclidOff, euclid_steps, every, expo, expramp, fan, fast, fastAppend, fastGap,
    fastcat, fastspread, fib, fibonacci_scale, firstOf, fit, fix, frappes, freq,
    from_cents, from_ratios, gain, gate, geom, ghost, ghostWith, golden_meantone,
    harmonics, hcutoff, hold, hpf, hresonance, hurry, hz_to_midi, ifp,
    in_preview_query, inside, irand, iter, iterBack, jux, juxBy, lastOf, late, layer,
    legato, leslie, leslierate, lesliespeed, linger, list_scales, logistic_map,
    lookup_scale, loop, loopAt, lpf, markov, mask, midi_to_hz, midinote, mono, msecs,
    mul, n, nCount, nTake, ncat, necklace, never, normal, note, nrun, nudge, octave,
    off, often, orbit, outside, overlay, palindrome, pan, pan2, panorbit, panspan,
    panwidth, parse_minino, pat, patvals, perlin, phaserdepth, phaserrate, pianoroll,
    pickF, pitch1, pitch2, pitch3, pitchwheel, ply, plyWith, poisson, press, pressBy,
    preview_query, primes_n, pump, punchcard, pure, quantise, query, ramp, rand_pat,
    randcat, randslice, range_pat, rangex, rarely, ratio_to_cents, register_scale!,
    release, resonance, rev, rolled, rolledBy, room, rot, run, runp, s, sTake, sampled,
    sampleloop, saw, scale, scale_stretch, scale_to_semitones, scan, scope, scramble,
    secs, segment, select, selectF, semitones, seq, session_context, set, sew, shape,
    shuffle, silence, sine, slice, slide, slot, slot_band, slow, slowAppend, slowcat,
    smash, smooth, someCycles, someCyclesBy, somecycles, somecyclesBy, sometimes,
    sometimesBy, sound, spaceOut, speed, speedup, spiral, splice, spread, spreadChoose,
    spreadf, spreadr, square, squeeze, squiz, stateful_pattern, stern_brocot, stitch,
    striate, striateBy, structPat, stut, stutWith, stutter, sub, substruct,
    superimpose, sustain, swing, swingBy, timeCat, toScale, tomini, transpose_cents,
    tremolodepth, tremolorate, tri, truncp, unDegradeBy, unfix, uniform, unit, up, ur,
    vibrato, vowel, walk, wchoose, wchooseBy, weave, weaveWith, wedge, when, whenT,
    whenmod, with_session_context, within, wrandcat, zoom
import ..Transport:
    AudioIn, DEFAULT_SCHEDULER_HOOKS, NTP_UNIX_OFFSET, OSCBundle, OSCClient,
    OSCMessage, OrbitMeters, SCOPE_STATE, Scheduler, SchedulerHooks, ScopeFrame,
    ScopeState, _APP_SPECTROGRAM_HISTORY, _BUNDLE_HEADER, _CATCHUP_MAX, _CPS_MAX,
    _FAULT_QUEUE, _LIVE_SCHEDULER, _NOTICE_LOCK, _NOTICE_MAX, _NOTICE_QUEUE,
    _OSC_AD_HOC_HANDLERS, _OSC_AD_HOC_LOCK, _PEAK_HOLD_SEC, _SCOPE_CYCLE_ORDER,
    _SCOPE_LISTENER_ERROR, _SCOPE_LISTENER_RUNNING, _SCOPE_LISTENER_SOCKET,
    _SCOPE_LISTENER_TASK, _SCOPE_LISTEN_PORT, _SCOPE_RESERVOIR_CAPACITY, _SC_LAST_PING,
    _SC_LAST_SEEN, _SC_PING_EVERY, _SC_SILENT_AFTER, _SPECTROGRAM_LOCK,
    _app_scope_listener_loop, _app_scope_set!, _check_cps, _drain_faults!,
    _drain_notices!, _ensure_app_scope_listener!, _evict_faulty_slot!, _fire_observers,
    _force_directed_layout, _handle_audio_in!, _handle_external_set!,
    _handle_external_trigger!, _handle_orbit_rms!, _handle_synth_error!,
    _inject_orbit!, _notify!, _notify_fault!, _ntp_timestamp, _orbit_for_slot,
    _orbit_peak, _orbit_rms, _orbit_with, _osc_blob, _osc_closed, _osc_reply_handler,
    _osc_string, _read_arg!, _read_osc_string!, _release_observers, _route_unwired,
    _sc_ping!, _sc_state, _scope_publish!, _session_of, _set_observer, _ship_slot!,
    _spectrogram_push!, _spectrogram_snapshot, _step!, _stop_app_scope_listener!,
    _tick!, _typecode, _typetag, _write_arg!, audio_in, audio_in_level, decode_message,
    decode_packet, encode, fired_snapshot, hush!, live_scheduler, live_send,
    on_scheduler_fire!, on_slot_release!, orbit_meters, osc_reply_handler!,
    osc_reply_handler_remove!, pattern_get, pattern_keys, pattern_snapshot, play_now!,
    reset_orbit_meters!, schedule_pattern!, scope_frame, scope_type, scope_type!,
    send_osc, set_audio_in!, set_cps!, set_pattern!, set_scheduler_route!, start!,
    step_to!, stop!, unset_pattern!
import ..Ressac: _project_dir, SYNTH_SEEDS_PLUGIN
include("synth_dsl.jl")          # SynthDSL: @synth, Sig, every ugen wrapper
include("synth_library.jl")      # _SYNTH_LIBRARY entries (uses SynthDSL)
include("synth_drone.jl")        # drones : registre + OSC start/set/stop
include("genome.jl")             # Genome DAG + UGenSpec catalog
include("genome_validity.jl")    # validate + repair!
include("genome_render.jl")      # render_synthdef + render_dsl
include("nrt_analysis.jl")       # offline acoustic descriptors (headless NRT)
include("synth_roles.jl")        # usage roles (bass/kick/…) + role_fit targeting
include("sc_expr_parse.jl")      # expression SC → Genome (inverse de genome_render)
include("genome_prune.jl")       # élagage : indices statiques + impact mesuré par nœud
include("synth_explainer.jl")    # deterministic "why does it sound like that"
include("genome_archetypes.jl")  # serialization + seed archetypes
include("genome_operators.jl")   # mutation + crossover operators
include("genome_moves.jl")       # good moves + directional guidance
include("ga_engine.jl")          # Population + breeding-pool next_generation
include("ga_targeting.jl")       # big-pool → top-k harvest (role-driven)
include("ga_analysis.jl")        # genetic distance, clustering, gene distribution
include("synth_audition.jl")     # GA explorer — audition harness (OSC)
include("genome_edit.jl")        # retirer un nœud (court-circuit), greffer un modulateur
include("sc_synthdef.jl")        # SynthDef SC écrit à la main → DSL (:todsl)
end # module Synth
# Ce que Synth définit lui-même, nommé un à un (FF-SOUS-MODULES).
import .Synth:
    ANALYSIS_CHANNELS, Arg, AuditionState, CONTROL_EDIT_ORDER, Candidate, ConstArg,
    ControlRef, DESCRIPTORS, Drone, GA_STRATEGIES, GOOD_MOVES, GUIDANCE_DIRS,
    GUIDANCE_ORDER, Genome, LitArg, N_ANALYSIS_CHANNELS, N_DESCRIPTORS, NodeRef,
    Population, ROLES, ROLE_ORDER, Role, ScParseError, SlotSpec, SynthComponent,
    SynthDSL, UGEN_CATALOG, UGenNode, UGenSpec, _ARCHETYPES, _CHAOS_UGENS,
    _DEFAULT_ENERGY_TARGET, _DEFAULT_STIFFNESS, _DRONES, _DRONES_LOCK, _DRONE_CLOCK,
    _DRONE_TRAIL, _DSL_ENV_FNS, _DSL_ENV_KWS, _DSL_SOURCES, _DSL_STAGES, _EFFECT_UGENS,
    _GA_HELD_NAME, _GA_LEVEL_LOCK, _GA_SLOT_LEVEL, _GA_SLOT_MEASURED,
    _GENOME_COMMENT_PREFIX, _GOOD_MOVE_FNS, _GROW_OPS, _NEUTRAL_OPS, _NOT_FOR_MUTATION,
    _NRT_ALLOWED, _NRT_GAP, _NRT_SCRIPT_HEAD, _NRT_SCRIPT_TAIL, _NRT_SR, _NRT_TIMEOUT,
    _NRT_WINDOW, _OSCILLATORS, _PARAM_OPS, _PRUNE_ANALYZE, _PRUNE_OPS,
    _QD_NICHE_THRESHOLD, _RATE_SUFFIX, _RESONATOR_UGENS, _ROLE_BASELINE, _ROLE_COST,
    _SATURATIONS, _SATURATION_UGENS, _SCLANG_BIN, _SC_BINOPS, _SC_LITERALS,
    _SC_METHOD_UGENS, _SC_UNIPOLAR, _SLOT_DESC, _STOCHASTIC, _STRUCT_OPS,
    _SYNTH_LIBRARY, _ScParser, _SynthLibEntry, _UGEN_COST, _UGEN_DESC, _WEIGHT_MAX,
    _acoustic_cues, _apply_global_chaos!, _apply_structural_op!, _apply_synth_params!,
    _arch_drone_grave, _arch_fm_bell, _arch_noise_perc, _arch_pluck, _arg_noderef_ids,
    _audio_input_slot, _bo_taste, _break_cycles!, _build_audio_script,
    _build_nrt_script, _bump_weight!, _bypass_input_slot, _chaos_next, _chaos_on,
    _chaos_span, _chaos_step!, _coerce_audio, _collect_subtree, _const_slots,
    _const_val, _consumed_as, _copy_genome, _count_phrase, _current_target,
    _descr_dist, _descr_distance, _descr_store, _descriptors_from_window, _deser_arg,
    _drone_flag, _drone_kv, _drone_mirror!, _drone_put!, _drone_slot_release!,
    _drone_slots_release!, _drone_touch!, _dsl_arg, _dsl_audio_head, _dsl_body_lines,
    _dsl_call_args, _dsl_chan, _dsl_entry, _dsl_eval_body, _dsl_input_slot,
    _dsl_is_compound, _dsl_klang, _dsl_literal, _dsl_node_expr, _dsl_node_ref,
    _dsl_refcounts, _dsl_split_pipes, _dsl_wrap_pipes, _eff, _emit_arg, _emit_node,
    _emit_special, _envgen_frees, _envgen_plain, _essential_nodes, _explain_fmt,
    _featdist, _fmt_const, _fmt_short, _format_params, _func_role, _genome_ugen_counts,
    _handle_synth_level!, _has_cycle, _has_feedback, _has_multichannel, _input_slot,
    _install_builtin_ugens!, _install_roles!, _is_audio_expr, _is_binop_node,
    _is_classcall_node, _is_method_node, _is_raw_synthdef, _is_signalish,
    _is_structural_node, _main_input, _main_path, _medoid, _merge_identical_nodes!,
    _minmax_norm, _modulations, _mutate, _new_cid!, _new_node_from_spec!,
    _nextgen_bayesian!, _nextgen_breeding!, _nextgen_champion!, _nextgen_explore!,
    _nextgen_novelty!, _nextgen_quality_diversity!, _nextgen_tournament!,
    _nextgen_weighted!, _node_is_audio, _nrt_slot_dt, _nudge_cutoff!, _pick_node,
    _prune_unreachable!, _qd_niche_target!, _qd_update_archive!,
    _reachable_from_output, _read_wav_f32, _record!, _ref_id, _remap_args,
    _remove_a_shaper!, _reset_slot_levels!, _role_has_signal, _role_term, _run_sclang,
    _safe_mean, _safe_signal_expr, _safety_chain, _sc_args!, _sc_array!, _sc_binary,
    _sc_binop_at, _sc_block_body, _sc_call_block, _sc_call_node, _sc_class!, _sc_const,
    _sc_eat!, _sc_expect!, _sc_expr!, _sc_fail, _sc_fill, _sc_ident!, _sc_ident_char,
    _sc_inline_vars, _sc_is_block, _sc_is_unipolar, _sc_method, _sc_mixdown,
    _sc_negate, _sc_number!, _sc_peek, _sc_postfix!, _sc_primary!, _sc_range,
    _sc_rate_of, _sc_skip_ws!, _sc_split_statements, _sc_split_top, _sc_stray_block,
    _sc_ugen_name, _sc_unary!, _sclang_available, _ser_arg, _side_branches,
    _signal_slot_edges, _slot_const, _slot_index, _slot_levels, _sources, _spawn!,
    _structural_cues, _subtree_ids, _synth_body, _target_from_phase, _topo_order,
    _tournament_pick, _trim_defaults, _ugen_phrase, _unwrap_inner_safety!,
    _unwrap_safety, _update_hall!, _voices_and_fm, _weighted_pick, _without_node,
    _wrap_output!, add_node!, all_seeds, analyze_genomes, apply_good_move!,
    apply_guidance!, archetype, archetype_names, as_dsl, audition_hold!,
    audition_play!, audition_stop!, catalog_by_role, cluster_descriptors,
    cluster_population, cluster_representatives, control, crossover, cycle_role,
    decompose, default_controls, delete_node!, deserialize_genome, devalue!, dir_aigu!,
    dir_brillant!, dir_clair!, dir_grave!, dir_sature!, dir_sombre!, diverge!,
    drone_driven, drone_get, drone_list, drone_params, drone_running, drone_set!,
    drone_start!, drone_stop!, drone_stop_all!, effective_role, enqueue_generation!,
    explain_genome, explain_synth_file, favor!, gene_distribution, generate_pool,
    genome_comment, genome_distance, genome_energy, genome_feature_vec,
    genome_from_dsl, genome_from_sc, genome_from_text, genome_is_audible, graft_mod!,
    harvest_topk!, init_population, lineage_chain, load_seeds, measure_impacts,
    move_add_filter!, move_add_reverb!, move_add_saturation!, move_add_tremolo!,
    move_detune_layer!, move_sub_octave!, mutate, next_generation!, node, node_cost,
    op_add_feedback!, op_change_rate!, op_duplicate_subgraph!, op_graft_mod!,
    op_insert_node!, op_perturb_const!, op_perturb_control!, op_remove_node!,
    op_rewire!, op_swap_ugen!, parse_dsl_synth, parse_sc_expr, parse_synthdef, prune!,
    prune_report_lines, rank_topk, refine_role, register_role!, register_ugen!,
    render_analysis_synthdef, render_audio_synthdef, render_dsl, render_genome_audio,
    render_synthdef, repair!, repair_audible!, replace_synth_block, role, role_fit,
    save_seed, seed_dir, serialize_genome, static_prune!, static_prune_hints,
    subgenome, synthdef_to_dsl, synthdef_to_dsl_reason, tag_example!, tune_generation!,
    ugen_spec, validate
# Ce que le DSL exporte (saw, rlpf, @synth, on_synth_compiled!…), comme
# avant quand synth_library.jl faisait `using .SynthDSL` à la racine.
using .SynthDSL

# ─── La couche plugin, module Plugins (A10) : registres, chargement, routage ───
# Elle voit Patterns, Transport, Synth (et le DSL) et les chemins de la racine.
module Plugins
using Random: Random
import ..Patterns:
    @p_str, AltNode, AtomNode, ChordNode, ControlMap, ControlPattern, DegradeNode,
    EuclidNode, Event, MNode, MToken, MWeight, ParseState, Pattern, PolyNode,
    RandomAltNode, RepeatNode, Scale, SeqNode, SessionContext, SilenceNode, SlowNode,
    _BUILTIN_12EDO_SCALES, _CHORD_TABLE, _CONTROL_STRUCT, _Catable, _CycleChain,
    _HELD_LOOKBACK, _INSTANT, _MN_PUNCT, _NOTE_BASE, _PREVIEW_KEY, _SCALES,
    _SCALE_OWNERS, _SCALE_PLAYER, _SESSION_FALLBACK, _SESSION_KEY, _SH_F64, _SH_INC,
    _SH_RAT, _SH_SEED, _SH_SYM, _SH_TUP, _SUPERDIRT_PARAM_HELPERS, _advance!,
    _alt_node, _alt_voice, _apply_control_pattern, _arg_int, _arg_num, _arg_rat,
    _arith, _arith_num, _arp_key, _arp_order, _as_bool_pattern, _as_pattern, _atom_int,
    _band_edge, _bands_overlap, _bite, _bool_steps, _build_pattern, _chain_at,
    _chord_node, _chunked, _combine, _continuous, _control_op, _control_struct,
    _ctrl_dict, _ctrl_eq, _ctrl_matches, _cycle_rand, _cycles, _duck_gain, _emit!,
    _euclidean_pulses, _event_at, _expect!, _filter_events, _held, _int,
    _lift_to_control, _live_cps, _mapvals, _mix64, _mul_speed, _nearest_onset,
    _node_span, _note_number, _num, _num_or, _num_pattern, _onset_in, _onsets_around,
    _overwrite, _parse_alt!, _parse_arg!, _parse_poly!, _parse_seq_or_chord!,
    _parse_seq_until!, _parse_unit!, _peek, _per_cycle_factor, _per_cycle_num, _pick,
    _push_step!, _rand01, _resolve_note, _resolve_value, _same_patterns,
    _scale_to_cents, _sci_exponent_end, _seq_node, _sh, _sh_elems, _sh_step, _signal,
    _slice_moved, _split_variant, _squeeze_cycle!, _squeeze_slice!, _stable_hash,
    _stack, _stochastic, _string_control_value, _struct_from_bools, _sym_num,
    _sym_word, _symbol_to_control_map, _take, _to_rat, _to_weight, _tokenize,
    _tomini_one, _truthy, _u01, _value_at, _value_to_control_map, _weighted_index,
    _when_cycle, _whole_cycle, _with_control_struct, _with_onset_rank, accelerate, add,
    almostAlways, almostNever, always, append, arp, arpeggiate, arpg, asciip, attack,
    avoid, band, bandf, bandq, begin_, bend, bernoulli, binary, binaryN, bite,
    bohlen_pierce, both, brak, brand, brandBy, cauchy, cents_to_ratio, channel, chew,
    choose, chooseBy, chop, chopp, chord_names, chunk, chunkBack, clashes, coarse,
    compress, compressRatio, compressThreshold, continued_fraction_scale, contrast,
    cosine, crush, curve, cut, cutoff, cycleChoose, declash, degrade, degradeBy,
    degree, delay, delayfeedback, delaytime, density, detune, discretise, drone, dry,
    duck, early, echo, echoWith, edo, end_, enhance, euclid, euclidFull, euclidInv,
    euclidOff, euclid_steps, every, expo, expramp, fan, fast, fastAppend, fastGap,
    fastcat, fastspread, fib, fibonacci_scale, firstOf, fit, fix, frappes, freq,
    from_cents, from_ratios, gain, gate, geom, ghost, ghostWith, golden_meantone,
    harmonics, hcutoff, hold, hpf, hresonance, hurry, hz_to_midi, ifp,
    in_preview_query, inside, irand, iter, iterBack, jux, juxBy, lastOf, late, layer,
    legato, leslie, leslierate, lesliespeed, linger, list_scales, logistic_map,
    lookup_scale, loop, loopAt, lpf, markov, mask, midi_to_hz, midinote, mono, msecs,
    mul, n, nCount, nTake, ncat, necklace, never, normal, note, nrun, nudge, octave,
    off, often, orbit, outside, overlay, palindrome, pan, pan2, panorbit, panspan,
    panwidth, parse_minino, pat, patvals, perlin, phaserdepth, phaserrate, pianoroll,
    pickF, pitch1, pitch2, pitch3, pitchwheel, ply, plyWith, poisson, press, pressBy,
    preview_query, primes_n, pump, punchcard, pure, quantise, query, ramp, rand_pat,
    randcat, randslice, range_pat, rangex, rarely, ratio_to_cents, register_scale!,
    release, resonance, rev, rolled, rolledBy, room, rot, run, runp, s, sTake, sampled,
    sampleloop, saw, scale, scale_stretch, scale_to_semitones, scan, scope, scramble,
    secs, segment, select, selectF, semitones, seq, session_context, set, sew, shape,
    shuffle, silence, sine, slice, slide, slot, slot_band, slow, slowAppend, slowcat,
    smash, smooth, someCycles, someCyclesBy, somecycles, somecyclesBy, sometimes,
    sometimesBy, sound, spaceOut, speed, speedup, spiral, splice, spread, spreadChoose,
    spreadf, spreadr, square, squeeze, squiz, stateful_pattern, stern_brocot, stitch,
    striate, striateBy, structPat, stut, stutWith, stutter, sub, substruct,
    superimpose, sustain, swing, swingBy, timeCat, toScale, tomini, transpose_cents,
    tremolodepth, tremolorate, tri, truncp, unDegradeBy, unfix, uniform, unit, up, ur,
    vibrato, vowel, walk, wchoose, wchooseBy, weave, weaveWith, wedge, when, whenT,
    whenmod, with_session_context, within, wrandcat, zoom
import ..Transport:
    AudioIn, DEFAULT_SCHEDULER_HOOKS, NTP_UNIX_OFFSET, OSCBundle, OSCClient,
    OSCMessage, OrbitMeters, SCOPE_STATE, Scheduler, SchedulerHooks, ScopeFrame,
    ScopeState, _APP_SPECTROGRAM_HISTORY, _BUNDLE_HEADER, _CATCHUP_MAX, _CPS_MAX,
    _FAULT_QUEUE, _LIVE_SCHEDULER, _NOTICE_LOCK, _NOTICE_MAX, _NOTICE_QUEUE,
    _OSC_AD_HOC_HANDLERS, _OSC_AD_HOC_LOCK, _PEAK_HOLD_SEC, _SCOPE_CYCLE_ORDER,
    _SCOPE_LISTENER_ERROR, _SCOPE_LISTENER_RUNNING, _SCOPE_LISTENER_SOCKET,
    _SCOPE_LISTENER_TASK, _SCOPE_LISTEN_PORT, _SCOPE_RESERVOIR_CAPACITY, _SC_LAST_PING,
    _SC_LAST_SEEN, _SC_PING_EVERY, _SC_SILENT_AFTER, _SPECTROGRAM_LOCK,
    _app_scope_listener_loop, _app_scope_set!, _check_cps, _drain_faults!,
    _drain_notices!, _ensure_app_scope_listener!, _evict_faulty_slot!, _fire_observers,
    _force_directed_layout, _handle_audio_in!, _handle_external_set!,
    _handle_external_trigger!, _handle_orbit_rms!, _handle_synth_error!,
    _inject_orbit!, _notify!, _notify_fault!, _ntp_timestamp, _orbit_for_slot,
    _orbit_peak, _orbit_rms, _orbit_with, _osc_blob, _osc_closed, _osc_reply_handler,
    _osc_string, _read_arg!, _read_osc_string!, _release_observers, _route_unwired,
    _sc_ping!, _sc_state, _scope_publish!, _session_of, _set_observer, _ship_slot!,
    _spectrogram_push!, _spectrogram_snapshot, _step!, _stop_app_scope_listener!,
    _tick!, _typecode, _typetag, _write_arg!, audio_in, audio_in_level, decode_message,
    decode_packet, encode, fired_snapshot, hush!, live_scheduler, live_send,
    on_scheduler_fire!, on_slot_release!, orbit_meters, osc_reply_handler!,
    osc_reply_handler_remove!, pattern_get, pattern_keys, pattern_snapshot, play_now!,
    reset_orbit_meters!, schedule_pattern!, scope_frame, scope_type, scope_type!,
    send_osc, set_audio_in!, set_cps!, set_pattern!, set_scheduler_route!, start!,
    step_to!, stop!, unset_pattern!
import ..Synth:
    ANALYSIS_CHANNELS, Arg, AuditionState, CONTROL_EDIT_ORDER, Candidate, ConstArg,
    ControlRef, DESCRIPTORS, Drone, GA_STRATEGIES, GOOD_MOVES, GUIDANCE_DIRS,
    GUIDANCE_ORDER, Genome, LitArg, N_ANALYSIS_CHANNELS, N_DESCRIPTORS, NodeRef,
    Population, ROLES, ROLE_ORDER, Role, ScParseError, SlotSpec, SynthComponent,
    SynthDSL, UGEN_CATALOG, UGenNode, UGenSpec, _ARCHETYPES, _CHAOS_UGENS,
    _DEFAULT_ENERGY_TARGET, _DEFAULT_STIFFNESS, _DRONES, _DRONES_LOCK, _DRONE_CLOCK,
    _DRONE_TRAIL, _DSL_ENV_FNS, _DSL_ENV_KWS, _DSL_SOURCES, _DSL_STAGES, _EFFECT_UGENS,
    _GA_HELD_NAME, _GA_LEVEL_LOCK, _GA_SLOT_LEVEL, _GA_SLOT_MEASURED,
    _GENOME_COMMENT_PREFIX, _GOOD_MOVE_FNS, _GROW_OPS, _NEUTRAL_OPS, _NOT_FOR_MUTATION,
    _NRT_ALLOWED, _NRT_GAP, _NRT_SCRIPT_HEAD, _NRT_SCRIPT_TAIL, _NRT_SR, _NRT_TIMEOUT,
    _NRT_WINDOW, _OSCILLATORS, _PARAM_OPS, _PRUNE_ANALYZE, _PRUNE_OPS,
    _QD_NICHE_THRESHOLD, _RATE_SUFFIX, _RESONATOR_UGENS, _ROLE_BASELINE, _ROLE_COST,
    _SATURATIONS, _SATURATION_UGENS, _SCLANG_BIN, _SC_BINOPS, _SC_LITERALS,
    _SC_METHOD_UGENS, _SC_UNIPOLAR, _SLOT_DESC, _STOCHASTIC, _STRUCT_OPS,
    _SYNTH_LIBRARY, _ScParser, _SynthLibEntry, _UGEN_COST, _UGEN_DESC, _WEIGHT_MAX,
    _acoustic_cues, _apply_global_chaos!, _apply_structural_op!, _apply_synth_params!,
    _arch_drone_grave, _arch_fm_bell, _arch_noise_perc, _arch_pluck, _arg_noderef_ids,
    _audio_input_slot, _bo_taste, _break_cycles!, _build_audio_script,
    _build_nrt_script, _bump_weight!, _bypass_input_slot, _chaos_next, _chaos_on,
    _chaos_span, _chaos_step!, _coerce_audio, _collect_subtree, _const_slots,
    _const_val, _consumed_as, _copy_genome, _count_phrase, _current_target,
    _descr_dist, _descr_distance, _descr_store, _descriptors_from_window, _deser_arg,
    _drone_flag, _drone_kv, _drone_mirror!, _drone_put!, _drone_slot_release!,
    _drone_slots_release!, _drone_touch!, _dsl_arg, _dsl_audio_head, _dsl_body_lines,
    _dsl_call_args, _dsl_chan, _dsl_entry, _dsl_eval_body, _dsl_input_slot,
    _dsl_is_compound, _dsl_klang, _dsl_literal, _dsl_node_expr, _dsl_node_ref,
    _dsl_refcounts, _dsl_split_pipes, _dsl_wrap_pipes, _eff, _emit_arg, _emit_node,
    _emit_special, _envgen_frees, _envgen_plain, _essential_nodes, _explain_fmt,
    _featdist, _fmt_const, _fmt_short, _format_params, _func_role, _genome_ugen_counts,
    _handle_synth_level!, _has_cycle, _has_feedback, _has_multichannel, _input_slot,
    _install_builtin_ugens!, _install_roles!, _is_audio_expr, _is_binop_node,
    _is_classcall_node, _is_method_node, _is_raw_synthdef, _is_signalish,
    _is_structural_node, _main_input, _main_path, _medoid, _merge_identical_nodes!,
    _minmax_norm, _modulations, _mutate, _new_cid!, _new_node_from_spec!,
    _nextgen_bayesian!, _nextgen_breeding!, _nextgen_champion!, _nextgen_explore!,
    _nextgen_novelty!, _nextgen_quality_diversity!, _nextgen_tournament!,
    _nextgen_weighted!, _node_is_audio, _nrt_slot_dt, _nudge_cutoff!, _pick_node,
    _prune_unreachable!, _qd_niche_target!, _qd_update_archive!,
    _reachable_from_output, _read_wav_f32, _record!, _ref_id, _remap_args,
    _remove_a_shaper!, _reset_slot_levels!, _role_has_signal, _role_term, _run_sclang,
    _safe_mean, _safe_signal_expr, _safety_chain, _sc_args!, _sc_array!, _sc_binary,
    _sc_binop_at, _sc_block_body, _sc_call_block, _sc_call_node, _sc_class!, _sc_const,
    _sc_eat!, _sc_expect!, _sc_expr!, _sc_fail, _sc_fill, _sc_ident!, _sc_ident_char,
    _sc_inline_vars, _sc_is_block, _sc_is_unipolar, _sc_method, _sc_mixdown,
    _sc_negate, _sc_number!, _sc_peek, _sc_postfix!, _sc_primary!, _sc_range,
    _sc_rate_of, _sc_skip_ws!, _sc_split_statements, _sc_split_top, _sc_stray_block,
    _sc_ugen_name, _sc_unary!, _sclang_available, _ser_arg, _side_branches,
    _signal_slot_edges, _slot_const, _slot_index, _slot_levels, _sources, _spawn!,
    _structural_cues, _subtree_ids, _synth_body, _target_from_phase, _topo_order,
    _tournament_pick, _trim_defaults, _ugen_phrase, _unwrap_inner_safety!,
    _unwrap_safety, _update_hall!, _voices_and_fm, _weighted_pick, _without_node,
    _wrap_output!, add_node!, all_seeds, analyze_genomes, apply_good_move!,
    apply_guidance!, archetype, archetype_names, as_dsl, audition_hold!,
    audition_play!, audition_stop!, catalog_by_role, cluster_descriptors,
    cluster_population, cluster_representatives, control, crossover, cycle_role,
    decompose, default_controls, delete_node!, deserialize_genome, devalue!, dir_aigu!,
    dir_brillant!, dir_clair!, dir_grave!, dir_sature!, dir_sombre!, diverge!,
    drone_driven, drone_get, drone_list, drone_params, drone_running, drone_set!,
    drone_start!, drone_stop!, drone_stop_all!, effective_role, enqueue_generation!,
    explain_genome, explain_synth_file, favor!, gene_distribution, generate_pool,
    genome_comment, genome_distance, genome_energy, genome_feature_vec,
    genome_from_dsl, genome_from_sc, genome_from_text, genome_is_audible, graft_mod!,
    harvest_topk!, init_population, lineage_chain, load_seeds, measure_impacts,
    move_add_filter!, move_add_reverb!, move_add_saturation!, move_add_tremolo!,
    move_detune_layer!, move_sub_octave!, mutate, next_generation!, node, node_cost,
    op_add_feedback!, op_change_rate!, op_duplicate_subgraph!, op_graft_mod!,
    op_insert_node!, op_perturb_const!, op_perturb_control!, op_remove_node!,
    op_rewire!, op_swap_ugen!, parse_dsl_synth, parse_sc_expr, parse_synthdef, prune!,
    prune_report_lines, rank_topk, refine_role, register_role!, register_ugen!,
    render_analysis_synthdef, render_audio_synthdef, render_dsl, render_genome_audio,
    render_synthdef, repair!, repair_audible!, replace_synth_block, role, role_fit,
    save_seed, seed_dir, serialize_genome, static_prune!, static_prune_hints,
    subgenome, synthdef_to_dsl, synthdef_to_dsl_reason, tag_example!, tune_generation!,
    ugen_spec, validate
using ..SynthDSL
import ..Ressac: _env_dir, _config_dir, _cache_dir, _project_dir, USER_SYNTHS_PLUGIN,
    SYNTH_SEEDS_PLUGIN, user_synths_dir
include("plugin_registry.jl")    # _SAMPLE/INSTRUMENT/SYNTH_REGISTRY,
                                 # _SYNTH_ALIASES
include("plugin_capabilities.jl") # module de chaque plugin, commandes, adaptateurs de scope (R9)
include("extension_registry.jl")
include("plugin_handlers.jl")
include("plugin_routing.jl")       # event_to_osc : le routeur branché sur le scheduler
include("plugin_session.jl")       # Ressac.Session : où s'évalue le code du joueur (R10)
end # module Plugins
import .Plugins: DocEntry, InstrumentEntry, PluginCommand, PluginManifest, SampleEntry,
    ScopeAdapter, Session, SnippetEntry, SynthEntry, _AUDIO_EXTS, _DIRT_FX_KEYS, _DOCS,
    _DOC_ALIASES, _EXPOSED_NAMES, _INSTRUMENT_REGISTRY, _INSTRUMENT_RESERVED_KEYS,
    _LIVE_OWNER, _LOADING_PLUGIN, _PLUGIN_COMMANDS, _PLUGIN_MODULES, _PLUGIN_WIKI_DIRS,
    _REGISTRY_LOCK, _REQUIRED_META, _SAMPLE_REGISTRY, _SCOPE_ADAPTERS, _SECTION_HANDLERS,
    _SECTION_ORDER, _SNIPPETS, _SNIPPET_RAW, _SYNTH_ALIASES, _SYNTH_REGISTRY,
    _audio_files_in, _capability_registries, _direct_pitch!, _direct_sustain!, _event_delta,
    _expand_path, _expose_plugin!, _handle_docs, _handle_instruments, _handle_julia,
    _handle_samples, _handle_scales, _handle_snippets, _handle_synthdefs, _handle_synths,
    _handle_wiki, _inject_user_synth_defaults!, _is_user_synth, _load_plugins,
    _load_snippet_toml, _load_synth_file!, _looks_like_synth_source, _merge_synth_entries,
    _module_name, _new_plugin_module, _ordered_sections, _osc_value, _owner,
    _parse_frontmatter, _pitch_target, _plugin_exports, _push_kv_args!, _register!,
    _registry_get, _reset_capabilities!, _reset_registries!, _resolve_snippet_includes!,
    _sc_params_from_text, _scope_adapters, _snippets_for_context, _timing_args!,
    _user_synth_params, default_plugin_path, discover_plugins, event_to_osc,
    get_section_handler, instrument_info, list_docs, list_instruments, list_plugin_commands,
    list_samples, list_snippets, list_starters, list_synths, load_plugin, loading_plugin,
    lookup_doc, lookup_snippet, parse_manifest, player_module, plugin_command,
    plugin_exports, plugin_module, register_doc!, register_dsl_synth!, register_instrument!,
    register_plugin_command!, register_sample!, register_scope_adapter!,
    register_section_handler!, register_snippet!, register_synth!, register_synth_alias!,
    resolve_synth_name, sample_info, scope_attach, scope_graph, synth_alias_for, synth_info,
    topo_sort, unregister_section_handler!, unregister_synth_alias!

# ─── La couche live, module Live (A10) : la session de jeu ───
# Elle voit toutes les couches plus basses ; rien de l'UI.
module Live
using Random: Random
using TOML: TOML
import ..Patterns:
    @p_str, AltNode, AtomNode, ChordNode, ControlMap, ControlPattern, DegradeNode,
    EuclidNode, Event, MNode, MToken, MWeight, ParseState, Pattern, PolyNode,
    RandomAltNode, RepeatNode, Scale, SeqNode, SessionContext, SilenceNode, SlowNode,
    _BUILTIN_12EDO_SCALES, _CHORD_TABLE, _CONTROL_STRUCT, _Catable, _CycleChain,
    _HELD_LOOKBACK, _INSTANT, _MN_PUNCT, _NOTE_BASE, _PREVIEW_KEY, _SCALES,
    _SCALE_OWNERS, _SCALE_PLAYER, _SESSION_FALLBACK, _SESSION_KEY, _SH_F64, _SH_INC,
    _SH_RAT, _SH_SEED, _SH_SYM, _SH_TUP, _SUPERDIRT_PARAM_HELPERS, _advance!,
    _alt_node, _alt_voice, _apply_control_pattern, _arg_int, _arg_num, _arg_rat,
    _arith, _arith_num, _arp_key, _arp_order, _as_bool_pattern, _as_pattern, _atom_int,
    _band_edge, _bands_overlap, _bite, _bool_steps, _build_pattern, _chain_at,
    _chord_node, _chunked, _combine, _continuous, _control_op, _control_struct,
    _ctrl_dict, _ctrl_eq, _ctrl_matches, _cycle_rand, _cycles, _duck_gain, _emit!,
    _euclidean_pulses, _event_at, _expect!, _filter_events, _held, _int,
    _lift_to_control, _live_cps, _mapvals, _mix64, _mul_speed, _nearest_onset,
    _node_span, _note_number, _num, _num_or, _num_pattern, _onset_in, _onsets_around,
    _overwrite, _parse_alt!, _parse_arg!, _parse_poly!, _parse_seq_or_chord!,
    _parse_seq_until!, _parse_unit!, _peek, _per_cycle_factor, _per_cycle_num, _pick,
    _push_step!, _rand01, _resolve_note, _resolve_value, _same_patterns,
    _scale_to_cents, _sci_exponent_end, _seq_node, _sh, _sh_elems, _sh_step, _signal,
    _slice_moved, _split_variant, _squeeze_cycle!, _squeeze_slice!, _stable_hash,
    _stack, _stochastic, _string_control_value, _struct_from_bools, _sym_num,
    _sym_word, _symbol_to_control_map, _take, _to_rat, _to_weight, _tokenize,
    _tomini_one, _truthy, _u01, _value_at, _value_to_control_map, _weighted_index,
    _when_cycle, _whole_cycle, _with_control_struct, _with_onset_rank, accelerate, add,
    almostAlways, almostNever, always, append, arp, arpeggiate, arpg, asciip, attack,
    avoid, band, bandf, bandq, begin_, bend, bernoulli, binary, binaryN, bite,
    bohlen_pierce, both, brak, brand, brandBy, cauchy, cents_to_ratio, channel, chew,
    choose, chooseBy, chop, chopp, chord_names, chunk, chunkBack, clashes, coarse,
    compress, compressRatio, compressThreshold, continued_fraction_scale, contrast,
    cosine, crush, curve, cut, cutoff, cycleChoose, declash, degrade, degradeBy,
    degree, delay, delayfeedback, delaytime, density, detune, discretise, drone, dry,
    duck, early, echo, echoWith, edo, end_, enhance, euclid, euclidFull, euclidInv,
    euclidOff, euclid_steps, every, expo, expramp, fan, fast, fastAppend, fastGap,
    fastcat, fastspread, fib, fibonacci_scale, firstOf, fit, fix, frappes, freq,
    from_cents, from_ratios, gain, gate, geom, ghost, ghostWith, golden_meantone,
    harmonics, hcutoff, hold, hpf, hresonance, hurry, hz_to_midi, ifp,
    in_preview_query, inside, irand, iter, iterBack, jux, juxBy, lastOf, late, layer,
    legato, leslie, leslierate, lesliespeed, linger, list_scales, logistic_map,
    lookup_scale, loop, loopAt, lpf, markov, mask, midi_to_hz, midinote, mono, msecs,
    mul, n, nCount, nTake, ncat, necklace, never, normal, note, nrun, nudge, octave,
    off, often, orbit, outside, overlay, palindrome, pan, pan2, panorbit, panspan,
    panwidth, parse_minino, pat, patvals, perlin, phaserdepth, phaserrate, pianoroll,
    pickF, pitch1, pitch2, pitch3, pitchwheel, ply, plyWith, poisson, press, pressBy,
    preview_query, primes_n, pump, punchcard, pure, quantise, query, ramp, rand_pat,
    randcat, randslice, range_pat, rangex, rarely, ratio_to_cents, register_scale!,
    release, resonance, rev, rolled, rolledBy, room, rot, run, runp, s, sTake, sampled,
    sampleloop, saw, scale, scale_stretch, scale_to_semitones, scan, scope, scramble,
    secs, segment, select, selectF, semitones, seq, session_context, set, sew, shape,
    shuffle, silence, sine, slice, slide, slot, slot_band, slow, slowAppend, slowcat,
    smash, smooth, someCycles, someCyclesBy, somecycles, somecyclesBy, sometimes,
    sometimesBy, sound, spaceOut, speed, speedup, spiral, splice, spread, spreadChoose,
    spreadf, spreadr, square, squeeze, squiz, stateful_pattern, stern_brocot, stitch,
    striate, striateBy, structPat, stut, stutWith, stutter, sub, substruct,
    superimpose, sustain, swing, swingBy, timeCat, toScale, tomini, transpose_cents,
    tremolodepth, tremolorate, tri, truncp, unDegradeBy, unfix, uniform, unit, up, ur,
    vibrato, vowel, walk, wchoose, wchooseBy, weave, weaveWith, wedge, when, whenT,
    whenmod, with_session_context, within, wrandcat, zoom
import ..Transport:
    AudioIn, DEFAULT_SCHEDULER_HOOKS, NTP_UNIX_OFFSET, OSCBundle, OSCClient,
    OSCMessage, OrbitMeters, SCOPE_STATE, Scheduler, SchedulerHooks, ScopeFrame,
    ScopeState, _APP_SPECTROGRAM_HISTORY, _BUNDLE_HEADER, _CATCHUP_MAX, _CPS_MAX,
    _FAULT_QUEUE, _LIVE_SCHEDULER, _NOTICE_LOCK, _NOTICE_MAX, _NOTICE_QUEUE,
    _OSC_AD_HOC_HANDLERS, _OSC_AD_HOC_LOCK, _PEAK_HOLD_SEC, _SCOPE_CYCLE_ORDER,
    _SCOPE_LISTENER_ERROR, _SCOPE_LISTENER_RUNNING, _SCOPE_LISTENER_SOCKET,
    _SCOPE_LISTENER_TASK, _SCOPE_LISTEN_PORT, _SCOPE_RESERVOIR_CAPACITY, _SC_LAST_PING,
    _SC_LAST_SEEN, _SC_PING_EVERY, _SC_SILENT_AFTER, _SPECTROGRAM_LOCK,
    _app_scope_listener_loop, _app_scope_set!, _check_cps, _drain_faults!,
    _drain_notices!, _ensure_app_scope_listener!, _evict_faulty_slot!, _fire_observers,
    _force_directed_layout, _handle_audio_in!, _handle_external_set!,
    _handle_external_trigger!, _handle_orbit_rms!, _handle_synth_error!,
    _inject_orbit!, _notify!, _notify_fault!, _ntp_timestamp, _orbit_for_slot,
    _orbit_peak, _orbit_rms, _orbit_with, _osc_blob, _osc_closed, _osc_reply_handler,
    _osc_string, _read_arg!, _read_osc_string!, _release_observers, _route_unwired,
    _sc_ping!, _sc_state, _scope_publish!, _session_of, _set_observer, _ship_slot!,
    _spectrogram_push!, _spectrogram_snapshot, _step!, _stop_app_scope_listener!,
    _tick!, _typecode, _typetag, _write_arg!, audio_in, audio_in_level, decode_message,
    decode_packet, encode, fired_snapshot, hush!, live_scheduler, live_send,
    on_scheduler_fire!, on_slot_release!, orbit_meters, osc_reply_handler!,
    osc_reply_handler_remove!, pattern_get, pattern_keys, pattern_snapshot, play_now!,
    reset_orbit_meters!, schedule_pattern!, scope_frame, scope_type, scope_type!,
    send_osc, set_audio_in!, set_cps!, set_pattern!, set_scheduler_route!, start!,
    step_to!, stop!, unset_pattern!
import ..Synth:
    ANALYSIS_CHANNELS, Arg, AuditionState, CONTROL_EDIT_ORDER, Candidate, ConstArg,
    ControlRef, DESCRIPTORS, Drone, GA_STRATEGIES, GOOD_MOVES, GUIDANCE_DIRS,
    GUIDANCE_ORDER, Genome, LitArg, N_ANALYSIS_CHANNELS, N_DESCRIPTORS, NodeRef,
    Population, ROLES, ROLE_ORDER, Role, ScParseError, SlotSpec, SynthComponent,
    SynthDSL, UGEN_CATALOG, UGenNode, UGenSpec, _ARCHETYPES, _CHAOS_UGENS,
    _DEFAULT_ENERGY_TARGET, _DEFAULT_STIFFNESS, _DRONES, _DRONES_LOCK, _DRONE_CLOCK,
    _DRONE_TRAIL, _DSL_ENV_FNS, _DSL_ENV_KWS, _DSL_SOURCES, _DSL_STAGES, _EFFECT_UGENS,
    _GA_HELD_NAME, _GA_LEVEL_LOCK, _GA_SLOT_LEVEL, _GA_SLOT_MEASURED,
    _GENOME_COMMENT_PREFIX, _GOOD_MOVE_FNS, _GROW_OPS, _NEUTRAL_OPS, _NOT_FOR_MUTATION,
    _NRT_ALLOWED, _NRT_GAP, _NRT_SCRIPT_HEAD, _NRT_SCRIPT_TAIL, _NRT_SR, _NRT_TIMEOUT,
    _NRT_WINDOW, _OSCILLATORS, _PARAM_OPS, _PRUNE_ANALYZE, _PRUNE_OPS,
    _QD_NICHE_THRESHOLD, _RATE_SUFFIX, _RESONATOR_UGENS, _ROLE_BASELINE, _ROLE_COST,
    _SATURATIONS, _SATURATION_UGENS, _SCLANG_BIN, _SC_BINOPS, _SC_LITERALS,
    _SC_METHOD_UGENS, _SC_UNIPOLAR, _SLOT_DESC, _STOCHASTIC, _STRUCT_OPS,
    _SYNTH_LIBRARY, _ScParser, _SynthLibEntry, _UGEN_COST, _UGEN_DESC, _WEIGHT_MAX,
    _acoustic_cues, _apply_global_chaos!, _apply_structural_op!, _apply_synth_params!,
    _arch_drone_grave, _arch_fm_bell, _arch_noise_perc, _arch_pluck, _arg_noderef_ids,
    _audio_input_slot, _bo_taste, _break_cycles!, _build_audio_script,
    _build_nrt_script, _bump_weight!, _bypass_input_slot, _chaos_next, _chaos_on,
    _chaos_span, _chaos_step!, _coerce_audio, _collect_subtree, _const_slots,
    _const_val, _consumed_as, _copy_genome, _count_phrase, _current_target,
    _descr_dist, _descr_distance, _descr_store, _descriptors_from_window, _deser_arg,
    _drone_flag, _drone_kv, _drone_mirror!, _drone_put!, _drone_slot_release!,
    _drone_slots_release!, _drone_touch!, _dsl_arg, _dsl_audio_head, _dsl_body_lines,
    _dsl_call_args, _dsl_chan, _dsl_entry, _dsl_eval_body, _dsl_input_slot,
    _dsl_is_compound, _dsl_klang, _dsl_literal, _dsl_node_expr, _dsl_node_ref,
    _dsl_refcounts, _dsl_split_pipes, _dsl_wrap_pipes, _eff, _emit_arg, _emit_node,
    _emit_special, _envgen_frees, _envgen_plain, _essential_nodes, _explain_fmt,
    _featdist, _fmt_const, _fmt_short, _format_params, _func_role, _genome_ugen_counts,
    _handle_synth_level!, _has_cycle, _has_feedback, _has_multichannel, _input_slot,
    _install_builtin_ugens!, _install_roles!, _is_audio_expr, _is_binop_node,
    _is_classcall_node, _is_method_node, _is_raw_synthdef, _is_signalish,
    _is_structural_node, _main_input, _main_path, _medoid, _merge_identical_nodes!,
    _minmax_norm, _modulations, _mutate, _new_cid!, _new_node_from_spec!,
    _nextgen_bayesian!, _nextgen_breeding!, _nextgen_champion!, _nextgen_explore!,
    _nextgen_novelty!, _nextgen_quality_diversity!, _nextgen_tournament!,
    _nextgen_weighted!, _node_is_audio, _nrt_slot_dt, _nudge_cutoff!, _pick_node,
    _prune_unreachable!, _qd_niche_target!, _qd_update_archive!,
    _reachable_from_output, _read_wav_f32, _record!, _ref_id, _remap_args,
    _remove_a_shaper!, _reset_slot_levels!, _role_has_signal, _role_term, _run_sclang,
    _safe_mean, _safe_signal_expr, _safety_chain, _sc_args!, _sc_array!, _sc_binary,
    _sc_binop_at, _sc_block_body, _sc_call_block, _sc_call_node, _sc_class!, _sc_const,
    _sc_eat!, _sc_expect!, _sc_expr!, _sc_fail, _sc_fill, _sc_ident!, _sc_ident_char,
    _sc_inline_vars, _sc_is_block, _sc_is_unipolar, _sc_method, _sc_mixdown,
    _sc_negate, _sc_number!, _sc_peek, _sc_postfix!, _sc_primary!, _sc_range,
    _sc_rate_of, _sc_skip_ws!, _sc_split_statements, _sc_split_top, _sc_stray_block,
    _sc_ugen_name, _sc_unary!, _sclang_available, _ser_arg, _side_branches,
    _signal_slot_edges, _slot_const, _slot_index, _slot_levels, _sources, _spawn!,
    _structural_cues, _subtree_ids, _synth_body, _target_from_phase, _topo_order,
    _tournament_pick, _trim_defaults, _ugen_phrase, _unwrap_inner_safety!,
    _unwrap_safety, _update_hall!, _voices_and_fm, _weighted_pick, _without_node,
    _wrap_output!, add_node!, all_seeds, analyze_genomes, apply_good_move!,
    apply_guidance!, archetype, archetype_names, as_dsl, audition_hold!,
    audition_play!, audition_stop!, catalog_by_role, cluster_descriptors,
    cluster_population, cluster_representatives, control, crossover, cycle_role,
    decompose, default_controls, delete_node!, deserialize_genome, devalue!, dir_aigu!,
    dir_brillant!, dir_clair!, dir_grave!, dir_sature!, dir_sombre!, diverge!,
    drone_driven, drone_get, drone_list, drone_params, drone_running, drone_set!,
    drone_start!, drone_stop!, drone_stop_all!, effective_role, enqueue_generation!,
    explain_genome, explain_synth_file, favor!, gene_distribution, generate_pool,
    genome_comment, genome_distance, genome_energy, genome_feature_vec,
    genome_from_dsl, genome_from_sc, genome_from_text, genome_is_audible, graft_mod!,
    harvest_topk!, init_population, lineage_chain, load_seeds, measure_impacts,
    move_add_filter!, move_add_reverb!, move_add_saturation!, move_add_tremolo!,
    move_detune_layer!, move_sub_octave!, mutate, next_generation!, node, node_cost,
    op_add_feedback!, op_change_rate!, op_duplicate_subgraph!, op_graft_mod!,
    op_insert_node!, op_perturb_const!, op_perturb_control!, op_remove_node!,
    op_rewire!, op_swap_ugen!, parse_dsl_synth, parse_sc_expr, parse_synthdef, prune!,
    prune_report_lines, rank_topk, refine_role, register_role!, register_ugen!,
    render_analysis_synthdef, render_audio_synthdef, render_dsl, render_genome_audio,
    render_synthdef, repair!, repair_audible!, replace_synth_block, role, role_fit,
    save_seed, seed_dir, serialize_genome, static_prune!, static_prune_hints,
    subgenome, synthdef_to_dsl, synthdef_to_dsl_reason, tag_example!, tune_generation!,
    ugen_spec, validate
using ..SynthDSL
import ..Plugins: DocEntry, InstrumentEntry, PluginCommand, PluginManifest, SampleEntry,
    ScopeAdapter, Session, SnippetEntry, SynthEntry, _AUDIO_EXTS, _DIRT_FX_KEYS, _DOCS,
    _DOC_ALIASES, _EXPOSED_NAMES, _INSTRUMENT_REGISTRY, _INSTRUMENT_RESERVED_KEYS,
    _LIVE_OWNER, _LOADING_PLUGIN, _PLUGIN_COMMANDS, _PLUGIN_MODULES, _PLUGIN_WIKI_DIRS,
    _REGISTRY_LOCK, _REQUIRED_META, _SAMPLE_REGISTRY, _SCOPE_ADAPTERS, _SECTION_HANDLERS,
    _SECTION_ORDER, _SNIPPETS, _SNIPPET_RAW, _SYNTH_ALIASES, _SYNTH_REGISTRY,
    _audio_files_in, _capability_registries, _direct_pitch!, _direct_sustain!, _event_delta,
    _expand_path, _expose_plugin!, _handle_docs, _handle_instruments, _handle_julia,
    _handle_samples, _handle_scales, _handle_snippets, _handle_synthdefs, _handle_synths,
    _handle_wiki, _inject_user_synth_defaults!, _is_user_synth, _load_plugins,
    _load_snippet_toml, _load_synth_file!, _looks_like_synth_source, _merge_synth_entries,
    _module_name, _new_plugin_module, _ordered_sections, _osc_value, _owner,
    _parse_frontmatter, _pitch_target, _plugin_exports, _push_kv_args!, _register!,
    _registry_get, _reset_capabilities!, _reset_registries!, _resolve_snippet_includes!,
    _sc_params_from_text, _scope_adapters, _snippets_for_context, _timing_args!,
    _user_synth_params, default_plugin_path, discover_plugins, event_to_osc,
    get_section_handler, instrument_info, list_docs, list_instruments, list_plugin_commands,
    list_samples, list_snippets, list_starters, list_synths, load_plugin, loading_plugin,
    lookup_doc, lookup_snippet, parse_manifest, player_module, plugin_command,
    plugin_exports, plugin_module, register_doc!, register_dsl_synth!, register_instrument!,
    register_plugin_command!, register_sample!, register_scope_adapter!,
    register_section_handler!, register_snippet!, register_synth!, register_synth_alias!,
    resolve_synth_name, sample_info, scope_attach, scope_graph, synth_alias_for, synth_info,
    topo_sort, unregister_section_handler!, unregister_synth_alias!
import ..Ressac: _env_dir, _config_dir, _cache_dir, _project_dir, USER_SYNTHS_PLUGIN,
    SYNTH_SEEDS_PLUGIN, user_synths_dir
include("live_boot.jl")          # start_live!, stop_live! (écrit _LIVE_SCHEDULER)
include("live_api.jl")           # @d1..@d64 macros, _route_to_slot!
include("mod_links.jl")          # adresses « son.argument », le pas, @link, les boutons MIDI (@cc, midi.toml)
end # module Live
import .Live: @cc, @d1, @d10, @d11, @d12, @d13, @d14, @d15, @d16, @d17, @d18, @d19, @d2,
    @d20, @d21, @d22, @d23, @d24, @d25, @d26, @d27, @d28, @d29, @d3, @d30, @d31, @d32, @d33,
    @d34, @d35, @d36, @d37, @d38, @d39, @d4, @d40, @d41, @d42, @d43, @d44, @d45, @d46, @d47,
    @d48, @d49, @d5, @d50, @d51, @d52, @d53, @d54, @d55, @d56, @d57, @d58, @d59, @d6, @d60,
    @d61, @d62, @d63, @d64, @d7, @d8, @d9, @link, CCBinding, Link, ModulState, _CC_FILE,
    _CC_TEXT, _DEFAULT_SOUND, _EVAL_MODE, _LINKS, _PAS, _PAS_CENTS, _PAS_DEFAULT, _PAS_LIN,
    _PAS_LINK, _ROUTE_CAPTURE, _SLOT_PHASE, _arg_is_log, _cc_arg_range, _cc_delta,
    _cc_drive!, _cc_path, _check_live, _current_cycle, _default_source, _fade_gain,
    _flatten_pipe!, _lift_head, _link_target, _mod_num, _pattern_of_line, _route_to_slot!,
    _sugar_group, _tidal_sugar, _with_slot_phase, arg_pas, cc_apply!, cc_bindings,
    cc_define!, cc_for, cc_learn!, cc_load!, cc_save!, cc_toggle_kind!, cc_unbind!, cps!,
    d!, drone_step, hush_all!, link_apply!, link_define!, link_get, link_list, link_move!,
    link_pas, link_remove!, links_apply_to!, links_of, mod_address, pas_labels,
    restart_live!, start_live!, stop_live!, unset!, xfade_pattern

# ─── GA synth explorer — modules purs (génome + GA, aucun SC/UI) ───

# ─── Pane interface ─────────────────────
include("pane_interface.jl")
include("workspace_manager.jl")
include("pane_editor.jl")
include("editor_edit.jl")        # écrire dans un buffer : _edit_text! (annulable), _load_text!
include("tk_scroll.jl")         # ScrollPane partagé : défilement, molette, barre
include("tk_picker.jl")         # saisie de filtre + liste (TextInput + SelectableList)
include("pane_log.jl")
include("content_markdown.jl")  # rendu markdown partagé (wiki, fiches)
include("content_glossary.jl")  # glossaire : index des termes, soulignement, bulles
include("pane_doc.jl")
include("pane_scope.jl")
include("pane_tuning.jl")
include("pane_synth_explorer.jl")# GA explorer — :explorer PaneImpl
include("pane_waveform.jl")      # :waveform — l'onde complète d'un son, zoomable
include("workspace_commands.jl")
include("workspace_resize.jl")   # proportions des panes : clavier (mode pane) et souris
include("workspace_keymap.jl")
include("workspace_persistence.jl")
include("snippet_panes.jl")
include("command_line.jl")       # CommandLine widget — ':' / '/' chrome

# ─── Static docs / starter packs / scope state ────────────────────
include("content_livedoc.jl")    # docs des UGens SC, _lookup_livedoc, guide du DSL,
                                 # livedoc lookups
# (io_scope.jl est dans le module Transport, plus haut.)

# ─── Content / configuration / theming ────────────────────────────
include("audio_outputs.jl")      # les sorties vues par PipeWire : graphe, plan de routage (pur)
include("session_config.jl")     # RessacConfig, _load_ressac_config!
include("session_keyboard.jl")   # disposition du clavier (table Maj azerty/qwerty, détection)
include("session_themes.jl")
include("ui_style.jl")           # la palette, les fonds, les bandes, la dernière passe du rendu     # _apply_theme!, palette switching
include("tk_patches.jl")         # correctifs Tachikoma appliqués à l'exécution
include("content_sccode.jl")     # sccode.org HTTP client
include("content_wiki.jl")       # docs/wiki/*.md loader
include("pane_wiki.jl")          # pane wiki (docs/wiki à côté des patterns)
include("pane_tutorial.jl")      # tutoriel pas à pas, qui suit ce que fait le joueur
include("pane_notes.jl")         # visualiseur de notes (piano-roll défilant)
include("genome_graph_view.jl")  # le graphe d'un synth en cellules de texte
include("pane_synthdoc.jl")      # DOC du workspace synth : doc · explication · graphe

# ─── RessacApp TUI — un fichier par responsabilité, tous prennent
#     un m::RessacApp (le modèle vient donc en premier) ─────────────
include("pixel_types.jl")        # PixelNote, PixelLane, PixelScene
include("atelier_types.jl")      # LinkSpan, AtelierItem, AtelierState
include("slot_state.jl")         # blocs @dN du texte + état de chaque ligne (pur)
include("app_input_mode.jl")     # le mode de saisie exclusif (InputMode), un seul champ
include("app_parts.jl")          # les parties de RessacApp (R7) : modales, rendu, complétion…
include("app_model.jl")          # RessacApp + accesseurs + workspace par défaut
include("app_jobs.jl")           # travail lent hors de la tâche UI (_background!, _drain_jobs!)
include("app_hover.jl")          # bulle de glossaire au survol (avant les étapes clavier)
include("app_layers.jl")         # la pile des couches de touches, le résolveur
include("app_input.jl")          # TK.update! souris, routage vers la pane focalisée, drains
include("app_key_engines.jl")    # TK.update! clavier : les moteurs (la pile : app_layers.jl)
include("app_editor.jl")         # motions vim, nudge, raccourcis pattern
include("editor_pattern.jl")     # playhead + édition contextuelle de mininotation
include("editor_snippets.jl")    # Space-leader : templates + placeholders
include("editor_autocomplete.jl")# Tab : identifiants, ghost, commandes ex
include("editor_vim_ops.jl")     # opérations texte pures (mots, lignes)
include("app_tap_piano.jl")      # tap / piano / bpm
include("app_volet.jl")          # l'écran unique : patterns à gauche, volet à droite
include("usage.jl")              # ce qui a été joué : classement, voisines, « pas encore essayé »
include("app_sessions.jl")       # sessions : :w :e :enew, état d'un lancement à l'autre
include("app_slots.jl")          # l'état des lignes lu sur l'app (scheduler, erreurs, densité)
include("row_layout.jl")         # des rangées sous les slots : réglages, visuels
include("pixel_layer.jl")        # la grille du cycle en pixels, derrière le texte (kitty)
include("slot_marks.jl")         # marge en signes, ligne éclairée, piste d'un cycle au bout de la ligne
include("app_patterns.jl")
include("synth_format.jl")       # mise en forme d'un texte de son : pipes en tête, nombres courts
include("editor_comment.jl")     # gcc / gc + mouvement, :format
include("editor_links.jl")       # le maillon, objet texte : dam · yam · cim
include("app_offgrid.jl")        # Entrée = maintenant, la boucle libre (Espace o)
include("app_explore_slot.jl")   # gx : les candidats de l'explorateur joués dans le pattern d'un slot
include("atelier.jl")            # o / O / cim qui s'entendent, et & (bouger, argument, solo, bifurquer)       # mute/solo, preview, eval @dN + cascade
include("app_scope.jl")          # :scope + rendu des vues
include("app_synth.jl")          # panes synth : ouvrir/fermer/sauver/tester
include("app_drone.jl")          # D : drone depuis l'éditeur
include("app_sound.jl")          # un son dans le texte principal : bloc @synth, :keep
include("app_son.jl")            # le volet d'un son : texte ⟷ DOC, élagage, :todsl
include("app_transport.jl")      # rec / export / panic / hush
include("app_ex_registry.jl")    # commandes ex : tables, enregistrement, dispatch, historique
include("app_commands.jl")       # les commandes ex et leurs handlers
include("app_livedoc.jl")        # :doc, K, la pane DOC qui suit le curseur
include("app_modes.jl")          # le contexte de touches et son libellé (plus d'écrans PLAY/DESIGN/EXPLORE)
include("app_modal.jl")          # infra modaux + guide/tutorial/explain
include("modal_browser.jl")      # :browse
include("modal_reserve.jl")      # la réserve : sons · motifs · sessions · recettes, en onglets
include("modal_mixer.jl")        # :mixer
include("modal_outputs.jl")      # :sorties — sortie principale, casque, écoutes au casque
include("modal_synth_library.jl")# :lib
include("modal_wiki.jl")         # :wiki
include("modal_snippets.jl")     # :snip
include("pattern_library.jl")    # patterns rangés sur disque
include("modal_patterns.jl")     # sélecteur de patterns rangés
include("pattern_evolve.jl")     # variations de patterns (mutation, croisement)
include("modal_evolve.jl")       # modal « variations »
include("modal_palette.jl")      # palette universelle (Ctrl-p)
include("modal_sccode.jl")       # :sccode
include("app_midi.jl")            # entrée MIDI : les notes du clavier branché
include("app_command_docs.jl")   # une ligne par commande : palette et complétion
include("app_tick.jl")           # tick! : les effets d'une frame, avant view (R8)
include("app_view.jl")           # TK.view : chrome + arbre + modal
include("app_keymap.jl")         # bindings :global/:editor/:patterns/:synth/:leader (après toutes les actions)
include("app_modul.jl")          # gm : le mode MODUL, les réglettes sous les drones et les liens
include("app_live.jl")           # live() : lancer l'app au-dessus de la session (start_live!)

export Event, Pattern, query
export pure, silence, fast, slow, density, rev, every, gate, geom
export mask
export jux, juxBy, off, degrade, degradeBy
export pianoroll, pitchwheel, punchcard, spiral, scope
export @link, @cc
export sometimes, sometimesBy, often, rarely
export palindrome, iter, iterBack, chunk
# `run` collides with Base.run (shell-spawn); export as `runp` instead.
# Users can still use `Ressac.run(8)` directly in scripts.
export lastOf, firstOf, early, late, frappes, ply, runp, choose, seq, structPat
# `chop` collides with Base.chop (string trim); export as `chopp`.
# `Ressac.chop` still works for copy-pasted Tidal code.
export striate, chopp, nrun
export arp, chord_names
export rot, hurry, shuffle, scramble, linger, swingBy, swing, whenmod
export someCyclesBy, someCycles, fastGap, compress, zoom
export euclid, euclidInv, euclidOff, superimpose, layer, inside, outside
export rolled, rolledBy, brak, stut
export fastcat, slowcat, append, slowAppend, fastAppend, overlay, timeCat, ncat
export randcat, wrandcat, wedge, spaceOut
export sew, stitch, euclidFull, binary, binaryN, asciip, necklace, mono
export substruct, sampled, both, secs, msecs
export when, whenT, within, ifp, always, never, almostAlways, almostNever
export somecycles, somecyclesBy, fix, unfix, contrast, nTake, sTake, nCount
export irand, brand, brandBy, chooseBy, wchoose, wchooseBy, cycleChoose, unDegradeBy
export randslice, select, selectF, pickF, squeeze, bite, chew
export striateBy, slice, splice, loopAt, smash, fit
export echo, echoWith, stutWith, stutter, plyWith, arpeggiate, arpg
export spread, fastspread, spreadf, spreadChoose, spreadr, chunkBack
export ghost, ghostWith, press, pressBy, truncp, weave, weaveWith, ur
export quantise, smooth, rangex, toScale, scan, discretise, add, sub, mul
# Continuous signals. `range_pat` / `rand_pat` keep `_pat` to avoid
# clashing with Base.range / Base.rand respectively.
export sine, cosine, tri, saw, square, perlin, segment
export uniform, normal, expo, cauchy, bernoulli, poisson, walk, markov
export ramp, expramp, curve
export fib, primes_n, harmonics, logistic_map, euclid_steps
export ratio_to_cents, cents_to_ratio, midi_to_hz, hz_to_midi, semitones
export patvals, tomini, pat
export duck, avoid, band, slot_band, fan, declash, clashes
export slot
export range_pat, rand_pat
export parse_minino, @p_str
export OSCMessage, OSCBundle, OSCClient, encode, send_osc, decode_message, decode_packet
export Scheduler, start!, stop!, set_pattern!, unset_pattern!, set_cps!, hush!, schedule_pattern!, step_to!
export live, start_live!, stop_live!, restart_live!, d!, unset!, hush_all!, cps!
export register_section_handler!, unregister_section_handler!, get_section_handler
export plugin_module, plugin_exports, loading_plugin, register_plugin_command!, list_plugin_commands
export register_scope_adapter!, user_synths_dir, player_module
export load_plugin, parse_manifest, discover_plugins, default_plugin_path
export SampleEntry, sample_info, list_samples, register_sample!
export InstrumentEntry, instrument_info, list_instruments, register_instrument!
export SynthEntry, synth_info, list_synths, register_synth!
export PatternEntry, save_pattern!, load_pattern, list_patterns, delete_pattern!
export retarget_pattern, pattern_slot
export mutate_pattern, crossover_patterns, evolve_patterns, valid_pattern_code
export ControlMap, ControlPattern, set, gain, lpf, hpf, speed, drone
export pan, n, room, delay, shape, pump, note, scale, degree
export s, sound, up, begin_, end_
export unit, cut, orbit, nudge, loop, squiz, midinote, channel, dry
export transpose_cents, scale_stretch, bend
# Tunings — Scale type + registry + constructors.
export Scale, scale_to_semitones, register_scale!, lookup_scale, list_scales
export edo, from_ratios, from_cents, bohlen_pierce, golden_meantone,
       fibonacci_scale, continued_fraction_scale, stern_brocot
# Compressor params (auto-generated in core_controls.jl):
export compress, compressThreshold, compressRatio
# SuperDirt param helpers (auto-generated in core_controls.jl):
export freq
export attack, release, hold, sustain, legato
export cutoff, resonance, bandq, bandf, hcutoff, hresonance   # cutoff = lpf, hcutoff = hpf
export crush, coarse
export accelerate, vibrato, tremolorate, tremolodepth, phaserrate, phaserdepth
export delaytime, delayfeedback
export octave, slide, pitch1, pitch2, pitch3, detune
export sampleloop, speedup
export vowel, enhance, leslie, leslierate, lesliespeed
export pan2, panspan, panorbit, panwidth
# Export every @d1..@d64 macro. Doing it here keeps the macro generator
# in live_api.jl tidy.
for n in 1:64
    @eval export $(Symbol("@d", n))
end
# `stack`, `cat`, and arithmetic operators extend Base; no re-export needed.

# ---------------------------------------------------------------------------
# Precompile workload
# ---------------------------------------------------------------------------
#
# Exercise the hot paths once at package precompile time so the first live
# evaluation doesn't pay the JIT cost. The `_PrecompileSink` is a no-op
# replacement for `OSCClient`: it lets us run `_step!` without actually
# touching a UDP socket during precompilation.

using PrecompileTools

struct _PrecompileSink end
send_osc(::_PrecompileSink, ::Vector{UInt8}) = nothing

"""
    _precompile_tour!(sched)

La TUI entière, telle qu'un joueur la traverse dans ses premières
minutes : PLAY (frappe, évaluation, souris, molette, aide, palette, mode
pane), le son (DOC à trois vues, drone, mode MODUL), EXPLORE, redimensionnement, survol du glossaire. Tout ce
qui passe ici ne gèle plus au premier geste. Aucun sous-processus : NRT
coupé, rendu d'onde factice. Appelé par la précompilation du paquet et
par scripts/precompile_workload.jl (sysimage).
"""
function _precompile_tour!(sched)
try
    _NRT_ALLOWED[] = false
    old_render = _WAVE_RENDER[]; old_sync = _WAVE_SYNC[]
    _WAVE_RENDER[] = (g -> (Float32[0.0f0, 0.1f0, 0.0f0], 44100)); _WAVE_SYNC[] = true
    _LIVE_SCHEDULER[] = sched
    app = RessacApp(; scheduler = sched)
    W, H = 160, 44
    tb = Tachikoma.TestBackend(W, H)
    frame = Tachikoma.Frame(tb.buf, Tachikoma.Rect(1, 1, W, H),
                            Tachikoma.GraphicsRegion[], Tachikoma.PixelSnapshot[])
    paint!() = (Tachikoma.reset!(tb.buf); Tachikoma.view(app, frame); nothing)
    key!(c::Char) = (Tachikoma.update!(app, Tachikoma.KeyEvent(c)); nothing)
    key!(k::Symbol) = (Tachikoma.update!(app, Tachikoma.KeyEvent(k)); nothing)
    ctrl!(c::Char) = (Tachikoma.update!(app, Tachikoma.KeyEvent(:ctrl, c)); nothing)
    ex!(cmd) = (key!(':'); foreach(key!, cmd); key!(:enter); nothing)
    mouse!(x, y, b, a) = (Tachikoma.update!(app, Tachikoma.MouseEvent(x, y, b, a, false, false, false)); nothing)
    paint!()
    _leave_mode!(app, PaneMode)
    # PLAY : déplacements, insertion, évaluation, mute, commandes, aide, palette
    for k in (:left, :right, :up, :down, :pagedown, :pageup); key!(k); end
    key!('G'); key!('o'); foreach(key!, "@d7 \"bd hh\" |> gain(0.5)"); key!(:escape); paint!()
    key!('e'); key!('E'); key!('m'); key!('m'); key!(','); paint!()
    key!(' '); key!('g'); key!(:escape); key!(:escape)
    key!('?'); paint!(); key!(:tab); paint!(); key!('j'); key!(:escape)
    ctrl!('p'); paint!(); foreach(key!, "syn"); key!(:escape)
    ex!("mixer"); paint!(); key!(:escape)
    ex!("browse"); paint!(); key!(:escape)
    ex!("wiki"); paint!()
    mouse!(10, 5, Tachikoma.mouse_left, Tachikoma.mouse_press)
    mouse!(10, 5, Tachikoma.mouse_scroll_down, Tachikoma.mouse_press)
    mouse!(W - 10, 10, Tachikoma.mouse_none, Tachikoma.mouse_move)
    paint!()
    # mode pane : scinder, naviguer, redimensionner, fermer
    ctrl!('w'); key!('v'); key!('h'); key!('>'); key!('='); key!('c'); key!(:escape)
    _leave_mode!(app, PaneMode)
    # Le son : texte / DOC, onglets, drone, modulation, atelier
    ex!("son"); paint!()
    ex!("synth _pc_sketch"); paint!()
    key!('G'); key!('o'); foreach(key!, "# note"); key!(:escape); paint!()
    key!('T'); key!('D'); paint!(); key!('D')
    key!(' '); key!('l'); key!(:escape); key!(:escape)
    ex!("explain"); paint!(); key!(:right); paint!(); key!('l'); key!(:left); key!(:left)
    key!('X'); paint!(); key!('Y'); paint!(); key!('P'); paint!(); key!('K')
    key!('g'); key!('g'); key!('j'); key!('o'); paint!(); key!('j'); key!(:escape); paint!()
    ex!("todsl")
    ctrl!('w'); key!('h'); key!(:escape); _leave_mode!(app, PaneMode)
    key!('g'); key!('t'); paint!()
    # L'explorateur
    ex!("explore"); paint!()
    for k in ('j', 'k', 'l', 'h'); key!(k); end
    paint!()
    ex!("back"); paint!()
    # le bilan du boot, l'aide contextuelle de chaque mode
    ex!("son"); key!('?'); paint!(); key!(:escape)
    ex!("explore"); key!('?'); paint!(); key!(:escape)
    ex!("back")
    _WAVE_RENDER[] = old_render; _WAVE_SYNC[] = old_sync
    drone_stop_all!(); empty!(_DRONES)
catch
    # Best-effort: precompile failures only cost first-call latency.
finally
    _LIVE_SCHEDULER[] = nothing
    _NRT_ALLOWED[] = true
    empty!(_SYNTH_REGISTRY); empty!(_SYNTH_ALIASES)
end

end

@compile_workload begin
    # La charge de précompilation pilote l'app entière (touches, commandes,
    # double Échap qui quitte et sauve la disposition, :synth qui écrit un
    # fichier). Elle tourne donc dans un bac à sable : préférences et projet
    # dans un répertoire temporaire, jamais dans le home ni le dépôt de qui
    # compile.
    _wl_dir = mktempdir()
    _wl_pwd = pwd()
    _wl_cfg = get(ENV, "RESSAC_CONFIG_DIR", nothing)
    ENV["RESSAC_CONFIG_DIR"] = joinpath(_wl_dir, "config")
    cd(_wl_dir)
    try
    # Mini-notation: cover the parser's main branches.
    p1 = parse_minino("bd hh sn hh")
    p2 = parse_minino("<bd sn cp>")
    p3 = parse_minino("bd(3,8)")
    p4 = parse_minino("bd*4")
    p5 = parse_minino("bd!2 sn")
    p6 = parse_minino("[bd hh] sn")

    # Combinator stack + new curried forms via pipe.
    layered  = pure(:cp) |> fast(2)
    looped   = p1 |> every(3, rev)
    mask_gate = Pattern{Bool}((s::Rational, e::Rational) -> begin
        evs = Event{Bool}[]
        push!(evs, Event{Bool}(0//1, 1//2, true))
        push!(evs, Event{Bool}(1//2, 1//1, false))
        filter!(ev -> ev.start < e && ev.stop > s, evs)
        evs
    end)
    masked   = p1 |> mask(mask_gate)
    stacked  = pure(:bd) |> stack(pure(:sn))

    # Numeric algebra path.
    np1 = pure(0) + 12

    # Full scheduler hot loop incl. pending drain.
    sched = Scheduler(_PrecompileSink(); cps=0.5, lookahead=0.05)
    sched.t_start = 0.0
    set_pattern!(sched, :d1, p1)
    set_pattern!(sched, :d2, layered)
    schedule_pattern!(sched, :d3, looped, 1 // 1)
    _step!(sched, 0.0)
    _step!(sched, 1.5)
    unset_pattern!(sched, :d1)
    hush!(sched)

    # OSC encoder/decoder.
    msg = OSCMessage("/dirt/play", Any["s", "bd"])
    bytes = encode(msg)
    decode_message(bytes)
    encode(OSCBundle(0.0, [msg]))

    # Live API: exercise _route_to_slot! both modes via the public macros.
    _LIVE_SCHEDULER[] = sched
    try
        _EVAL_MODE[] = (:immediate, 0)
        _route_to_slot!(:d4, p2)
        _EVAL_MODE[] = (:deferred, 1)
        _route_to_slot!(:d5, p3)
    finally
        _LIVE_SCHEDULER[] = nothing
        _EVAL_MODE[] = (:immediate, 0)
    end

    # (The TUI warmup is `_precompile_tour!` below — exhaustive enough that
    # the first keystroke of a session doesn't pay for compilation.)

    # Plugins: parse a fixture manifest if present and walk the loader
    # to warm up TOML parsing + the discover/topo_sort paths.
    fixture = joinpath(@__DIR__, "..", "test", "fixtures", "plugins", "foo")
    if isfile(joinpath(fixture, "plugin.toml"))
        try
            m_plugin = parse_manifest(fixture)
            discover_plugins([dirname(fixture)])
            topo_sort([m_plugin])
        catch
            # Fixtures may not be present in shipped packages; ignore.
        end
    end

    # Sample banks: warm the registry helpers so first-session preview /
    # listing is cheap.
    bank_fixture = joinpath(@__DIR__, "..", "test", "fixtures", "plugins", "withbanks")
    if isfile(joinpath(bank_fixture, "plugin.toml"))
        try
            empty!(_SAMPLE_REGISTRY)
            mb = parse_manifest(bank_fixture)
            register_sample!(SampleEntry(:_pc_kicky, "withbanks",
                joinpath(bank_fixture, "curated/kicks/heavy_v3.wav"),
                String[], Dict{String,Any}("bpm" => 120)))
            sample_info(:_pc_kicky)
            list_samples(r"_pc")
            empty!(_SAMPLE_REGISTRY)
        catch
            # Fixtures may not be present in shipped packages; ignore.
        end
    end

    # Instruments + synths: warm the new dispatch path so the first
    # instrument-backed event doesn't compile event_to_osc + _osc_value
    # under the scheduler's wall-clock.
    try
        empty!(_INSTRUMENT_REGISTRY)
        empty!(_SYNTH_REGISTRY)
        register_instrument!(InstrumentEntry(:_pc_kick, "pc",
            Pair{String,Any}["s" => "bd", "n" => 3, "gain" => 1.2, "lpf" => 200],
            Dict{String,Any}("tags" => ["pc"])))
        register_synth!(SynthEntry(:_pc_synth, "pc",
            Dict{String,Any}("description" => "pc")))
        instrument_info(:_pc_kick)
        synth_info(:_pc_synth)
        list_instruments(r"_pc")
        list_synths(r"_pc")
        # Exercise the new event_to_osc dispatch (registry hit + miss).
        event_to_osc(Event(0//1, 1//1, :_pc_kick))
        event_to_osc(Event(0//1, 1//1, :_pc_unmapped))
        # Plugin handler entry points for [instruments] and [synths].
        h_i = get_section_handler(:instruments)
        h_s = get_section_handler(:synths)
        h_i !== nothing && h_i("/tmp",
            Dict("_pc_warm" => Dict{String,Any}("s" => "bd", "gain" => 1.0)),
            "_pc")
        h_s !== nothing && h_s("/tmp",
            Dict("_pc_warm" => Dict{String,Any}("tags" => ["pc"])),
            "_pc")
        empty!(_INSTRUMENT_REGISTRY)
        empty!(_SYNTH_REGISTRY)
    catch
        empty!(_INSTRUMENT_REGISTRY)
        empty!(_SYNTH_REGISTRY)
    end

    _precompile_tour!(sched)

    # Fuzzy-match + completion engine warmup (callable from RessacApp;
    try
        _fuzzy_score("sa", "samples")
        _fuzzy_score("xy", "samples")
        _fuzzy_rank("sa", ["samples", "snares", "savings"])
        _completion_context("p\"kic", 6)
        _completion_context("@d1 fast", 9)
        _buffer_candidates(:default)
        _buffer_candidates(:mininotation)
    catch
    end

    # Effect chain hot paths: lift, set, gain (compose ×), lpf (compose min),
    # overwrite helper, dispatch with and without preset.
    try
        ctrl_p = pure(:bd) |> gain(0.8) |> gain(1.2) |> lpf(2000) |> pan(0.3)
        ctrl_evs = ctrl_p(0//1, 1//1)
        if !isempty(ctrl_evs)
            event_to_osc(ctrl_evs[1])
        end

        gp = Pattern{Float64}((s, e) -> [Event{Float64}(0//1, 1//1, 0.7)])
        pat_p = pure(:bd) |> gain(gp)
        pat_evs = pat_p(0//1, 1//1)
        if !isempty(pat_evs)
            event_to_osc(pat_evs[1])
        end

        empty!(_INSTRUMENT_REGISTRY)
        register_instrument!(InstrumentEntry(:_pc_pre, "pc",
            Pair{String,Any}["s" => "bd", "gain" => 1.2],
            Dict{String,Any}()))
        preset_evs = (pure(:_pc_pre) |> gain(0.5))(0//1, 1//1)
        if !isempty(preset_evs)
            event_to_osc(preset_evs[1])
        end
        empty!(_INSTRUMENT_REGISTRY)
    catch
        empty!(_INSTRUMENT_REGISTRY)
    end

    # Module-level hot paths still worth warming:
    # mouse-wheel literal bump + gate combinator. Scale-degree
    # warming lands in Step C once `scale()` / `note()` exist.
    try
        _find_number_at("@d1 p\"bd\" |> gain(0.8)", 22)
        _bump_literal("0.8", 0.1, true)
        _bump_literal("3", 1.0, false)
        gate(:super808, parse_minino("1 0 0 1 0 0 1 0"))(0//1, 1//1)
    catch
    end

    # ── Synth DSL precompile ────────────────────────────────────────
    # Build a representative SynthDef so the DSL's Sig + operator +
    # build_synth paths are JIT-cached before the user hits T on a
    # DSL-flavoured library entry.
    try
        sig = SynthDSL.saw(:freq) |>
              SynthDSL.rlpf(SynthDSL.lfo(6; low = 300, high = 2000), 0.25) |>
              SynthDSL.tanh_drive(1.5) |>
              SynthDSL.env_linen(0.01, :sustain, 0.1)
        SynthDSL.build_synth(:_pc_dsl, sig;
                             params = (freq = 220, sustain = 0.5))
        # Symbol arithmetic and Sig × Symbol mixed forms.
        SynthDSL.build_synth(:_pc_arith,
            SynthDSL.sin_osc(:freq * 2 + :freq) * 0.5)
    catch
    end

    # ── Exhaustive Tachikoma RessacApp paths ───────────────────────
    # Cover every update!/view branch we ship today so the first
    # keystroke / modal / theme switch is JIT-cached.
    try
        _init_custom_themes!()
        cfg = RessacConfig()
        _RESSAC_CONFIG[] = cfg
        _apply_theme!(:cyberpunk)
        _apply_theme!(:solarpunk)
        _apply_theme!(:kokaku)

        app = RessacApp(; scheduler=sched)
        _LIVE_SCHEDULER[] = sched
        tb = Tachikoma.TestBackend(120, 32)
        frame = Tachikoma.Frame(tb.buf, Tachikoma.Rect(1, 1, 120, 32),
                                Tachikoma.GraphicsRegion[], Tachikoma.PixelSnapshot[])

        # Press / repeat / release for every key shape we care about.
        for (key, ch) in ((:char, 'i'), (:char, 'e'), (:char, 'T'),
                          (:char, 'K'), (:char, 'S'), (:char, 'm'),
                          (:char, 'j'), (:char, 'k'), (:char, '+'),
                          (:char, '-'), (:char, '*'), (:char, '/'),
                          (:char, '<'), (:char, '>'), (:char, '='),
                          (:char, '.'), (:char, ' '),
                          (:tab, '\0'), (:escape, '\0'),
                          (:enter, '\0'), (:backspace, '\0'),
                          (:left, '\0'), (:right, '\0'),
                          (:up, '\0'), (:down, '\0'))
            Tachikoma.update!(app, Tachikoma.KeyEvent(key, ch, Tachikoma.key_press))
        end
        # Numpad symbol normalisation.
        for k in (:kp_0, :kp_5, :kp_add, :kp_subtract, :kp_decimal)
            Tachikoma.update!(app, Tachikoma.KeyEvent(k, '\0', Tachikoma.key_press))
        end
        # Held T (key_repeat path).
        Tachikoma.update!(app, Tachikoma.KeyEvent(:char, 'T', Tachikoma.key_repeat))
        # Held nudge.
        Tachikoma.update!(app, Tachikoma.KeyEvent(:char, '+', Tachikoma.key_repeat))

        # Modal dispatch.
        for verb in ("synth pluck", "lib", "back", "guide", "synth-guide",
                     "browse", "doc gain", "scale minor", "starter techno",
                     "panic", "hush", "theme outrun", "theme nonexistent",
                     "reload-config")
            try _handle_ex_command!(app, verb) catch end
        end
        # Close modals back to none.
        _close_modal!(app)

        # Render twice with config + theme.
        Tachikoma.view(app, frame)
        Tachikoma.view(app, frame)
        # Render with scope active.
        scope_type!(:wave)
        _scope_publish!(Float32[sin(2π * i / 32) for i in 0:63])
        Tachikoma.view(app, frame)
        scope_type!(:amp)
        _scope_publish!(Float32[0.5])
        Tachikoma.view(app, frame)
        scope_type!(:spectrum)
        _scope_publish!(Float32[0.3 for _ in 1:48])
        Tachikoma.view(app, frame)
        scope_type!(:off)

        # Synth pane open + render with split.
        _open_sound!(app, "warm_synth")
        Tachikoma.view(app, frame)
        # Tab cycle.
        app.completion.idx = 0
        ed = _active_editor(app)
        ed.mode = :insert
        _load_text!(ed, "@d1 p\"bd\" |> gai")
        ed.cursor_row = 1
        ed.cursor_col = lastindex(Tachikoma.text(ed)) - 1
        _try_autocomplete!(app, ed)
        _try_autocomplete!(app, ed)
        _reset_completion!(app)

        # Complétion de la barre de commande.
        _command_completion_candidates(app, "syn")
        _command_completion_candidates(app, "scope wav")

        # Nudge on int + float.
        _load_text!(_active_editor(app), "rate = 4.5\ncount = 200")
        _active_editor(app).cursor_row = 1
        _active_editor(app).cursor_col = 8
        _nudge_number_under_cursor!(app, _active_editor(app), 1)
        _nudge_number_under_cursor!(app, _active_editor(app), 10)
        _active_editor(app).cursor_row = 2
        _active_editor(app).cursor_col = 10
        _nudge_number_under_cursor!(app, _active_editor(app), -1)

        # Synth library: list, preview, instantiate paths.
        _open_synth_library!(app)
        _synthlib_all_entries()
        _preview_synth_from_library!(app)
        # don't actually instantiate (writes to disk); just touch the picker.
        _close_modal!(app)

        # Sccode in-memory paths (no network): seed entries, drive nav + filter.
        app.mode = ModalMode(:sccode)
        app.sccode.entries = [_SccodeEntry("1-aaa", "Warm Synth"),
                              _SccodeEntry("1-bbb", "Warm Bass"),
                              _SccodeEntry("1-ccc", "Cold Pad")]
        app.sccode.pk.list.selected = 1
        Tachikoma.update!(app, Tachikoma.KeyEvent(:char, '/', Tachikoma.key_press))
        for c in "warm"
            Tachikoma.update!(app, Tachikoma.KeyEvent(:char, c, Tachikoma.key_press))
        end
        Tachikoma.update!(app, Tachikoma.KeyEvent(:enter, '\0', Tachikoma.key_press))
        _sccode_filtered(app)
        Tachikoma.view(app, frame)
        _close_modal!(app)

        # Log dedup + multi-line flatten + level styling.
        _push_app_log!(app, "[INFO] warm")
        _push_app_log!(app, "[INFO] warm")
        _push_app_log!(app, "[INFO] warm")
        _push_app_log!(app, "[ERROR] line1\nline2")
        _push_app_log!(app, "[WARN] watchout")
        _push_app_log!(app, "[KEY] something")

        # Panic.
        _panic!(app)

        # Pause + resume render path.
        app.mode = PausedMode()
        Tachikoma.view(app, frame)
        Tachikoma.update!(app, Tachikoma.KeyEvent(:char, 'x', Tachikoma.key_press))
        Tachikoma.view(app, frame)

        _LIVE_SCHEDULER[] = nothing
    catch
        _LIVE_SCHEDULER[] = nothing
    end

    # ── GA synth explorer : génome + GA + rôles + pane ─────────────
    # Tout le sous-projet explorateur (rendu de SynthDef, mutation,
    # stratégies, ciblage par rôle, top-k, pane :explorer + mode panes).
    # AUCUN sclang ici : l'analyse NRT est remplacée par un analyseur
    # simulé → on chauffe le codegen sans lancer de process externe.
    try
        gpc = Genome()
        spc = add_node!(gpc, :Saw, :ar, Arg[ControlRef(:freq)])
        fpc = add_node!(gpc, :RLPF, :ar, Arg[NodeRef(spc), ConstArg(1200.0), ConstArg(0.4)])
        gpc.output_id = fpc
        validate(gpc); repair!(gpc); genome_is_audible(gpc); genome_energy(gpc)
        render_synthdef(gpc, :ga_slot1)
        render_dsl(gpc, :_pc_dsl_synth)
        render_analysis_synthdef(gpc, :nrt1)
        deserialize_genome(serialize_genome(gpc))
        _genome_tree_lines(gpc)

        rngpc = MersenneTwister(1)
        basepc = archetype(:pluck)
        pop = init_population(basepc, 9, rngpc)
        mutate(basepc, rngpc); crossover(gpc, basepc, rngpc)
        favor!(pop, 1); devalue!(pop, 2)
        for strat in (:breeding, :champion, :tournament, :weighted,
                      :novelty, :cooling, :bayesian, :quality_diversity)
            pop.strategy = strat
            next_generation!(pop, rngpc)
        end
        tune_generation!(pop, pop.candidates[1].genome, rngpc)
        diverge!(pop, rngpc)
        cluster_population(pop.candidates); gene_distribution(pop.candidates)
        genome_distance(gpc, basepc); genome_feature_vec(gpc)
        apply_good_move!(pop.candidates[1].genome, rngpc)
        apply_guidance!(pop.candidates[1].genome, :grave, rngpc)

        # Rôles + ciblage (analyseur simulé, pas de NRT/sclang).
        fakeanalyze = gs -> Vector{Float64}[copy(role(:basse).target) for _ in gs]
        pop.state[:role] = :basse
        pop.state[:role_strength] = 2.0
        for nm in ROLE_ORDER
            role_fit(role(nm).target, nm); role_fit(role(nm).target, role(nm))
        end
        effective_role(pop, :basse); cycle_role(:basse, 1)
        refine_role(role(:basse), Vector{Float64}[role(:basse).target], Vector{Float64}[])
        _eff(pop, pop.candidates[1]); _role_has_signal(pop)
        poolc = generate_pool(pop, rngpc, 12)
        store = _descr_store(pop)
        for c in poolc; store[c.id] = fill(0.5, N_DESCRIPTORS); end
        rank_topk(pop, poolc, 9)
        cluster_descriptors([store[c.id] for c in poolc])
        cluster_representatives(pop, poolc, 9)
        tag_example!(pop, 1, true)
        harvest_topk!(pop, rngpc; pool_size = 12, k = 9, analyze = fakeanalyze)

        # Pane :explorer standalone — render! + tout le routeur de touches.
        ep = _pane_new(:explorer, Dict{String,Any}("seed" => "pluck", "rng" => 3))
        title(ep)
        tbp = Tachikoma.TestBackend(100, 30)
        rectp = Tachikoma.Rect(1, 1, 100, 30)
        render!(ep, rectp, tbp.buf)
        prev_an = _EXPLORER_ANALYZE[]
        _EXPLORER_ANALYZE[] = fakeanalyze
        try
            for kc in ('l', 'h', 'j', 'k', '1', '5', 'f', 'd', 'n', 'T', 'R',
                       '[', ']', ' ', 'u', '+', '-', 'H', '<', '>', 'G', 'S',
                       '0', 'C', 'y')
                handle_key!(ep, Tachikoma.KeyEvent(kc)); render!(ep, rectp, tbp.buf)
            end
            handle_key!(ep, Tachikoma.KeyEvent(:tab))
            # sous-modes : ouvrir, agir, fermer (Esc).
            for op in ('i', 'g', 'p', 'L', '?', 'm')
                handle_key!(ep, Tachikoma.KeyEvent(op))
                handle_key!(ep, Tachikoma.KeyEvent('j'))
                handle_key!(ep, Tachikoma.KeyEvent(:right))
                render!(ep, rectp, tbp.buf)
                handle_key!(ep, Tachikoma.KeyEvent(:escape))
            end
            serialize(ep)
        finally
            _EXPLORER_ANALYZE[] = prev_an
        end

        # Mode panes : ouvrir l'explorer (et un scope) dans le workspace,
        # router une touche au pane focalisé, rendre l'app entière.
        app2 = RessacApp(; scheduler = sched)
        framew = Tachikoma.Frame(Tachikoma.TestBackend(120, 32).buf,
                                 Tachikoma.Rect(1, 1, 120, 32),
                                 Tachikoma.GraphicsRegion[], Tachikoma.PixelSnapshot[])
        cmd_vsplit!(app2.workspaces, "explorer", Dict{String,Any}("rng" => 2))
        cmd_hsplit!(app2.workspaces, "scope", Dict{String,Any}())
        Tachikoma.view(app2, framew)
        _route_key_to_focused_pane!(app2, Tachikoma.KeyEvent(:char, 'l', Tachikoma.key_press))
        _route_key_to_focused_pane!(app2, Tachikoma.KeyEvent(:char, 'n', Tachikoma.key_press))
        Tachikoma.view(app2, framew)
    catch
        # Best-effort : un raté de précompile ne coûte que de la latence.
    end
    finally
        # Les sons que la charge a créés (kick, pluck, warm_synth, en
        # « user-dsl ») ne doivent pas finir dans l'image précompilée : ils
        # apparaissaient dans `list_synths()` dès `using Ressac`.
        _reset_registries!()
        cd(_wl_pwd)
        _wl_cfg === nothing ? delete!(ENV, "RESSAC_CONFIG_DIR") : (ENV["RESSAC_CONFIG_DIR"] = _wl_cfg)
        rm(_wl_dir; recursive = true, force = true)
    end
end

function __init__()
    # Patch Tachikoma's US-keyboard shift-symbol fallback to cover the
    # `<`→`>` pair that's common outside US layouts (azerty has `<` as
    # the base char of the key left of Z and `>` as its shifted form).
    # On terminals that don't speak the Kitty keyboard protocol (no
    # shifted_keycode in CSI u events), pressing Shift+`<` falls through
    # this map; without the patch the user would see `<` again instead
    # of `>`. Safe to set unconditionally — US layouts produce `>` from
    # Shift+`.` (already mapped) and never hit `<` with shift.
    # Même problème pour un clavier AZERTY : Maj+ù donne `%`, Maj+é
    # donne `2`… Aucune de ces touches n'existe côté QWERTY, donc rien
    # n'est écrasé. Le vrai correctif est `_request_alternate_keys()`
    # au démarrage ; ceci reste le repli quand le terminal l'ignore.
    # La table complète (AZERTY : `,` → `?`…) est installée par `live()`
    # après détection (session_keyboard.jl) ; ici le socle QWERTY + accents.
    try
        apply_keyboard_layout!(:qwerty)
    catch
    end
    # Cache de tokens du CodeEditor comparé au contenu (voir tk_patches.jl).
    try
        _install_tk_patches!()
    catch
    end
    # Register custom themes and load config (best-effort — neither is
    # critical to start, but both shape the look of the live() UI).
    try
        _init_custom_themes!()
    catch
    end
    # Tachikoma's KITTY_FUNCTIONAL_KEYS stops at 57452 (right_meta).
    # Codepoints 57453+ (the ISO_Level{3,5}_Shift modifiers, which is
    # what AltGr on azerty/qwertz layouts actually IS at the X11/wayland
    # level, plus a couple of locale-specific kp_keys past kp_begin)
    # fall through to the "printable character" branch and get inserted
    # into the buffer as U+E06D etc. Register them as modifier-only
    # symbols so the editor ignores them.
    try
        kf = Tachikoma.KITTY_FUNCTIONAL_KEYS
        kf[57453] = :iso_level3_shift   # AltGr on azerty
        kf[57454] = :iso_level5_shift
    catch
    end
    # Patch read_event so non-ASCII / multi-byte UTF-8 input (à, é, €,
    # any AltGr-produced char on azerty) is decoded into one KeyEvent
    # carrying the real codepoint. The stock implementation reads ONE
    # byte and emits Char(byte) — for a 2-byte sequence like é
    # (0xC3 0xA9) that produces an invalid Char(0xC3) plus a stranded
    # continuation byte interpreted as its own keypress, hence the
    # "strange character" the user saw.
    _patch_tachikoma_utf8!()
end

function _patch_tachikoma_utf8!()
    # Redefining a top-level function in another module is supported but
    # produces a method-overwrite warning. Wrapping in a try makes it
    # idempotent on Revise reloads and survives any future signature
    # change in Tachikoma (we just leave the original intact then).
    # Écrit pour une version précise : voir `_tk_patches_apply` (tk_patches.jl).
    _tk_patches_apply() || return
    try
        @eval Tachikoma function read_event()
            io = _input_io()
            bytesavailable(io) == 0 && return KeyEvent(:unknown)
            byte = read(io, UInt8)
            byte == 0x1b && return read_escape()
            byte == 0x0d && return KeyEvent(:enter)
            byte == 0x7f && return KeyEvent(:backspace)
            byte == 0x08 && return KeyEvent(:backspace)
            byte == 0x09 && return KeyEvent(:tab)
            byte == 0x03 && return KeyEvent(:ctrl_c)
            byte < 0x20  && return KeyEvent(:ctrl, Char(byte + 0x60))
            # UTF-8 lead byte: ONLY consume continuation bytes if they're
            # in the valid 0x80-0xBF range — otherwise we'd swallow a
            # subsequent keystroke when the high byte is actually
            # something else (a Latin-1 char emitted by a terminal not
            # in UTF-8 mode, etc.).
            if byte >= 0xC2
                ncont = byte >= 0xF0 ? 3 : byte >= 0xE0 ? 2 : 1
                bytes = UInt8[byte]
                for _ in 1:ncont
                    bytesavailable(io) == 0 && break
                    peek_b = read(io, UInt8)
                    if peek_b >= 0x80 && peek_b <= 0xBF
                        push!(bytes, peek_b)
                    else
                        # Not a continuation byte — the lead was bogus.
                        # Return :unknown for the lead and re-queue the
                        # non-continuation byte for the next read by
                        # wrapping it in a 1-element IOBuffer chained
                        # before the original IO. Cheaper alternative:
                        # just drop it (rare path; non-UTF-8 high bytes
                        # in 2026 are basically only AltGr-stripped
                        # bytes that the user shouldn't be sending).
                        return KeyEvent(:unknown)
                    end
                end
                try
                    s = String(bytes)
                    isempty(s) || return KeyEvent(:char, first(s), key_press)
                catch
                end
                return KeyEvent(:unknown)
            end
            return KeyEvent(Char(byte))
        end
        # Numpad keys in DECNKM "application keypad" mode arrive as
        # SS3 sequences (ESC O p/q/r/s/...) which the stock read_ss3
        # only knows for arrow keys + F1-F4 — every digit falls through
        # to :unknown. Patch to add the full numpad table.
        @eval Tachikoma function read_ss3()
            b = read_byte(0.05)
            b === nothing && return KeyEvent(:unknown)
            c = Char(b)
            c == 'A' && return KeyEvent(:up)
            c == 'B' && return KeyEvent(:down)
            c == 'C' && return KeyEvent(:right)
            c == 'D' && return KeyEvent(:left)
            c == 'P' && return KeyEvent(:f1)
            c == 'Q' && return KeyEvent(:f2)
            c == 'R' && return KeyEvent(:f3)
            c == 'S' && return KeyEvent(:f4)
            # Application-keypad mode (DECPAM): each numpad key sends
            # ESC O <letter>. Map back to the literal character so the
            # editor inserts it like a regular keypress.
            c == 'p' && return KeyEvent(:char, '0')
            c == 'q' && return KeyEvent(:char, '1')
            c == 'r' && return KeyEvent(:char, '2')
            c == 's' && return KeyEvent(:char, '3')
            c == 't' && return KeyEvent(:char, '4')
            c == 'u' && return KeyEvent(:char, '5')
            c == 'v' && return KeyEvent(:char, '6')
            c == 'w' && return KeyEvent(:char, '7')
            c == 'x' && return KeyEvent(:char, '8')
            c == 'y' && return KeyEvent(:char, '9')
            c == 'k' && return KeyEvent(:char, '+')
            c == 'l' && return KeyEvent(:char, ',')
            c == 'm' && return KeyEvent(:char, '-')
            c == 'n' && return KeyEvent(:char, '.')
            c == 'o' && return KeyEvent(:char, '/')
            c == 'j' && return KeyEvent(:char, '*')
            c == 'M' && return KeyEvent(:enter)
            c == 'X' && return KeyEvent(:char, '=')
            return KeyEvent(:unknown)
        end
    catch
    end
end

end # module Ressac
