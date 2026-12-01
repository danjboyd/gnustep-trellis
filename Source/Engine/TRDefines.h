/* TRDefines.h - portable annotation macros for Trellis's public headers.

   Trellis builds with clang on GNUstep (libobjc2) and on Apple platforms.
   GNUstep's Foundation defines some of Apple's macros as nothing
   (NS_ASSUME_NONNULL_BEGIN unless GNUSTEP_ASSUME_NONULL is set,
   NS_UNAVAILABLE, the NS_DEPRECATED family) and lacks others
   (NS_SWIFT_UI_ACTOR, NS_TYPED_EXTENSIBLE_ENUM, API_AVAILABLE), so the
   headers use these instead. Each expands to the clang attribute where the
   compiler has it and to nothing otherwise.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRDEFINES_H
#define TRELLIS_TRDEFINES_H

#ifndef __has_feature
#define __has_feature(x) 0
#endif
#ifndef __has_attribute
#define __has_attribute(x) 0
#endif

/* Pointers in a header between these are non-null unless marked
   nullable / _Nullable. */
#if __has_feature(assume_nonnull)
#define TR_ASSUME_NONNULL_BEGIN _Pragma("clang assume_nonnull begin")
#define TR_ASSUME_NONNULL_END   _Pragma("clang assume_nonnull end")
#else
#define TR_ASSUME_NONNULL_BEGIN
#define TR_ASSUME_NONNULL_END
#endif

/* C and Objective-C declarations seen from C++ keep their C names. */
#ifdef __cplusplus
#define TR_EXTERN extern "C"
#else
#define TR_EXTERN extern
#endif

/* A method that must not be called (-init on a class that needs
   arguments). */
#if __has_attribute(unavailable)
#define TR_UNAVAILABLE __attribute__((unavailable))
#define TR_UNAVAILABLE_MSG(msg) __attribute__((unavailable(msg)))
#else
#define TR_UNAVAILABLE
#define TR_UNAVAILABLE_MSG(msg)
#endif

/* Still works; the compiler warns and names the replacement. */
#if __has_attribute(deprecated)
#define TR_DEPRECATED(msg) __attribute__((deprecated(msg)))
#else
#define TR_DEPRECATED(msg)
#endif

/* The name Swift imports a declaration as. */
#if __has_attribute(swift_name)
#define TR_SWIFT_NAME(name) __attribute__((swift_name(#name)))
#else
#define TR_SWIFT_NAME(name)
#endif

/* Not imported into Swift (an ObjC convenience whose Swift name a better
   API takes). */
#if __has_attribute(availability)
#define TR_SWIFT_UNAVAILABLE __attribute__((availability(swift, unavailable)))
#else
#define TR_SWIFT_UNAVAILABLE
#endif

/* Main-thread only (Swift: @MainActor). */
#if defined(NS_SWIFT_UI_ACTOR)
#define TR_MAIN_THREAD NS_SWIFT_UI_ACTOR
#elif __has_attribute(swift_attr)
#define TR_MAIN_THREAD __attribute__((swift_attr("@MainActor")))
#else
#define TR_MAIN_THREAD
#endif

/* A family of string constants that callers may add to (Swift: a struct
   with static members). */
#if __has_attribute(swift_wrapper)
#define TR_EXTENSIBLE_STRING_ENUM __attribute__((swift_wrapper(struct)))
#else
#define TR_EXTENSIBLE_STRING_ENUM
#endif

#endif
