/* Loading Trellis doesn't read the app's settings before its main().

   A +load in TRLoader.m messaged NSTextView, NSButton, NSWindow and
   NSApplication; a message runs NSResponder's +initialize, which reads the
   user's defaults. On GNUstep an app's settings were read before its main()
   had run, so an app that sets a damaged settings file aside first thing
   in main (aimanager-next) was too late.

   The test runs itself again as a child, with a home of its own made for
   it. GNUstep leaves a .lck folder beside the settings once it has read
   them, so the child looks for it first thing in main. Prints
   SETTINGSBEFOREMAIN OK or SETTINGSBEFOREMAIN FAILED.

   Copyright (C) 2027 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/
#import <AppKit/AppKit.h>
#import "TRLoader.h"
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

int main(int argc, char **argv)
{
  char lock[4096];
  if (argc > 1 && strcmp(argv[1], "--child") == 0)
    {
      struct stat st;
      snprintf(lock, sizeof lock, "%s/GNUstep/Defaults/.lck", getenv("GNUSTEP_HOME"));
      BOOL read = stat(lock, &st) == 0;
      printf("     at main the settings were %s\n", read ? "already read" : "not read yet");
      fflush(stdout);
      if (argc > 9) NSLog(@"%@", [TRLoader class]);   /* links Trellis; never runs */
      return read ? 1 : 0;
    }

  const char *tmp = getenv("TMPDIR");
  char home[4096], dir[4096], defaults[4096], conf[4096];
  snprintf(home, sizeof home, "%s/settings-before-main.XXXXXX", tmp && *tmp ? tmp : "/tmp");
  if (mkdtemp(home) == NULL) { printf("SETTINGSBEFOREMAIN FAILED (no scratch home)\n"); return 1; }
  snprintf(dir, sizeof dir, "%s/GNUstep", home);
  snprintf(defaults, sizeof defaults, "%s/GNUstep/Defaults", home);
  if (mkdir(dir, 0700) != 0 || mkdir(defaults, 0700) != 0) { printf("SETTINGSBEFOREMAIN FAILED (no Defaults folder)\n"); return 1; }
  /* A config file of its own: the caller's (run-headless) names its own
     Defaults folder. */
  snprintf(conf, sizeof conf, "%s/GNUstep.conf", home);
  FILE *cf = fopen(conf, "w");
  if (cf == NULL) { printf("SETTINGSBEFOREMAIN FAILED (no config file)\n"); return 1; }
  fprintf(cf, "GNUSTEP_USER_CONFIG_FILE=\nGNUSTEP_USER_DEFAULTS_DIR=%s\n", defaults);
  fclose(cf);

  /* The child's environment: this one, with its own home. */
  int n = 0;
  while (environ[n]) n++;
  char **env = calloc(n + 5, sizeof *env);
  int k = 0;
  for (int i = 0; i < n; i++)
    if (strncmp(environ[i], "HOME=", 5) && strncmp(environ[i], "GNUSTEP_HOME=", 13)
        && strncmp(environ[i], "GNUSTEP_USER_DEFAULTS_DIR=", 26) && strncmp(environ[i], "GNUSTEP_CONFIG_FILE=", 20))
      env[k++] = environ[i];
  char e1[4200], e2[4200], e3[4200], e4[4200];
  snprintf(e1, sizeof e1, "HOME=%s", home);
  snprintf(e2, sizeof e2, "GNUSTEP_HOME=%s", home);
  snprintf(e3, sizeof e3, "GNUSTEP_USER_DEFAULTS_DIR=%s", defaults);
  snprintf(e4, sizeof e4, "GNUSTEP_CONFIG_FILE=%s", conf);
  env[k++] = e1; env[k++] = e2; env[k++] = e3; env[k++] = e4; env[k] = NULL;

  char *args[] = { argv[0], "--child", NULL };
  pid_t pid;
  int status = -1;
  BOOL ran = posix_spawn(&pid, argv[0], NULL, NULL, args, env) == 0 && waitpid(pid, &status, 0) == pid;
  BOOL ok = ran && WIFEXITED(status) && WEXITSTATUS(status) == 0;
  printf("%s an app's settings aren't read before its main() (the child %s)\n", ok ? "ok  " : "FAIL",
         !ran ? "didn't run" : WIFEXITED(status) ? (WEXITSTATUS(status) ? "found them read" : "found them unread") : "crashed");

  /* Its own scratch folders only. */
  snprintf(lock, sizeof lock, "%s/.lck", defaults);
  rmdir(lock);
  unlink(conf);
  rmdir(defaults);
  rmdir(dir);
  rmdir(home);
  printf(ok ? "SETTINGSBEFOREMAIN OK\n" : "SETTINGSBEFOREMAIN FAILED\n");
  return ok ? 0 : 1;
}
