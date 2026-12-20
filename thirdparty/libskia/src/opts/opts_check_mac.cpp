// was OXTB7, now XT7-A: one source for both slices of a universal macOS build. The
// Apple Silicon slice compiles OXT Lite 7's arm64 version (opts-arm64/,
// which its arm-only build swapped in); every other build, the
// original, unchanged.
#if defined(__APPLE__) && (defined(__arm64__) || defined(__aarch64__))
#ifdef __ppc__

#include "SkBitmapProcState_opts_none.cpp"
#include "SkBlitMask_opts_none.cpp"
#include "SkBlitRow_opts_none.cpp"
#include "SkBlurImage_opts_none.cpp"
#include "SkMorphology_opts_none.cpp"
#include "SkUtils_opts_none.cpp"
#include "SkXfermode_opts_none.cpp"

#elif defined(__arm64__) || defined(__arm__)

#include "opts_check_arm.cpp"

#else

#include "opts_check_SSE2.cpp"
#include "SkBitmapFilter_opts_SSE2.cpp"
#include "SkBitmapProcState_opts_SSE2.cpp"
#include "SkBlitRect_opts_SSE2.cpp"
#include "SkBlitRow_opts_SSE2.cpp"
#include "SkBlurImage_opts_SSE2.cpp"
//#include "SkMorphology_opts_SSE2.cpp"
#include "SkUtils_opts_SSE2.cpp"
#include "SkXfermode_opts_none.cpp"

#endif
#else
#ifdef __ppc__

#include "SkBitmapProcState_opts_none.cpp"
#include "SkBlitMask_opts_none.cpp"
#include "SkBlitRow_opts_none.cpp"
#include "SkBlurImage_opts_none.cpp"
#include "SkMorphology_opts_none.cpp"
#include "SkUtils_opts_none.cpp"
#include "SkXfermode_opts_none.cpp"

#elif defined(__arm64__) || defined(__arm__)

#include "opts_check_arm.cpp"
#include "SkBitmapProcState_opts_arm.cpp"
#include "SkBlitMask_opts_arm.cpp"
#include "SkBlitRow_opts_arm.cpp"
#include "SkBlurImage_opts_none.cpp"
#include "SkMorphology_opts_none.cpp"
#include "SkUtils_opts_none.cpp"
#include "SkXfermode_opts_none.cpp"

#else

#include "opts_check_SSE2.cpp"
#include "SkBitmapFilter_opts_SSE2.cpp"
#include "SkBitmapProcState_opts_SSE2.cpp"
#include "SkBlitRect_opts_SSE2.cpp"
#include "SkBlitRow_opts_SSE2.cpp"
#include "SkBlurImage_opts_SSE2.cpp"
//#include "SkMorphology_opts_SSE2.cpp"
#include "SkUtils_opts_SSE2.cpp"
#include "SkXfermode_opts_none.cpp"

#endif
#endif
