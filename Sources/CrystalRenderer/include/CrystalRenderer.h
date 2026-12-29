#pragma once
#include <stdint.h>

// Positions are in units of the platter radius, relative to the centre of its top face.
typedef struct {
  double endTurn;
  uint32_t rgb;
} CrystalSlice;

int crystalPick(double x, double y, const CrystalSlice *slices, int count);
void crystalRender(uint8_t *rgba, int width, int height, double radius, double centreY,
                   const CrystalSlice *slices, int count, int focus);
