#pragma once

#include <cstddef>
#include <cstdint>

// Objective-C++ / Foundation bridge implemented in touch_ios.mm.
// XYZ data is packed by zone in Front, Left, Right, Rear order. counts[z]
// gives the number of triples belonging to that zone.
extern "C" bool GtaivTrainerNeonProfileCounts(uint32_t modelHash,
                                                std::size_t counts[4]);
extern "C" bool GtaivTrainerLoadNeonProfile(uint32_t modelHash, float* xyz,
                                             std::size_t capacity,
                                             const std::size_t counts[4]);
extern "C" bool GtaivTrainerSaveNeonProfile(uint32_t modelHash,
                                             const float* xyz,
                                             const std::size_t counts[4]);
extern "C" bool GtaivTrainerDeleteNeonProfile(uint32_t modelHash);

// The PC DLL stores a separate, per-model HeightOffset in [-0.5, 0.5].
// Keep it separate from point Z so initial ground correction stays identical.
extern "C" float GtaivTrainerLoadNeonHeightOffset(uint32_t modelHash);
extern "C" bool GtaivTrainerSaveNeonHeightOffset(uint32_t modelHash,
                                                   float offset);


// Per-model metadata mirrored from NeonLights.net.dll: Enabled, Intensity,
// and RGB Color. A false load result means use the DLL defaults.
extern "C" bool GtaivTrainerLoadNeonModelSettings(uint32_t modelHash,
    int* enabled, float* intensity, int* red, int* green, int* blue);
extern "C" bool GtaivTrainerSaveNeonModelSettings(uint32_t modelHash,
    int enabled, float intensity, int red, int green, int blue);
