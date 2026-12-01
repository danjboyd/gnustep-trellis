/* TRTrace.h - performance signposts (internal, not installed).

   Trellis marks its phases as signpost intervals so a profiler shows where
   a frame's time went:
     Layout         a root box's whole layout (refresh, engine, apply)
     Engine         the layout engine (TRNode)
     Apply          pushing frames to views
     Draw           one box's -drawRect:
     VirtualUpdate  a virtual box realizing, measuring and placing items
     Parse          reading and parsing a .trellis file (+loadFile:...)
     Load           building views from a parsed document

   On Apple platforms they are os_signpost intervals in the subsystem
   "org.gnustep.trellis", category PointsOfInterest (Instruments shows
   them). On GNUstep they go to Performance Dashboard's libgsperf when it
   is in the process (linked, or loaded with TRELLIS_SIGNPOSTS=1), found at
   run time, so Trellis doesn't depend on it; otherwise, and whenever no
   recording is running, each mark is one predictable branch.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRTRACE_H
#define TRTRACE_H

#include <stdint.h>

typedef uint64_t TRTraceID;

#if defined(__APPLE__)

#include <os/signpost.h>
os_log_t TRTraceLog(void);
#define TR_TRACE_BEGIN(name, idvar) \
  TRTraceID idvar = 0; \
  if (__builtin_available(macOS 10.14, *)) { \
    os_log_t _trl = TRTraceLog(); \
    if (os_signpost_enabled(_trl)) { \
      idvar = os_signpost_id_generate(_trl); \
      os_signpost_interval_begin(_trl, idvar, name); } }
#define TR_TRACE_END(name, idvar) \
  if (idvar != 0) { if (__builtin_available(macOS 10.14, *)) { \
    os_signpost_interval_end(TRTraceLog(), idvar, name); } }

#else

/* NULL unless libgsperf is present and recording. */
typedef void (*TRTraceEmitFn)(void *log, int kind, uint64_t spid, const char *name,
                              const char *format, ...);
extern TRTraceEmitFn TRTraceEmit;
extern void *TRTraceLogHandle;
extern int TRTraceReady;
void TRTraceSetUp(void);
TRTraceID TRTraceNextID(void);
int TRTraceRecording(void);

#define TR_TRACE_BEGIN(name, idvar) \
  TRTraceID idvar = 0; \
  if (__builtin_expect(TRTraceReady == 0, 0)) TRTraceSetUp(); \
  if (TRTraceEmit != 0 && TRTraceRecording()) { \
    idvar = TRTraceNextID(); \
    TRTraceEmit(TRTraceLogHandle, 1, idvar, name, ""); }
#define TR_TRACE_END(name, idvar) \
  if (idvar != 0) TRTraceEmit(TRTraceLogHandle, 2, idvar, name, "");

#endif

#endif
