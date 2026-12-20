// was OXTB7, now XT7-A: one source for both slices of a universal macOS build. The
// Apple Silicon slice compiles OXT Lite 7's arm64 version (opts-arm64/,
// which its arm-only build swapped in); every other build, the
// original, unchanged.
#if defined(__APPLE__) && (defined(__arm64__) || defined(__aarch64__))
#ifdef __ppc__

#include "SkMorphology_opts_none.cpp"

#elif defined(__arm64__) || defined(__arm__)

#include "SkMorphology_opts_none.cpp"

#else

#include "SkMorphology_opts_SSE2.cpp"

#endif
#else
#ifdef __ppc__

#include "SkMorphology_opts_none.cpp"

#elif defined(__arm64__) || defined(__arm__)

#include "SkMorphology_opts_none.cpp"

#else

#include "SkMorphology_opts_SSE2.cpp"

#endif
#endif
