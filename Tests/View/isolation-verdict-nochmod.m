/* The isolation rule test without the inaccessible directory: it changes
   no permissions. See isolation-verdict.inc. Makefile.macos runs this one;
   the inaccessible-directory verdict is a Linux gate. */
#define TR_ISOLATION_CHMOD 0
#include "isolation-verdict.inc"
