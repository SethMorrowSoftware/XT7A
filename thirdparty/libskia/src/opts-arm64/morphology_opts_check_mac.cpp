#ifdef __ppc__

#include "SkMorphology_opts_none.cpp"

#elif defined(__arm64__) || defined(__arm__)

#include "SkMorphology_opts_none.cpp"

#else

#include "SkMorphology_opts_SSE2.cpp"

#endif