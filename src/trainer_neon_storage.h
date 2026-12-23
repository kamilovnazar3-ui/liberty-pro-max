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
