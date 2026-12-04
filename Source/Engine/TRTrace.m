/* TRTrace.m - performance signposts (see TRTrace.h).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <Foundation/Foundation.h>
#include "TRTrace.h"

#if defined(__APPLE__)

os_log_t TRTraceLog(void)
{
  static os_log_t log;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    log = os_log_create("org.gnustep.trellis", OS_LOG_CATEGORY_POINTS_OF_INTEREST);
  });
  return log;
}

#else

#ifdef _WIN32
#include <windows.h>
static void *TRTraceSymbol(const char *name)
{
  HMODULE m = GetModuleHandleA("gsperf.dll");
  if (m == NULL && getenv("TRELLIS_SIGNPOSTS")) m = LoadLibraryA("gsperf.dll");
  return m ? (void *)GetProcAddress(m, name) : NULL;
}
#else
#include <dlfcn.h>
#include <dispatch/dispatch.h>   /* dispatch_once: gnustep-base 1.32 no longer includes it */
static void *TRTraceSymbol(const char *name)
{
  void *p = dlsym(RTLD_DEFAULT, name);
  if (p == NULL && getenv("TRELLIS_SIGNPOSTS"))
    {
      void *h = dlopen("libgsperf.so.0", RTLD_NOW | RTLD_GLOBAL);
      if (h) p = dlsym(h, name);
    }
  return p;
}
#endif

TRTraceEmitFn TRTraceEmit = 0;
void *TRTraceLogHandle = 0;
int TRTraceReady = 0;
static int (*TRTraceIsRecording)(void) = 0;
static uint64_t gTRTraceNext = 0;

void TRTraceSetUp(void)
{
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    void *(*create)(const char *, const char *) =
      (void *(*)(const char *, const char *))TRTraceSymbol("gsp_log_create");
    TRTraceEmitFn emit = (TRTraceEmitFn)TRTraceSymbol("gsp_signpost_emit");
    TRTraceIsRecording = (int (*)(void))TRTraceSymbol("gsp_is_recording");
    if (create != 0 && emit != 0)
      {
        TRTraceLogHandle = create("org.gnustep.trellis", "PointsOfInterest");
        if (TRTraceLogHandle != 0) TRTraceEmit = emit;
      }
    __atomic_store_n(&TRTraceReady, 1, __ATOMIC_RELEASE);
  });
}

int TRTraceRecording(void)
{
  return TRTraceIsRecording == 0 || TRTraceIsRecording();
}

TRTraceID TRTraceNextID(void)
{
  return __atomic_add_fetch(&gTRTraceNext, 1, __ATOMIC_RELAXED);
}

#endif
