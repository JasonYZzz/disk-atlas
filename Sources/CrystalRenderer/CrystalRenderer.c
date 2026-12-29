#include "CrystalRenderer.h"
#include <dispatch/dispatch.h>
#include <math.h>

typedef float RGB __attribute__((ext_vector_type(3)));
static const RGB white = {1, 1, 1};
static const RGB steel = {0.985, 0.988, 1.0};
static const float tilt = 0.68f, outer = 0.964f, inner = 0.530f, depth = 0.135f;

static float clamp(float x) { return fminf(1, fmaxf(0, x)); }
static float square(float x) { return x * x; }
static float light(float x, float width) { return 1 / (1 + square(x / width)); }
static RGB mix(RGB a, RGB b, float t) { return a + (b - a) * clamp(t); }
static RGB tint(uint32_t c) { return (RGB){c >> 16, (c >> 8) & 255, c & 255} / 255.f; }

// Orthographic camera. Intersect the top plane, then the visible half of each cylinder.
// Use the same intersection for pointer picking and shading, including the front wall.
typedef struct {
  float r, turn, z;
  int index;
} Hit;

static Hit intersect(float x, float y, const CrystalSlice *slices, int count) {
  float v = y / tilt;
  float r = sqrtf(x * x + v * v);
  float z = 0;
  if (r > outer && y > 0 && fabsf(x) <= outer) {
    v = sqrtf(outer * outer - x * x);
    z = y - tilt * v;
    r = outer;
  }
  float turn = atan2f(x, -v) / (2 * M_PI) + 1;
  turn -= floorf(turn);
  int index = -1;
  if (r >= inner && r <= outer && z <= depth) {
    for (int i = 0; i < count; ++i) {
      if (turn < slices[i].endTurn) {
        index = i;
        break;
      }
    }
  }
  return (Hit){r, turn, z, index};
}

int crystalPick(double x, double y, const CrystalSlice *slices, int count) {
  return intersect(x, y, slices, count).index;
}

// A broad studio key to the upper left, and a narrow reflected window on the right.
static float strips(float x) {
  return .28f * light(x + .64f, .4f) + .19f * light(x - .48f, .2f) + .27f * light(x - .94f, .095f) -
         .18f * light(x + .9f, .13f);
}

static RGB crystal(Hit h, float x, float y, const CrystalSlice *slices, int count, int focus,
                   float noise) {
  float start = h.index ? slices[h.index - 1].endTurn : 0;
  float end = slices[h.index].endTurn;
  float seam = count == 1 ? 1 : fminf(h.turn - start, end - h.turn) * 6.283185f * h.r;
  float gap = fminf(.006f, (end - start) * .36f);
  float bevel = seam - gap;
  RGB c = tint(slices[h.index].rgb);
  RGB color;
  if (h.z > 0) {
    float z = h.z / depth;
    // Tinted vertical fins under a translucent satin cap.
    float rib = cosf(h.turn * 6.283185f * 244);
    float flute = .023f * rib - .052f * light(rib + 1, .31f);
    float grazing = strips(x) - .13f;
    float specular = .19f * light(x + .5f, .085f) + .11f * light(x - .76f, .04f);
    float finish = .77f + grazing - .14f * z;
    color = c * (finish + flute) + .11f + noise;
    if (z < .25f)
      color = mix(c, white, .16f) * (finish + .18f) + .07f;
    color += .12f * light(z - .22f, .025f) - .18f * light(z - .29f, .035f);
    color += specular * (.9f - .45f * z) + .16f * light(z - .85f, .07f);
    color *= .67f + .33f * clamp((1 - z) * 9);
    color -= .16f * light(bevel, .013f);
  } else {
    float r = h.r;
    float edge = fminf(outer - r, r - inner);
    float diag = x - .55f * y;
    float key = light(diag + .48f, .56f);
    float softbox = clamp((diag + .66f) * 42) * clamp((-.32f - diag) * 4);
    // A fine, diffusing layer above the pigment. Light accumulates along the inner lip.
    float transmission = .055f + .25f * key + .13f * softbox + .18f * light(r - inner, .075f);
    color = mix(c, white, transmission) * (.975f - .055f * y - .043f * x) + noise * .55f;
    // Double reflection along the curved glass edge, shaded where the cap meets the hub.
    color -= .13f * light(edge - .028f, .021f) + .12f * light(bevel - .014f, .012f);
    color += .065f * light(edge - .045f, .004f);
    color -= .12f * light(r - .65f + .08f * y, .095f) * (.58f + x * .4f);
    color += .09f * light(diag - .59f, .13f) * light(r - .85f, .22f);
    color += .065f * light(r - .865f, .08f) + .07f * light(diag - .7f, .2f);
    float rim = light(edge - .008f, .006f) + light(bevel - .006f, .005f);
    color = mix(color, white, rim * .94f);
    if (r > .859f && r < .91f) {
      float ticks = h.turn * 160;
      int mark = (int)roundf(ticks);
      float length = mark % 8 == 0 ? .046f : mark % 2 == 0 ? .025f : .013f;
      if (r > .91f - length && fabsf(ticks - mark) < .095f)
        color = mix(color, white, .82f);
    }
  }
  if (focus >= 0)
    color = focus == h.index ? color * 1.06f + .025f : mix(color, steel, .59f) * .86f;
  RGB joint = steel * (h.z > 0 ? .32f : .43f + .19f * (1 - y));
  return mix(joint, color, bevel / .003f);
}

static RGB hub(float x, float y, float r, float turn, float noise) {
  float sheen = square(cosf(6.283185f * turn + .65f));
  if (r < .46f) {
    float reflection = light(x - .6f * y + .25f, .42f);
    float shade = .955f + .042f * reflection - .025f * x - .115f * light(r - .46f, .012f);
    return steel * shade + noise * .33f;
  }
  if (r < .469f)
    return steel * (.88f + .17f * sheen);
  if (r < .475f)
    return steel * (.46f + .13f * sheen);
  if (r < .508f)
    return steel * (.75f + .34f * sheen + .032f * sinf(1020 * r) + noise);
  if (r < .515f)
    return white * (.83f + .17f * (1 - sheen));
  return steel * (.53f + .24f * sheen + .08f * light(r - .525f, .003f));
}

// The aluminium shell rolls into a smaller graphite foot. Both are in front of
// the same backdrop, so the foot is only visible below the shell silhouette.
static const float shellHeight = .158f, footRadius = .87f, footHeight = .286f;

static RGB chassis(float x, float y, float noise) {
  float v = (y - depth) / tilt;
  float r = sqrtf(x * x + v * v);
  if (r <= 1) {
    float shade = .48f + .54f * clamp((r - .963f) * 34);
    return steel * (shade + .11f * light(1 - r, .008f) + noise);
  }
  float z = y - depth - tilt * sqrtf(1 - x * x);
  if (z > shellHeight)
    return steel * (.048f + .08f * strips(x) + .036f * light(z - .183f, .009f));
  float key = .27f * light(x + .51f, .31f) + .20f * light(x - .84f, .12f);
  float soft = .12f * light(x - .13f, .28f) + .14f * light(x + .96f, .11f);
  float finish = .706f + key - soft - .08f * x + noise;
  float edge = .18f * light(z, .014f) - .20f * light(z - shellHeight, .008f);
  float indicator = x * x + square(z - .082f);
  if (indicator < .00024f)
    return mix(steel * .44f, white, clamp((.00024f - indicator) / .0001f));
  return steel * (finish + edge - .036f * z / shellHeight);
}

static RGB sample(float x, float y, const CrystalSlice *slices, int count, int focus, float noise,
                  float *alpha) {
  if (fabsf(x) > 1)
    return (RGB){0};
  float base = tilt * sqrtf(1 - x * x);
  if (y > base + depth + shellHeight) {
    if (fabsf(x) > footRadius ||
        y > depth + footHeight + tilt * sqrtf(footRadius * footRadius - x * x))
      return (RGB){0};
  }
  if (y < depth - base && (fabsf(x) > outer || y < -tilt * sqrtf(outer * outer - x * x)))
    return (RGB){0};
  *alpha += 1;
  Hit h = intersect(x, y, slices, count);
  if (h.index >= 0)
    return crystal(h, x, y, slices, count, focus, noise);
  if (h.r < inner)
    return hub(x, y, h.r, h.turn, noise);
  return chassis(x, y, noise);
}

typedef struct {
  uint8_t *rgba;
  int width;
  double radius, centreY;
  const CrystalSlice *slices;
  int count, focus;
} Frame;

static void scanline(void *context, size_t row) {
  const Frame *frame = context;
  uint8_t *out = frame->rgba + row * frame->width * 4;
  float step = 1 / frame->radius;
  float y = (row + .5 - frame->centreY) * step;
  unsigned rng = (unsigned)row * 73856093;
  for (int col = 0; col < frame->width; ++col) {
    float x = (col + .5f - frame->width * .5f) * step;
    rng = rng * 1664525u + 1013904223u;
    float noise = ((rng >> 16) / 65535.f - .5f) * .043f;
    float alpha = 0;
    RGB pixel = (RGB){0};
    for (int i = -1; i <= 1; i += 2) {
      RGB s = sample(x + i * .22f * step, y + i * .29f * step, frame->slices, frame->count,
                     frame->focus, noise, &alpha);
      pixel += (RGB){clamp(s.r), clamp(s.g), clamp(s.b)};
    }
    *out++ = roundf(pixel.r * 127.5f);
    *out++ = roundf(pixel.g * 127.5f);
    *out++ = roundf(pixel.b * 127.5f);
    *out++ = roundf(alpha * 127.5f);
  }
}

void crystalRender(uint8_t *rgba, int width, int height, double radius, double centreY,
                   const CrystalSlice *slices, int count, int focus) {
  Frame frame = {rgba, width, radius, centreY, slices, count, focus};
  dispatch_apply_f(height, DISPATCH_APPLY_AUTO, &frame, scanline);
}
