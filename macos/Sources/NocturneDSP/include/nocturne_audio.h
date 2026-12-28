#ifndef NOCTURNE_AUDIO_H
#define NOCTURNE_AUDIO_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct NPEngine NPEngine;

NPEngine *np_create(void);
void np_destroy(NPEngine *engine);

/* Loads the 30 A0-C8 root PCM samples from the directory. Returns the count. */
int np_load_directory(NPEngine *engine, const char *directory, char *error, size_t error_capacity);
int np_sample_count(const NPEngine *engine);

void np_prepare(NPEngine *engine, double sample_rate);
void np_render(NPEngine *engine, float *interleaved_stereo, int frames);
void np_render_planar(NPEngine *engine, float *left, float *right, int frames);

void np_note_on(NPEngine *engine, int midi, float velocity);
void np_note_off(NPEngine *engine, int midi);
void np_set_sustain(NPEngine *engine, int down);
void np_set_sostenuto(NPEngine *engine, int down);
void np_set_soft(NPEngine *engine, int down);
void np_panic(NPEngine *engine);
void np_set_profile(NPEngine *engine, int profile);
void np_set_volume(NPEngine *engine, float volume);

void np_set_metronome(
    NPEngine *engine,
    int running,
    float bpm,
    int signature,
    int subdivision,
    int tone,
    int accent,
    float volume);

/* Writes [running, pulseIndex, pulseFraction, swingIndex, swingFraction]. */
void np_get_metronome_state(const NPEngine *engine, float out[5]);

#ifdef __cplusplus
}
#endif

#endif
