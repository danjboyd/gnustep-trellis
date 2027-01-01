# Trellis - responsive CSS box layout for GNUstep and Cocoa.
#
#   . scripts/env.sh      # or any GNUstep (clang, libobjc2, ARC) environment
#   make
#   make check
#
# On macOS without GNUstep, use Makefile.macos.

ifeq ($(GNUSTEP_MAKEFILES),)
  GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
ifeq ($(GNUSTEP_MAKEFILES),)
  $(error GNUstep is not set up: source GNUstep.sh or scripts/env.sh first)
endif

include $(GNUSTEP_MAKEFILES)/common.make

# make shared=no builds Trellis's own libraries as static archives. Link
# GNUstep itself dynamically all the same: gnustep-make would add -static
# to every link, and a system GNUstep ships no static libgnustep-base.
ifeq ($(shared),no)
  STATIC_LDFLAGS :=
endif

PACKAGE_NAME = Trellis
VERSION = 0.23.0

LIBRARY_NAME = libTrellisEngine libTrellis

# --- The engine: Foundation only -------------------------------------------
libTrellisEngine_OBJC_FILES = \
	Source/Engine/TRStyle.m \
	Source/Engine/TRNode.m \
	Source/Engine/TRLayout.m \
	Source/Engine/TRContainerQuery.m \
	Source/Engine/TRBindingTest.m \
	Source/Engine/TRAnchor.m \
	Source/Engine/TRRecentCache.m \
	Source/Engine/TRLint.m \
	Source/Engine/TRMarkup.m \
	Source/Engine/TRGrid.m \
	Source/Engine/TRVirtualLayout.m \
	Source/Engine/TRTrace.m \
	Source/Engine/TRElementSchema.m \
	Source/Engine/TRMotion.m \
	Source/Engine/TRGradient.m \
	Source/Engine/TRTransform.m \
	Source/Engine/TRRollDigits.m
libTrellisEngine_HEADER_FILES_DIR = Source/Engine
libTrellisEngine_HEADER_FILES_INSTALL_DIR = Trellis
libTrellisEngine_HEADER_FILES = TRDefines.h TRTypes.h TRStyle.h TRNode.h TRLint.h TRMarkup.h TRVirtualLayout.h TRElementSchema.h TrellisEngine.h

# --- The view layer: AppKit (GNUstep or Apple) --------------------------------
libTrellis_OBJC_FILES = \
	Source/View/TRBoxView.m \
	Source/View/TRViewMeasure.m \
	Source/View/TRLoader.m \
	Source/View/TRVirtualBox.m \
	Source/View/TRCanvasView.m \
	Source/View/TRTransition.m \
	Source/View/TRPaintMotion.m \
	Source/View/TRNamedMotion.m \
	Source/View/TRLayoutAction.m \
	Source/View/TRSight.m \
	Source/View/TRToolTip.m \
	Source/View/TROutlineView.m \
	Source/View/TRNavStack.m \
	Source/View/TRFocus.m \
	Source/View/TRContextMenu.m \
	Source/View/TRDrag.m \
	Source/View/TRScrolling.m \
	Source/View/TRPaneSheet.m \
	Source/View/TRSplitView.m \
	Source/View/TRInspect.m \
	Source/View/TRElementRegistry.m \
	Source/View/TRBinding.m \
	Source/View/TRRegion.m \
	Source/View/TRTelemetry.m \
	Source/View/TRIcon.m \
	Source/View/TRTextArea.m \
	Source/View/TRPopover.m \
	Source/View/TRTokenField.m \
	Source/View/TRRoles.m \
	Source/View/TRBuiltinPacks.m \
	Source/View/TRWindowHeader.m \
	Source/View/TRToast.m \
	Source/View/TRDialog.m \
	Source/View/TRPreview.m \
	Source/View/TRNotifications.m \
	Source/View/TREditableLabel.m \
	Source/View/TRSlider.m \
	Source/View/TRTableView.m \
	Source/View/TRRowSelection.m \
	Source/View/TRListSelection.m \
	Source/View/TRSwitch.m \
	Source/View/TRValueControls.m \
	Source/View/TRDatePicker.m \
	Source/View/TRBackground.m \
	Source/View/TRTransformOverlay.m \
	Source/View/TRRollingCell.m \
	Source/View/TRPress.m \
	Source/View/TRAsyncImage.m \
	Source/View/TRSurfaceStyle.m \
	Source/View/TRWrapButton.m \
	Source/View/TRToggleButton.m \
	Source/View/TRTabView.m \
	Source/View/TRTabArea.m
libTrellis_HEADER_FILES_DIR = Source/View
libTrellis_HEADER_FILES_INSTALL_DIR = Trellis
libTrellis_HEADER_FILES = TRBoxView.h TRBoxView+Testing.h TRViewMeasure.h TRLoader.h TRVirtualBox.h TRCanvasView.h TRTransition.h TRPaneSheet.h TRSplitView.h TRInspect.h TRElementRegistry.h TRInteraction.h TRIcon.h TRTextArea.h TRPopover.h TRTokenField.h TRRoles.h TRWindowHeader.h TRToast.h TRDialog.h TRPreview.h TRNotifications.h TREditableLabel.h TRSlider.h TRTableView.h TRSwitch.h TRSurfaceStyle.h TRValueControls.h TRDatePicker.h TRWrapButton.h TRGesture.h TRTabView.h TRTabArea.h TRScrolling.h TRContextMenu.h TRDrag.h TROutlineView.h TRNavStack.h TRListSelection.h
libTrellis_NEEDS_GUI = yes
libTrellis_LIBRARIES_DEPEND_UPON = -lTrellisEngine $(GUI_LIBS) $(FND_LIBS) $(OBJC_LIBS)

# --- Tools ------------------------------------------------------------------
TOOL_NAME = trellis-case trellis-lint trellis-render trellis-bench trellis-gui-bench
trellis-case_OBJC_FILES = Tools/trellis-case.m
trellis-case_TOOL_LIBS = -lTrellisEngine
trellis-bench_OBJC_FILES = Tools/trellis-bench.m
trellis-bench_TOOL_LIBS = -lTrellisEngine
trellis-lint_OBJC_FILES = Tools/trellis-lint.m
trellis-lint_TOOL_LIBS = -lTrellisEngine
trellis-render_OBJC_FILES = Tools/trellis-render.m Tools/TRSamples.m
trellis-render_TOOL_LIBS = -lTrellis -lTrellisEngine
trellis-render_NEEDS_GUI = yes
trellis-gui-bench_OBJC_FILES = Tools/trellis-gui-bench.m
trellis-gui-bench_TOOL_LIBS = -lTrellis -lTrellisEngine
trellis-gui-bench_NEEDS_GUI = yes
# Windows (MSYS2 CLANG64): trellis-render reads the profile folder through
# shell32 (its isolation check); trellis-bench reads peak memory through psapi.
ifneq ($(findstring mingw,$(GNUSTEP_TARGET_OS))$(findstring windows,$(GNUSTEP_TARGET_OS)),)
  trellis-render_TOOL_LIBS += -lshell32
  trellis-bench_TOOL_LIBS += -lpsapi -lpthread   # clock_gettime64 is in winpthreads
  trellis-gui-bench_TOOL_LIBS += -lpthread
  libTrellis_LIBRARIES_DEPEND_UPON += -lpthread   # the frame scheduler's clock_gettime (winpthreads)
endif
# Both libraries use libdispatch, so they name it: GNUstep's own flags did it
# for them until gnustep-base 1.32, and then a tool didn't link.
# (On macOS it's part of libSystem.)
ifeq ($(findstring darwin,$(GNUSTEP_TARGET_OS)),)
libTrellisEngine_LIBRARIES_DEPEND_UPON += -ldispatch
libTrellis_LIBRARIES_DEPEND_UPON += -ldispatch
endif

# --- Trellis Preview app -----------------------------------------------------
APP_NAME = TrellisPreview
TrellisPreview_OBJC_FILES = Tools/TrellisPreview/TPController.m
TrellisPreview_GUI_LIBS = -lTrellis -lTrellisEngine
TrellisPreview_MAIN_MODEL_FILE =

# override: a command-line ADDITIONAL_OBJCFLAGS (packagers pass -D flags that
# way) would otherwise replace these, giving a non-ARC build that fails.
override ADDITIONAL_OBJCFLAGS += -fobjc-arc -fblocks -Wall -Wno-unused-function
# make hot_reload=no compiles TRLoader's dev hot-reload out (release builds).
ifeq ($(hot_reload),no)
override ADDITIONAL_OBJCFLAGS += -DTR_NO_HOT_RELOAD
endif
ADDITIONAL_INCLUDE_DIRS += -ISource/Engine -ISource/View
ADDITIONAL_LIB_DIRS += -L./obj -L./$(GNUSTEP_OBJ_DIR)

include $(GNUSTEP_MAKEFILES)/library.make
include $(GNUSTEP_MAKEFILES)/tool.make
include $(GNUSTEP_MAKEFILES)/application.make

# pkg-config files, so CMake and other non-gnustep-make builds find
# Trellis (cocoa-terminal): trellis-engine.pc (Foundation only) and
# trellis.pc (AppKit, both libraries; standalone, as pkg-config drops a
# repeated -L when it merges a Requires: and -lobjc then finds the system's
# GCC runtime), in the installation domain's Libraries/pkgconfig.
# Point PKG_CONFIG_PATH there (docs/building.md). The flags are the
# installing toolchain's, from gnustep-config.
# gnustep-make's install directories already carry DESTDIR; the files
# name the real ones.
TR_PC_LIBS = $(subst //,/,$(patsubst $(DESTDIR)%,%,$(GNUSTEP_LIBRARIES)))
TR_PC_HEADERS = $(subst //,/,$(patsubst $(DESTDIR)%,%,$(GNUSTEP_HEADERS)))
TR_PC_DIR = $(DESTDIR)$(TR_PC_LIBS)/pkgconfig
# The compiler flags a user of the headers needs (defines, runtime and ARC
# options, include paths), not the build's own (-MMD, -Wall, -O2, -I.).
TR_PC_OBJCFLAGS = $$(gnustep-config --objc-flags | tr ' ' '\n' | grep -E '^-(D|I/|fobjc|fblocks|fconstant|fexceptions|pthread)' | tr '\n' ' ')
after-install::
	@mkdir -p "$(TR_PC_DIR)"
	@{ echo "Name: Trellis Engine"; \
	   echo "Description: Trellis CSS layout engine (Foundation only)"; \
	   echo "Version: $(VERSION)"; \
	   echo "Cflags: -I$(TR_PC_HEADERS) -I$(TR_PC_HEADERS)/Trellis $(TR_PC_OBJCFLAGS)-fobjc-arc"; \
	   echo "Libs: -L$(TR_PC_LIBS) -lTrellisEngine $$(gnustep-config --base-libs)"; } > "$(TR_PC_DIR)/trellis-engine.pc"
	@{ echo "Name: Trellis"; \
	   echo "Description: Trellis CSS layout, markup and role packs for AppKit"; \
	   echo "Version: $(VERSION)"; \
	   echo "Cflags: -I$(TR_PC_HEADERS) -I$(TR_PC_HEADERS)/Trellis $(TR_PC_OBJCFLAGS)-fobjc-arc"; \
	   echo "Libs: -L$(TR_PC_LIBS) -lTrellis -lTrellisEngine $$(gnustep-config --gui-libs)"; } > "$(TR_PC_DIR)/trellis.pc"
	@echo "Installed $(TR_PC_DIR)/trellis.pc and trellis-engine.pc"
after-uninstall::
	@rm -f "$(TR_PC_DIR)/trellis.pc" "$(TR_PC_DIR)/trellis-engine.pc"

# The tools link the libraries statically with shared=no, and gnustep-make
# doesn't relink a tool when only a library changed: drop tools older than
# the library they use, so they relink.
after-libTrellisEngine-all::
	@for t in obj/trellis-case obj/trellis-lint obj/trellis-render obj/trellis-bench obj/trellis-gui-bench; do \
	  for l in obj/libTrellisEngine.a obj/libTrellisEngine.so; do \
	    if [ -f $$t ] && [ -f $$l ] && [ $$l -nt $$t ]; then rm -f $$t; fi; \
	  done; \
	done
after-libTrellis-all::
	@for t in obj/trellis-render obj/trellis-bench obj/trellis-gui-bench; do \
	  for l in obj/libTrellis.a obj/libTrellis.so; do \
	    if [ -f $$t ] && [ -f $$l ] && [ $$l -nt $$t ]; then rm -f $$t; fi; \
	  done; \
	done

# gnustep-make builds the two libraries in parallel under make -j, but
# libTrellis links against libTrellisEngine: build the engine first.
libTrellis.all.library.variables: libTrellisEngine.all.library.variables

# --- Tests -------------------------------------------------------------------
# The conformance report: each failing case id, then the totals, per-suite
# rates and skip reasons.
CONF_SUMMARY = sed -n -e 's/^FAIL \([^ :]*\).*/  fail: \1/p' -e '/^PASS /,$$p'

# In the private home: any GNUstep tool that reads its user's defaults takes
# a lock there, in the real ~/GNUstep otherwise.
PRIVATE = TRELLIS_NO_DISPLAY=1 scripts/run-headless.sh env LD_LIBRARY_PATH=$(CURDIR)/obj:$$LD_LIBRARY_PATH
LINT = $(PRIVATE) ./obj/trellis-lint
CASE_RUNNER = $(PRIVATE) ./obj/trellis-case

check:: all
	@python3 -I scripts/embed-packs.py --check
	@! grep -rn 'forMode: *NSRunLoopCommonModes' Source Tools || { echo "NSRunLoopCommonModes: the distributions' gnustep-base never fires those timers; add the timer per mode"; exit 1; }
	@echo "== role packs lint clean (a <components> root is linted as a pack)"
	@for p in Resources/Packs/*/roles.trellis; do $(LINT) $$p > obj/pack-lint.log 2>&1 || { cat obj/pack-lint.log; echo "PACKLINT FAIL: $$p"; exit 1; }; done
	@$(LINT) Tests/Markup/role-packs/bad-pack.trellis > obj/pack-lint.log 2>&1 && { echo "PACKLINT FAIL: a bad pack linted clean"; exit 1; } || true
	@grep -q "4 error(s)" obj/pack-lint.log || { cat obj/pack-lint.log; echo "PACKLINT FAIL: the bad pack's four mistakes"; exit 1; }
	@$(LINT) Tests/Markup/role-packs/newer-pack.trellis > obj/pack-lint.log 2>&1 || { cat obj/pack-lint.log; echo "PACKLINT FAIL: a pack with a newer Trellis's names has errors"; exit 1; }
	@test "$$(grep -c 'pack-unknown' obj/pack-lint.log)" = 4 || { cat obj/pack-lint.log; echo "PACKLINT FAIL: a newer pack's four unknown names should be warnings"; exit 1; }
	@echo "PACKLINT OK"
	@echo "== pkg-config: install to a scratch folder, build from the .pc flags"
	@$(PRIVATE) scripts/check-pkgconfig.sh
	@bash scripts/check-dispatch-include.sh
	@bash scripts/check-volatile-domain.sh
	@bash scripts/check-sources.sh
	@bash scripts/check-version.sh
	@python3 -I scripts/check-weak-tables.py
	@echo "== engine cases"
	@$(CASE_RUNNER) Tests/Engine/cases
	@echo "== virtual layout"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/virtual-layout.m \
	  -o obj/virtual-layout -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/virtual-layout
	@echo "== custom properties"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/custom-properties.m \
	  -o obj/custom-properties -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/custom-properties
	@echo "== an element with no custom properties shares its parent's"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/custom-share.m \
	  -o obj/custom-share -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/custom-share
	@echo "== touch-target lint"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/lint-targets.m \
	  -o obj/lint-targets -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/lint-targets
	@echo "== markup parsing scale"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/markup-scale.m \
	  -o obj/markup-scale -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/markup-scale
	@echo "== selector matching"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/selector-match.m \
	  -o obj/selector-match -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/selector-match
	@echo "== scripts/env.sh keeps the caller's variables"
	@Tests/Scripts/env-sh-vars.sh
	@echo "== pack-check lints the pack in the toolchain's environment"
	@Tests/Scripts/pack-check-lint-env.sh
	@echo "== shared code doesn't lean on GNUstep-only declarations (the macOS build)"
	@$$(command -v python3 || command -v python) -I Tests/Scripts/cocoa-guards.py
	@echo "== parity compare.py (synthetic folders)"
	@$$(command -v python3 || command -v python) -I Tests/Scripts/parity-compare-regress.py
	@echo "== pe-deps.py (synthetic PE files)"
	@$$(command -v python3 || command -v python) -I Tests/Scripts/pe-deps-regress.py
	@echo "== calc() under a decimal-comma locale"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/calc-locale.m \
	  -o obj/calc-locale -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/calc-locale
	@echo "== min(), max() and clamp()"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/math-functions.m \
	  -o obj/math-functions -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/math-functions
	@echo "== container query units"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/container-units.m \
	  -o obj/container-units -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/container-units
	@echo "== subgrid"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/subgrid.m \
	  -o obj/subgrid -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/subgrid
	@echo "== anchor positioning"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/anchor.m \
	  -o obj/anchor -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/anchor
	@echo "== min() and the like: kept while a style has them"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/math-table.m \
	  -o obj/math-table -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/math-table
	@echo "== the caches have a limit"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/recent-cache.m \
	  -o obj/recent-cache -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/recent-cache
	@echo "== pixel-grid rounding stays inside the root's real bounds"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/binding-test.m \
	  -o obj/binding-test -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@LD_LIBRARY_PATH=./obj:$$LD_LIBRARY_PATH ./obj/binding-test
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/round-within.m \
	  -o obj/round-within -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/round-within
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/free-root-fits.m \
	  -o obj/free-root-fits -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/free-root-fits
	@echo "== a layout inside a measure block leaves the outer one's stamp"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/nested-stamp.m \
	  -o obj/nested-stamp -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/nested-stamp
	@echo "== logical sides in styles"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/logical-style.m \
	  -o obj/logical-style -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/logical-style
	@echo "== declarations parsed once per text"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/Engine Tests/Engine/style-cache.m \
	  -o obj/style-cache -L./obj -lTrellisEngine $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/style-cache
	@echo "== trellis-render isolation rule (synthetic stand-in tree)"
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ITools Tests/View/isolation-verdict.m \
	  -o obj/isolation-verdict $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/isolation-verdict
	@$(CC) $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ITools Tests/View/isolation-verdict-nochmod.m \
	  -o obj/isolation-verdict-nochmod $(shell gnustep-config --base-libs)
	@$(PRIVATE) ./obj/isolation-verdict-nochmod
	@echo "== accepted-but-unapplied properties (TRUnsupportedProperties in step)"
	@python3 -I Tests/Scripts/dead-properties.py
	@echo "== .trellis files (syntax, styles, bindings)"
	@$(LINT) Examples/TrellisDemo/AskDetail.trellis --owner Examples/TrellisDemo/AskDetailController.h
	@$(LINT) Examples/TrellisDemo/Settings.trellis --owner Examples/TrellisDemo/SettingsController.h
	@$(LINT) Examples/TrellisDemo/Dashboard.trellis --owner Examples/TrellisDemo/DashboardController.h
	@$(PRIVATE) Tests/Markup/run.sh
	@$(PRIVATE) scripts/check-parity-doc.sh
	@if [ -d Tests/Conformance/cases ] && [ -n "$$(ls -A Tests/Conformance/cases 2>/dev/null)" ]; then \
	  echo "== conformance (report only; does not fail the build)"; \
	  $(CASE_RUNNER) Tests/Conformance/cases | $(CONF_SUMMARY) || true; \
	fi

# Record this platform's results in docs/conformance/linux.json and
# regenerate the README table (scripts/conformance-summary.py).
# Frame replay (scripts/check-reference.py): the golden dumps in
# Tests/Reference/dumps and dogfood/frames, from either platform, laid out
# again by this engine; then a self-test that a changed geometry value in
# each dump is caught. Engine only: no display needed.
check-reference: all
	LD_LIBRARY_PATH=./obj:$$LD_LIBRARY_PATH python3 -I scripts/check-reference.py replay --runner ./obj/trellis-case
	LD_LIBRARY_PATH=./obj:$$LD_LIBRARY_PATH python3 -I scripts/check-reference.py selftest --runner ./obj/trellis-case

# The platform parity matrix (docs/windows.md): TrellisPreview open,
# resize, reload, render fidelity and isolation on a synthetic fixture.
# Results go to a new obj/parity-<time> folder (make clean removes obj).
check-parity: all
	bash Tests/Parity/run.sh "$(CURDIR)/obj/parity-$$(date +%Y%m%d-%H%M%S)"

# The 0.5.x to 0.7 migration fixture (scripts/check-migration.py): renders
# Tests/Reference/migration.trellis headless and checks the frames that
# moved. Needs Xvfb (scripts/run-headless.sh).
check-migration: all
	scripts/run-headless.sh env LD_LIBRARY_PATH=$(CURDIR)/obj:$$LD_LIBRARY_PATH python3 -I scripts/check-migration.py --render $(CURDIR)/obj/trellis-render

# Browser parity (scripts/check-html-parity.py, docs/design-html-gaps.md):
# renders Tests/Reference/html/*.trellis headless and checks them against
# what a browser lays out; known differences are listed. Needs Xvfb.
check-html-parity: all
	scripts/run-headless.sh env LD_LIBRARY_PATH=$(CURDIR)/obj:$$LD_LIBRARY_PATH python3 -I scripts/check-html-parity.py --render $(CURDIR)/obj/trellis-render

conformance-record: all
	LD_LIBRARY_PATH=./obj:$$LD_LIBRARY_PATH python3 -I scripts/conformance-summary.py record --platform linux --runner ./obj/trellis-case
	python3 -I scripts/conformance-summary.py table

# View-level checks that need a GUI: built here and run headless under
# scripts/run-headless.sh (private Xvfb and GNUSTEP_HOME). Not part of
# make check, which needs no display.
GUI_TEST_FLAGS = $(shell gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/View -ISource/Engine
GUI_TEST_LIBS = -L./obj -lTrellis -lTrellisEngine $(shell gnustep-config --gui-libs)

# TRELLIS_GUI_NOT_REQUIRED="SPLIT DRAWLEAKS-ADWAITA ...": checks a gate
# decided beforehand aren't required on this configuration (a gnustep-gui
# or gnustep-base release's own bug, or a base that ignores GNUSTEP_HOME,
# which trellis-render refuses by design). Each still runs; its output is
# kept, each line prefixed "[not required here: NAME]", and it doesn't
# change check-gui's exit status. Unset (the default): every check counts.
TRELLIS_GUI_NOT_REQUIRED ?=
tr_not_required = echo " $(TRELLIS_GUI_NOT_REQUIRED) " | grep -q " $(1) "

check-gui:: all
	@mkdir -p obj/gui-tests
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/size-for-width.m -o obj/gui-tests/size-for-width $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/preview-open-file.m -o obj/gui-tests/preview-open-file $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/key-view-loop.m -o obj/gui-tests/key-view-loop $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-tab.m -o obj/gui-tests/header-tab $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/accessibility.m -o obj/gui-tests/accessibility $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/hot-reload.m -o obj/gui-tests/hot-reload $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/key-view-hang.m -o obj/gui-tests/key-view-hang $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/dealloc-pending-layout.m -o obj/gui-tests/dealloc-pending-layout $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/virtual-box.m -o obj/gui-tests/virtual-box $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/virtual-bench.m -o obj/gui-tests/virtual-bench $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/layout-transition.m -o obj/gui-tests/layout-transition $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/disclosure-motion.m -o obj/gui-tests/disclosure-motion $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/gestures.m -o obj/gui-tests/gestures $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/negative-sizes.m -o obj/gui-tests/negative-sizes $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/icon-miss.m -o obj/gui-tests/icon-miss $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/speed-ids.m -o obj/gui-tests/speed-ids $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/first-page-tokens.m -o obj/gui-tests/first-page-tokens $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/layer-defaults.m -o obj/gui-tests/layer-defaults $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/state-tokens.m -o obj/gui-tests/state-tokens $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/trellis-class.m -o obj/gui-tests/trellis-class $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/row-class.m -o obj/gui-tests/row-class $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/load-twice.m -o obj/gui-tests/load-twice $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/hosted-restyle.m -o obj/gui-tests/hosted-restyle $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/date-picker.m -o obj/gui-tests/date-picker $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/date-calendar.m -o obj/gui-tests/date-calendar $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/popover-rect.m -o obj/gui-tests/popover-rect $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/popover-keyboard.m -o obj/gui-tests/popover-keyboard $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/gradients.m -o obj/gui-tests/gradients $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/async-images.m -o obj/gui-tests/async-images $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/transform.m -o obj/gui-tests/transform $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/spring.m -o obj/gui-tests/spring $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/rolling-numbers.m -o obj/gui-tests/rolling-numbers $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/press.m -o obj/gui-tests/press $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/virtual-across.m -o obj/gui-tests/virtual-across $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/virtual-hgrid.m -o obj/gui-tests/virtual-hgrid $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/virtual-late.m -o obj/gui-tests/virtual-late $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/virtual-follow.m -o obj/gui-tests/virtual-follow $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/virtual-folds.m -o obj/gui-tests/virtual-folds $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/virtual-objects.m -o obj/gui-tests/virtual-objects $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/value-controls.m -o obj/gui-tests/value-controls $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/drag.m -o obj/gui-tests/drag $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/each-order.m -o obj/gui-tests/each-order $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/template-owner.m -o obj/gui-tests/template-owner $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/virtual-restyle.m -o obj/gui-tests/virtual-restyle $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/node-lookup.m -o obj/gui-tests/node-lookup $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/row-component.m -o obj/gui-tests/row-component $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/token-colour.m -o obj/gui-tests/token-colour $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/canvas-css.m -o obj/gui-tests/canvas-css $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/runloop-timers.m -o obj/gui-tests/runloop-timers $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/rich-text.m -o obj/gui-tests/rich-text $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/link-cursor-rects.m -o obj/gui-tests/link-cursor-rects $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/link-widths.m -o obj/gui-tests/link-widths $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/role-scroll-props.m -o obj/gui-tests/role-scroll-props $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/code-block.m -o obj/gui-tests/code-block $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/find-view-scroll.m -o obj/gui-tests/find-view-scroll $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/box-paint.m -o obj/gui-tests/box-paint $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/settings-before-main.m -o obj/gui-tests/settings-before-main $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/repaint.m -o obj/gui-tests/repaint $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/hatch-clip.m -o obj/gui-tests/hatch-clip $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/text-measure.m -o obj/gui-tests/text-measure $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/api-compat.m -o obj/gui-tests/api-compat $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/apply-skip.m -o obj/gui-tests/apply-skip $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/scroll-root-layout.m -o obj/gui-tests/scroll-root-layout $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/split-fold-loop.m -o obj/gui-tests/split-fold-loop $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/schedule.m -o obj/gui-tests/schedule $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/resize-fresh.m -o obj/gui-tests/resize-fresh $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/template-compile.m -o obj/gui-tests/template-compile $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/async-load.m -o obj/gui-tests/async-load $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/split.m -o obj/gui-tests/split $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/split-round.m -o obj/gui-tests/split-round $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/segmented.m -o obj/gui-tests/segmented $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/segmented-titles.m -o obj/gui-tests/segmented-titles $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/label-cell-copy.m -o obj/gui-tests/label-cell-copy $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/row-restyle.m -o obj/gui-tests/row-restyle $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/segment-click-focus.m -o obj/gui-tests/segment-click-focus $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/inspect.m -o obj/gui-tests/inspect $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/inspect-dump.m -o obj/gui-tests/inspect-dump $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/registry.m -o obj/gui-tests/registry $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/scroll-grow.m -o obj/gui-tests/scroll-grow $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/scroll-subclass.m -o obj/gui-tests/scroll-subclass $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/components.m -o obj/gui-tests/components $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/agent-safety.m -o obj/gui-tests/agent-safety $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/binding.m -o obj/gui-tests/binding $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/bind-state.m -o obj/gui-tests/bind-state $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/binding-path.m -o obj/gui-tests/binding-path $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/bind-value.m -o obj/gui-tests/bind-value $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/bind-var.m -o obj/gui-tests/bind-var $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/if-each.m -o obj/gui-tests/if-each $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/coalesce.m -o obj/gui-tests/coalesce $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/component-state.m -o obj/gui-tests/component-state $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/transition.m -o obj/gui-tests/transition $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/keyframes.m -o obj/gui-tests/keyframes $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/parity-doc.m -o obj/gui-tests/parity-doc $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/button-key.m -o obj/gui-tests/button-key $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/context-menu.m -o obj/gui-tests/context-menu $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/tooltip.m -o obj/gui-tests/tooltip $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/focus.m -o obj/gui-tests/focus $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/outline.m -o obj/gui-tests/outline $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/nav-stack.m -o obj/gui-tests/nav-stack $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/sticky-headers.m -o obj/gui-tests/sticky-headers $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/animate-changes.m -o obj/gui-tests/animate-changes $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/named-motion.m -o obj/gui-tests/named-motion $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/motion-tokens.m -o obj/gui-tests/motion-tokens $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/container-units.m -o obj/gui-tests/container-units $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/anchor.m -o obj/gui-tests/anchor-view $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/layout-action.m -o obj/gui-tests/layout-action $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/scroll-action.m -o obj/gui-tests/scroll-action $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/swap.m -o obj/gui-tests/swap $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/telemetry.m -o obj/gui-tests/telemetry $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/icons.m -o obj/gui-tests/icons $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/compose.m -o obj/gui-tests/compose $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/popover.m -o obj/gui-tests/popover $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/tokens.m -o obj/gui-tests/tokens $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/outlets.m -o obj/gui-tests/outlets $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/roles.m -o obj/gui-tests/roles $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/tag-narrow.m -o obj/gui-tests/tag-narrow $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/label-ellipsis.m -o obj/gui-tests/label-ellipsis $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/icon-colour-change.m -o obj/gui-tests/icon-colour-change $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/token-controls.m -o obj/gui-tests/token-controls $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/dynamic-colours.m -o obj/gui-tests/dynamic-colours $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/placeholder-colour.m -o obj/gui-tests/placeholder-colour $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/icon-roundtrip.m -o obj/gui-tests/icon-roundtrip $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/link-decoration.m -o obj/gui-tests/link-decoration $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/tone-roles.m -o obj/gui-tests/tone-roles $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/dim-contrast.m -o obj/gui-tests/dim-contrast $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/status-mark.m -o obj/gui-tests/status-mark $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/role-added-view.m -o obj/gui-tests/role-added-view $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/binding-conditions.m -o obj/gui-tests/binding-conditions $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/visible-action.m -o obj/gui-tests/visible-action $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/open-action.m -o obj/gui-tests/open-action $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/list-selection.m -o obj/gui-tests/list-selection $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/disabled-row.m -o obj/gui-tests/disabled-row $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/open-menu.m -o obj/gui-tests/open-menu $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/size-window.m -o obj/gui-tests/size-window $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/role-prop-layout.m -o obj/gui-tests/role-prop-layout $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/card-parts.m -o obj/gui-tests/card-parts $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/pane-sheet.m -o obj/gui-tests/pane-sheet $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/reparent-colours.m -o obj/gui-tests/reparent-colours $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/button-colour-reset.m -o obj/gui-tests/button-colour-reset $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/png-near.m -o obj/gui-tests/png-near $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/roles-parse-once.m -o obj/gui-tests/roles-parse-once $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/canvas.m -o obj/gui-tests/canvas $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/canvas-drag.m -o obj/gui-tests/canvas-drag $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/canvas-anchor.m -o obj/gui-tests/canvas-anchor $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/canvas-zoom.m -o obj/gui-tests/canvas-zoom $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/icon-contexts.m -o obj/gui-tests/icon-contexts $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/leaf-restyle.m -o obj/gui-tests/leaf-restyle $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/canvas-virtual.m -o obj/gui-tests/canvas-virtual $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/canvas-redraw.m -o obj/gui-tests/canvas-redraw $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/focus-ring.m -o obj/gui-tests/focus-ring $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/canvas-fill.m -o obj/gui-tests/canvas-fill $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/button-hover.m -o obj/gui-tests/button-hover $(GUI_TEST_LIBS) -lX11
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/nav-states.m -o obj/gui-tests/nav-states $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/split-overlay.m -o obj/gui-tests/split-overlay $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/split-autosave.m -o obj/gui-tests/split-autosave $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/fold-slide.m -o obj/gui-tests/fold-slide $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/paint-effects.m -o obj/gui-tests/paint-effects $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/pulse-unseen.m -o obj/gui-tests/pulse-unseen $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/canvas-connector.m -o obj/gui-tests/canvas-connector $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/hover-states.m -o obj/gui-tests/hover-states $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/transitions.m -o obj/gui-tests/transitions $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/flat-press.m -o obj/gui-tests/flat-press $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/activating-click.m -o obj/gui-tests/activating-click $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/canvas-bench.m -o obj/gui-tests/canvas-bench $(GUI_TEST_LIBS) -lX11
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header.m -o obj/gui-tests/header $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-bar.m -o obj/gui-tests/header-bar $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-kinds.m -o obj/gui-tests/header-kinds $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-overflow.m -o obj/gui-tests/header-overflow $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-narrow.m -o obj/gui-tests/header-narrow $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-toolbar-overflow.m -o obj/gui-tests/header-toolbar-overflow $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-keep-primaries.m -o obj/gui-tests/header-keep-primaries $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-search-shrink.m -o obj/gui-tests/header-search-shrink $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-min-width.m -o obj/gui-tests/header-min-width $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-search-overflow.m -o obj/gui-tests/header-search-overflow $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-search-keys.m -o obj/gui-tests/header-search-keys $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-presentation.m -o obj/gui-tests/header-presentation $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-overflow-route.m -o obj/gui-tests/header-overflow-route $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/focus-scroll.m -o obj/gui-tests/focus-scroll $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/surface-style.m -o obj/gui-tests/surface-style $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/toast.m -o obj/gui-tests/toast $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/toast-overpaint.m -o obj/gui-tests/toast-overpaint $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/dialog.m -o obj/gui-tests/dialog $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/dialog-transient.m -o obj/gui-tests/dialog-transient $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/dialog-modal.m -o obj/gui-tests/dialog-modal $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/dialog-focus.m -o obj/gui-tests/dialog-focus $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/dialog-follow.m -o obj/gui-tests/dialog-follow $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/segmented-frame.m -o obj/gui-tests/segmented-frame $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/segmented-height.m -o obj/gui-tests/segmented-height $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/action-bar.m -o obj/gui-tests/action-bar $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/word-keys.m -o obj/gui-tests/word-keys $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/fallback-recursion.m -o obj/gui-tests/fallback-recursion $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/textarea-dealloc.m -o obj/gui-tests/textarea-dealloc $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/draw-leaks.m -o obj/gui-tests/draw-leaks $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/disabled.m -o obj/gui-tests/disabled $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/direction.m -o obj/gui-tests/direction $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/rtl-mirror.m -o obj/gui-tests/rtl-mirror $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/placed-notes.m -o obj/gui-tests/placed-notes $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/return-documents.m -o obj/gui-tests/return-documents $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/rtl-scroller.m -o obj/gui-tests/rtl-scroller $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/scroll-pixel-grid.m -o obj/gui-tests/scroll-pixel-grid $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/whole-pixels.m -o obj/gui-tests/whole-pixels $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/scroll-follow-end.m -o obj/gui-tests/scroll-follow-end $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/popup-empty.m -o obj/gui-tests/popup-empty $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/popup-arrows.m -o obj/gui-tests/popup-arrows $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/scroll-overlay.m -o obj/gui-tests/scroll-overlay $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/scroll-border.m -o obj/gui-tests/scroll-border $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/launch-focus.m -o obj/gui-tests/launch-focus $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/footprint.m -o obj/gui-tests/footprint $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/source-lifetime.m -o obj/gui-tests/source-lifetime $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/hide-show.m -o obj/gui-tests/hide-show $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/app-properties.m -o obj/gui-tests/app-properties $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/textarea-return.m -o obj/gui-tests/textarea-return $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/menu-button.m -o obj/gui-tests/menu-button $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/popup-narrow.m -o obj/gui-tests/popup-narrow $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/rect-in.m -o obj/gui-tests/rect-in $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/press-lost.m -o obj/gui-tests/press-lost $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/menu-edge.m -o obj/gui-tests/menu-edge $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/textview-leak.m -o obj/gui-tests/textview-leak $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/rich-text-element.m -o obj/gui-tests/rich-text-element $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/scroll-fit.m -o obj/gui-tests/scroll-fit $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/focus-every-control.m -o obj/gui-tests/focus-every-control $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/template-icon-cache.m -o obj/gui-tests/template-icon-cache $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/textarea-paste.m -o obj/gui-tests/textarea-paste $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-autosave.m -o obj/gui-tests/header-autosave $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-replace.m -o obj/gui-tests/header-replace $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/header-keep-row.m -o obj/gui-tests/header-keep-row $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/divider-style.m -o obj/gui-tests/divider-style $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/split-grip.m -o obj/gui-tests/split-grip $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/split-rtl.m -o obj/gui-tests/split-rtl $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/split-edge-line.m -o obj/gui-tests/split-edge-line $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/preview.m -o obj/gui-tests/preview $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/notifications.m -o obj/gui-tests/notifications $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/editable-label.m -o obj/gui-tests/editable-label $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/table-edit.m -o obj/gui-tests/table-edit $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/edit-rows.m -o obj/gui-tests/edit-rows $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/field-rows.m -o obj/gui-tests/field-rows $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/slider-marks.m -o obj/gui-tests/slider-marks $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/virtual-keys.m -o obj/gui-tests/virtual-keys $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/virtual-scroller-width.m -o obj/gui-tests/virtual-scroller-width $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/virtual-autohide-fit.m -o obj/gui-tests/virtual-autohide-fit $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/scroll-rest.m -o obj/gui-tests/scroll-rest $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/field-edge-scale.m -o obj/gui-tests/field-edge-scale $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/virtual-scroller-explicit.m -o obj/gui-tests/virtual-scroller-explicit $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/table.m -o obj/gui-tests/table $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/table-fill.m -o obj/gui-tests/table-fill $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/progress-motion.m -o obj/gui-tests/progress-motion $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/escape-steps.m -o obj/gui-tests/escape-steps $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/focus-ring-overlay.m -o obj/gui-tests/focus-ring-overlay $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/focus-ring-quiet.m -o obj/gui-tests/focus-ring-quiet $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/focus-ring-follows.m -o obj/gui-tests/focus-ring-follows $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/focus-visible.m -o obj/gui-tests/focus-visible $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/keyboard-sweep.m -o obj/gui-tests/keyboard-sweep $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/label-cache.m -o obj/gui-tests/label-cache $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/selectable-label.m -o obj/gui-tests/selectable-label $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/canvas-veil.m -o obj/gui-tests/canvas-veil $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/tab-view.m -o obj/gui-tests/tab-view $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/tab-setframe.m -o obj/gui-tests/tab-setframe $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/tab-parts.m -o obj/gui-tests/tab-parts $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/pack-newer.m -o obj/gui-tests/pack-newer $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/tab-area.m -o obj/gui-tests/tab-area $(GUI_TEST_LIBS)
	@$(CC) $(GUI_TEST_FLAGS) Tests/View/tab-reorder.m -o obj/gui-tests/tab-reorder $(GUI_TEST_LIBS)
	@echo "== view checks (headless)"
	@export LD_LIBRARY_PATH=./obj:$$LD_LIBRARY_PATH; status=0; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/size-for-width > obj/gui-tests/hook.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/hook.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/preview-open-file $(CURDIR)/Examples/TrellisDemo/Settings.trellis > obj/gui-tests/openfile.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/openfile.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/key-view-loop > obj/gui-tests/keyview.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/keyview.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-tab > obj/gui-tests/header-tab.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-tab.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/key-view-hang > obj/gui-tests/keyhang.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/keyhang.log; then echo "KEYHANG FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/keyhang.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/accessibility > obj/gui-tests/a11y.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/a11y.log; then echo "A11Y FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/a11y.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/hot-reload > obj/gui-tests/hotreload.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/hotreload.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/dealloc-pending-layout > obj/gui-tests/dealloc.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/dealloc.log; then echo "DEALLOC FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/dealloc.log | tail -1; \
	  NSZombieEnabled=YES timeout 120 scripts/run-headless.sh obj/gui-tests/virtual-box > obj/gui-tests/virtual.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/virtual.log; then echo "VIRTUALBOX FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/layout-transition > obj/gui-tests/transition.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/transition.log; then echo "TRANSITION FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/transition.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/disclosure-motion > obj/gui-tests/disclosure-motion.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/disclosure-motion.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/gestures > obj/gui-tests/gestures.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/gestures.log; then echo "GESTURES FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/gestures.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/negative-sizes > obj/gui-tests/negsizes.log 2>&1 || status=1; \
	  if grep -q "given negative" obj/gui-tests/negsizes.log; then echo "NEGATIVE-SIZES FAIL: GNUstep warned of a negative frame"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/negsizes.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/icon-miss > obj/gui-tests/icon-miss.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/icon-miss.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/speed-ids > obj/gui-tests/speed-ids.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/speed-ids.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/first-page-tokens > obj/gui-tests/first-page-tokens.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/first-page-tokens.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/layer-defaults > obj/gui-tests/layer-defaults.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/layer-defaults.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/state-tokens > obj/gui-tests/state-tokens.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/state-tokens.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/trellis-class > obj/gui-tests/trellis-class.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/trellis-class.log; then echo "TRELLISCLASS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/trellis-class.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/row-class > obj/gui-tests/row-class.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/row-class.log; then echo "ROWCLASS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/row-class.log | grep -E "^FAIL|ROWCLASS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/load-twice > obj/gui-tests/load-twice.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/load-twice.log; then echo "LOADTWICE FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/load-twice.log | grep -E "^FAIL|LOADTWICE"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/hosted-restyle > obj/gui-tests/hosted-restyle.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/hosted-restyle.log; then echo "HOSTEDRESTYLE FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/hosted-restyle.log | grep -E "^FAIL|HOSTEDRESTYLE"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/date-picker > obj/gui-tests/date-picker.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/date-picker.log; then echo "DATEPICKER FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/date-picker.log | grep -E "^FAIL|DATEPICKER"; \
	  LC_ALL=en_US.UTF-8 NSZombieEnabled=YES timeout 90 scripts/run-headless.sh obj/gui-tests/date-calendar > obj/gui-tests/date-calendar.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/date-calendar.log; then echo "DATECALENDAR FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/date-calendar.log | grep -E "^FAIL|DATECALENDAR"; \
	  LC_ALL=de_DE.UTF-8 NSZombieEnabled=YES timeout 90 scripts/run-headless.sh obj/gui-tests/date-calendar > obj/gui-tests/date-calendar-monday.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/date-calendar-monday.log; then echo "DATECALENDAR FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/date-calendar-monday.log | grep -E "^FAIL|DATECALENDAR"; \
	  LC_ALL=en_US.UTF-8 NSZombieEnabled=YES timeout 90 scripts/run-headless.sh obj/gui-tests/date-calendar -GSScaleFactor 1.5 > obj/gui-tests/date-calendar-15x.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/date-calendar-15x.log; then echo "DATECALENDAR FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/date-calendar-15x.log | grep -E "^FAIL|DATECALENDAR"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/popover-rect > obj/gui-tests/popover-rect.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/popover-rect.log; then echo "POPOVERRECT FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/popover-rect.log | grep -E "^FAIL|POPOVERRECT"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/popover-keyboard > obj/gui-tests/popover-keyboard.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/popover-keyboard.log; then echo "POPOVERKEYS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/popover-keyboard.log | grep -E "^FAIL|POPOVERKEYS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/gradients > obj/gui-tests/gradients.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/gradients.log; then echo "GRADIENTS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/gradients.log | grep -E "^FAIL|GRADIENTS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/async-images > obj/gui-tests/async-images.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/async-images.log; then echo "ASYNCIMAGES FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/async-images.log | grep -E "^FAIL|ASYNCIMAGES"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/transform > obj/gui-tests/transform.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/transform.log; then echo "TRANSFORM FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/transform.log | grep -E "^FAIL|TRANSFORM"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/spring > obj/gui-tests/spring.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/spring.log; then echo "SPRING FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/spring.log | grep -E "^FAIL|SPRING"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/rolling-numbers > obj/gui-tests/rolling-numbers.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/rolling-numbers.log; then echo "ROLLINGNUMBERS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/rolling-numbers.log | grep -E "^FAIL|ROLLINGNUMBERS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/press > obj/gui-tests/press.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/press.log; then echo "PRESS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/press.log | grep -E "^FAIL|PRESS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/virtual-across > obj/gui-tests/virtual-across.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/virtual-across.log; then echo "VIRTUALACROSS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-across.log | grep -E "^FAIL|VIRTUALACROSS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/virtual-hgrid > obj/gui-tests/virtual-hgrid.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/virtual-hgrid.log; then echo "VIRTUALHGRID FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-hgrid.log | grep -E "^FAIL|VIRTUALHGRID"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/virtual-late > obj/gui-tests/virtual-late.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/virtual-late.log; then echo "VIRTUALLATE FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-late.log | grep -E "^FAIL|VIRTUALLATE"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/virtual-follow > obj/gui-tests/virtual-follow.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/virtual-follow.log; then echo "VIRTUALFOLLOW FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-follow.log | grep -E "^FAIL|VIRTUALFOLLOW"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/virtual-folds > obj/gui-tests/virtual-folds.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/virtual-folds.log; then echo "VIRTUALFOLDS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-folds.log | grep -E "^FAIL|VIRTUALFOLDS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/virtual-objects > obj/gui-tests/virtual-objects.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/virtual-objects.log; then echo "VIRTUALOBJECTS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-objects.log | grep -E "^FAIL|VIRTUALOBJECTS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/value-controls > obj/gui-tests/value-controls.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/value-controls.log; then echo "VALUECONTROLS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/value-controls.log | grep -E "^FAIL|VALUECONTROLS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/drag > obj/gui-tests/drag.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/drag.log; then echo "DRAG FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/drag.log | grep -E "^FAIL|DRAG"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/each-order > obj/gui-tests/each-order.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/each-order.log; then echo "EACHORDER FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/each-order.log | grep -E "^FAIL|EACHORDER"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/template-owner > obj/gui-tests/template-owner.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/template-owner.log; then echo "TEMPLATEOWNER FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/template-owner.log | grep -E "^FAIL|TEMPLATEOWNER"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/virtual-restyle > obj/gui-tests/virtual-restyle.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/virtual-restyle.log; then echo "VIRTUALRESTYLE FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-restyle.log | grep -E "^FAIL|VIRTUALRESTYLE"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/node-lookup > obj/gui-tests/node-lookup.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/node-lookup.log; then echo "NODELOOKUP FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/node-lookup.log | grep -E "^FAIL|NODELOOKUP"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/row-component > obj/gui-tests/row-component.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/row-component.log; then echo "ROWCOMPONENT FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/row-component.log | grep -E "^FAIL|ROWCOMPONENT"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/token-colour > obj/gui-tests/token-colour.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/token-colour.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/canvas-css > obj/gui-tests/canvas-css.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/canvas-css.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/runloop-timers > obj/gui-tests/rltimers.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/rltimers.log; then echo "RUNLOOP-TIMERS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/rltimers.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/rich-text > obj/gui-tests/richtext.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/richtext.log; then echo "RICHTEXT FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/richtext.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/link-cursor-rects > obj/gui-tests/link-cursor-rects.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/link-cursor-rects.log | grep -E "^FAIL|LINKCURSORS"; \
	  for f in 1 1.5; do \
	    timeout 120 scripts/run-headless.sh obj/gui-tests/link-widths -GSScaleFactor $$f > obj/gui-tests/link-widths-$$f.log 2>&1 || status=1; \
	    grep -v _NET_WORKAREA obj/gui-tests/link-widths-$$f.log | grep -E "^FAIL|LINKWIDTHS"; \
	  done; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/role-scroll-props > obj/gui-tests/role-scroll-props.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/role-scroll-props.log | grep -E "^FAIL|ROLESCROLL"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/code-block > obj/gui-tests/code-block.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/code-block.log | grep -E "^FAIL|CODEBLOCK"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/find-view-scroll > obj/gui-tests/findview.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/findview.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/box-paint > obj/gui-tests/boxpaint.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/boxpaint.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/settings-before-main > obj/gui-tests/settings-before-main.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/settings-before-main.log | grep -E "^FAIL|SETTINGSBEFOREMAIN"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/repaint > obj/gui-tests/repaint.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/repaint.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/hatch-clip > obj/gui-tests/hatch-clip.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/hatch-clip.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/text-measure > obj/gui-tests/textmeasure.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/textmeasure.log | tail -1; \
	  NSZombieEnabled=YES timeout 120 scripts/run-headless.sh obj/gui-tests/api-compat > obj/gui-tests/apicompat.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/apicompat.log; then echo "APICOMPAT FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/apicompat.log | tail -1; \
	  NSZombieEnabled=YES timeout 120 scripts/run-headless.sh obj/gui-tests/apply-skip > obj/gui-tests/applyskip.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/applyskip.log; then echo "APPLYSKIP FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/applyskip.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/scroll-root-layout > obj/gui-tests/scrollroot.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/scrollroot.log; then echo "SCROLLROOT FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/scrollroot.log | grep -E "^FAIL|SCROLLROOT"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/split-fold-loop > obj/gui-tests/splitfold.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/splitfold.log | grep -E "^FAIL|SPLITFOLD"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/schedule > obj/gui-tests/schedule.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/schedule.log; then echo "SCHEDULE FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/schedule.log | grep -E "^FAIL|SCHEDULE"; \
	  NSZombieEnabled=YES timeout 300 scripts/run-headless.sh obj/gui-tests/resize-fresh Tests/View/split-drawer.trellis Tests/Markup/good/app-starter-form.trellis Tests/Markup/good/roles.trellis $$(find dogfood Examples -name "*.trellis" | sort) > obj/gui-tests/resizefresh.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/resizefresh.log; then echo "RESIZEFRESH FAIL: message sent to a freed object"; status=1; fi; \
	  grep -E "^FAIL|RESIZEFRESH" obj/gui-tests/resizefresh.log; \
	  echo "== large text: the same screens at an 18pt system font (1.5x)"; \
	  timeout 300 scripts/run-headless.sh obj/gui-tests/resize-fresh Tests/View/split-drawer.trellis Tests/Markup/good/app-starter-form.trellis Tests/Markup/good/roles.trellis $$(find dogfood Examples -name "*.trellis" | sort) -NSFontSize 18 2>&1 | head -c 200000 > obj/gui-tests/resizefresh-large.log; \
	  grep -q "RESIZEFRESH OK" obj/gui-tests/resizefresh-large.log || status=1; \
	  grep -E "^FAIL|RESIZEFRESH" obj/gui-tests/resizefresh-large.log; \
	  NSZombieEnabled=YES timeout 120 scripts/run-headless.sh obj/gui-tests/template-compile > obj/gui-tests/templatecompile.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/templatecompile.log; then echo "TEMPLATECOMPILE FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/templatecompile.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/async-load > obj/gui-tests/asyncload.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/asyncload.log; then echo "ASYNCLOAD FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/asyncload.log | tail -1; \
	  if $(call tr_not_required,SPLIT); then { status=0; NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/split > obj/gui-tests/split.log 2>&1 || status=1; if grep -q "deallocated instance" obj/gui-tests/split.log; then echo "SPLIT FAIL: message sent to a freed object"; status=1; fi; grep -v _NET_WORKAREA obj/gui-tests/split.log | tail -1; } 2>&1 | sed "s/^/[not required here: SPLIT] /"; else \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/split > obj/gui-tests/split.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/split.log; then echo "SPLIT FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/split.log | tail -1; \
	  true; fi; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/split-round > obj/gui-tests/split-round.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/split-round.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/segmented > obj/gui-tests/segmented.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/segmented.log; then echo "SEGMENTED FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/segmented.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/segmented-titles > obj/gui-tests/segmented-titles.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/segmented-titles.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/label-cell-copy > obj/gui-tests/label-cell-copy.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/label-cell-copy.log; then echo "LABELCOPY FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/label-cell-copy.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/row-restyle > obj/gui-tests/row-restyle.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/row-restyle.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/segment-click-focus > obj/gui-tests/segment-click-focus.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/segment-click-focus.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/action-bar > obj/gui-tests/action-bar.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/action-bar.log; then echo "ACTIONBAR FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/action-bar.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/action-bar -GSScaleFactor 2 > obj/gui-tests/action-bar-2x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/action-bar-2x.log | tail -1 | sed 's/^/2x: /'; \
	  NSZombieEnabled=YES timeout 90 scripts/run-headless.sh obj/gui-tests/inspect > obj/gui-tests/inspect.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/inspect.log; then echo "INSPECT FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/inspect.log | grep -E "^FAIL|^timing|INSPECT"; \
	  if $(call tr_not_required,INSPECTPARITY); then { status=0; python3 -I Tests/View/inspect-parity.py > obj/gui-tests/inspectparity.log 2>&1 || status=1; grep -E "^FAIL|INSPECTPARITY" obj/gui-tests/inspectparity.log; } 2>&1 | sed "s/^/[not required here: INSPECTPARITY] /"; else \
	  python3 -I Tests/View/inspect-parity.py > obj/gui-tests/inspectparity.log 2>&1 || status=1; \
	  grep -E "^FAIL|INSPECTPARITY" obj/gui-tests/inspectparity.log; \
	  true; fi; \
	  NSZombieEnabled=YES timeout 90 scripts/run-headless.sh obj/gui-tests/registry > obj/gui-tests/registry.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/registry.log; then echo "REGISTRY FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/registry.log | grep -E "^FAIL|REGISTRY"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/scroll-grow > obj/gui-tests/scrollgrow.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/scrollgrow.log; then echo "SCROLLGROW FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/scrollgrow.log | grep -E "^FAIL|SCROLLGROW"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/scroll-subclass > obj/gui-tests/scrollsubclass.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/scrollsubclass.log; then echo "SCROLLSUBCLASS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/scrollsubclass.log | grep -E "^FAIL|SCROLLSUBCLASS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/components > obj/gui-tests/components.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/components.log; then echo "COMPONENTS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/components.log | grep -E "^FAIL|COMPONENTS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/agent-safety > obj/gui-tests/agentsafe.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/agentsafe.log; then echo "AGENTSAFE FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/agentsafe.log | grep -E "^FAIL|AGENTSAFE"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/binding > obj/gui-tests/binding.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/binding.log; then echo "BINDING FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/binding.log | grep -E "^FAIL|BINDING"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/bind-state > obj/gui-tests/bind-state.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/bind-state.log; then echo "BINDSTATE FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/bind-state.log | grep -E "^FAIL|BINDSTATE"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/binding-path > obj/gui-tests/binding-path.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/binding-path.log; then echo "BINDINGPATH FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/binding-path.log | grep -E "^FAIL|BINDINGPATH"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/bind-value > obj/gui-tests/bind-value.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/bind-value.log; then echo "BINDVALUE FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/bind-value.log | grep -E "^FAIL|BINDVALUE"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/bind-var > obj/gui-tests/bind-var.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/bind-var.log; then echo "BINDVAR FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/bind-var.log | grep -E "^FAIL|BINDVAR"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/if-each > obj/gui-tests/if-each.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/if-each.log; then echo "IFEACH FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/if-each.log | grep -E "^FAIL|IFEACH"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/coalesce > obj/gui-tests/coalesce.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/coalesce.log; then echo "COALESCE FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/coalesce.log | grep -E "^FAIL|COALESCE"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/component-state > obj/gui-tests/component-state.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/component-state.log; then echo "COMPONENTSTATE FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/component-state.log | grep -E "^FAIL|COMPONENTSTATE"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/keyframes > obj/gui-tests/keyframes.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/keyframes.log; then echo "KEYFRAMES FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/keyframes.log | grep -E "^FAIL|KEYFRAMES"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/parity-doc > obj/gui-tests/parity-doc.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/parity-doc.log; then echo "PARITY-DOC FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/parity-doc.log | grep -E "^FAIL|PARITY-DOC"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/button-key > obj/gui-tests/button-key.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/button-key.log; then echo "BUTTON-KEY FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/button-key.log | grep -E "^FAIL|BUTTON-KEY"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/context-menu > obj/gui-tests/context-menu.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/context-menu.log; then echo "CONTEXT-MENU FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/context-menu.log | grep -E "^FAIL|CONTEXT-MENU"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/tooltip > obj/gui-tests/tooltip.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/tooltip.log; then echo "TOOLTIP FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/tooltip.log | grep -E "^FAIL|TOOLTIP"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/focus > obj/gui-tests/focus.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/focus.log; then echo "FOCUS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/focus.log | grep -E "^FAIL|FOCUS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/outline > obj/gui-tests/outline.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/outline.log; then echo "OUTLINE FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/outline.log | grep -E "^FAIL|OUTLINE"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/nav-stack > obj/gui-tests/nav-stack.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/nav-stack.log; then echo "NAVSTACK FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/nav-stack.log | grep -E "^FAIL|NAVSTACK"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/sticky-headers > obj/gui-tests/sticky-headers.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/sticky-headers.log; then echo "STICKY FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/sticky-headers.log | grep -E "^FAIL|^SKIP|STICKY"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/sticky-headers -GSScaleFactor 1.5 > obj/gui-tests/sticky-headers-15x.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/sticky-headers-15x.log; then echo "STICKY FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/sticky-headers-15x.log | grep -E "^FAIL|^SKIP|STICKY" | sed 's/^/1.5x: /'; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/animate-changes > obj/gui-tests/animate-changes.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/animate-changes.log; then echo "ANIMATECHANGES FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/animate-changes.log | grep -E "^FAIL|ANIMATECHANGES"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/motion-tokens > obj/gui-tests/motion-tokens.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/motion-tokens.log; then echo "MOTIONTOKENS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/motion-tokens.log | grep -E "^FAIL|MOTIONTOKENS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/container-units > obj/gui-tests/container-units.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/container-units.log; then echo "CQVIEW FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/container-units.log | grep -E "^FAIL|CQVIEW"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/anchor-view > obj/gui-tests/anchor-view.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/anchor-view.log; then echo "ANCHORVIEW FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/anchor-view.log | grep -E "^FAIL|ANCHORVIEW"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/layout-action > obj/gui-tests/layout-action.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/layout-action.log; then echo "LAYOUTACTION FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/layout-action.log | grep -E "^FAIL|LAYOUTACTION"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/scroll-action > obj/gui-tests/scroll-action.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/scroll-action.log; then echo "SCROLLACTION FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/scroll-action.log | grep -E "^FAIL|SCROLLACTION"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/named-motion > obj/gui-tests/named-motion.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/named-motion.log; then echo "NAMEDMOTION FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/named-motion.log | grep -E "^FAIL|NAMEDMOTION"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/named-motion -GSScaleFactor 1.5 > obj/gui-tests/named-motion-15x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/named-motion-15x.log | grep -E "^FAIL|NAMEDMOTION" | sed 's/^/1.5x: /'; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/transition > obj/gui-tests/transition.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/transition.log; then echo "CSSTRANSITION FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/transition.log | grep -E "^FAIL|CSSTRANSITION"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/transition -GSScaleFactor 1.5 > obj/gui-tests/transition-15x.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/transition-15x.log; then echo "CSSTRANSITION FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/transition-15x.log | grep -E "^FAIL|CSSTRANSITION"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/swap > obj/gui-tests/swap.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/swap.log; then echo "SWAP FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/swap.log | grep -E "^FAIL|SWAP"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/telemetry > obj/gui-tests/telemetry.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/telemetry.log; then echo "TELEMETRY FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/telemetry.log | grep -E "^FAIL|TELEMETRY"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/icons > obj/gui-tests/icons.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/icons.log; then echo "ICONS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/icons.log | grep -E "^FAIL|ICONS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/compose > obj/gui-tests/compose.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/compose.log; then echo "COMPOSE FAIL: message sent to a freed object"; status=1; fi; \
	  if grep -q "internal error" obj/gui-tests/compose.log; then echo "COMPOSE FAIL: text system internal error"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/compose.log | grep -E "^FAIL|COMPOSE"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/popover > obj/gui-tests/popover.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/popover.log; then echo "POPOVER FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/popover.log | grep -E "^FAIL|POPOVER"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/tokens > obj/gui-tests/tokens.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/tokens.log; then echo "TOKENS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/tokens.log | grep -E "^FAIL|TOKENS"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/outlets > obj/gui-tests/outlets.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/outlets.log | grep -E "^FAIL|OUTLETS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/roles > obj/gui-tests/roles.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/roles.log; then echo "ROLES FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/roles.log | grep -E "^FAIL|ROLES"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/canvas > obj/gui-tests/canvas.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/canvas.log; then echo "CANVAS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/canvas.log | grep -E "^FAIL|CANVAS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/canvas-drag > obj/gui-tests/canvas-drag.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/canvas-drag.log; then echo "CANVASDRAG FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/canvas-drag.log | grep -E "^FAIL|CANVASDRAG"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/canvas-anchor > obj/gui-tests/canvas-anchor.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/canvas-anchor.log; then echo "CANVASANCHOR FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/canvas-anchor.log | grep -E "^FAIL|CANVASANCHOR"; \
	  timeout 120 scripts/run-headless.sh obj/gui-tests/icon-contexts > obj/gui-tests/icon-contexts.log 2>&1 || status=1; \
	  grep -E "^FAIL|ICONCONTEXTS|Segmentation" obj/gui-tests/icon-contexts.log; \
	  if $(call tr_not_required,ICONCONTEXTS-ADWAITA); then { status=0; timeout 120 scripts/run-headless.sh obj/gui-tests/icon-contexts -GSTheme Adwaita > obj/gui-tests/icon-contexts-adwaita.log 2>&1 || status=1; grep -E "^FAIL|ICONCONTEXTS|Segmentation" obj/gui-tests/icon-contexts-adwaita.log; } 2>&1 | sed "s/^/[not required here: ICONCONTEXTS-ADWAITA] /"; else \
	  timeout 120 scripts/run-headless.sh obj/gui-tests/icon-contexts -GSTheme Adwaita > obj/gui-tests/icon-contexts-adwaita.log 2>&1 || status=1; grep -E "^FAIL|ICONCONTEXTS|Segmentation" obj/gui-tests/icon-contexts-adwaita.log; fi; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/leaf-restyle > obj/gui-tests/leaf-restyle.log 2>&1 || status=1; \
	  grep -E "^FAIL|LEAFRESTYLE|Segmentation" obj/gui-tests/leaf-restyle.log; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/leaf-restyle -GSTheme Adwaita > obj/gui-tests/leaf-restyle-adwaita.log 2>&1 || status=1; \
	  grep -E "^FAIL|LEAFRESTYLE|Segmentation" obj/gui-tests/leaf-restyle-adwaita.log; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/canvas-zoom > obj/gui-tests/canvas-zoom.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/canvas-zoom.log; then echo "CANVASZOOM FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/canvas-zoom.log | grep -E "^FAIL|CANVASZOOM"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/canvas-virtual > obj/gui-tests/canvas-virtual.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/canvas-virtual.log; then echo "CANVASVIRTUAL FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/canvas-virtual.log | grep -E "^FAIL|CANVASVIRTUAL"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/canvas-redraw > obj/gui-tests/canvas-redraw.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/canvas-redraw.log; then echo "CANVASREDRAW FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/canvas-redraw.log | grep -E "^FAIL|CANVASREDRAW"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/focus-ring > obj/gui-tests/focus-ring.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/focus-ring.log; then echo "FOCUSRING FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/focus-ring.log | grep -E "^FAIL|FOCUSRING"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/canvas-fill > obj/gui-tests/canvas-fill.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/canvas-fill.log; then echo "CANVASFILL FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/canvas-fill.log | grep -E "^FAIL|CANVASFILL"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/button-hover > obj/gui-tests/button-hover.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/button-hover.log; then echo "BUTTONHOVER FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/button-hover.log | grep -E "^FAIL|BUTTONHOVER"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/nav-states > obj/gui-tests/nav-states.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/nav-states.log; then echo "NAVSTATES FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/nav-states.log | grep -E "^FAIL|NAVSTATES"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/split-overlay > obj/gui-tests/split-overlay.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/split-overlay.log; then echo "SPLITOVERLAY FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/split-overlay.log | grep -E "^FAIL|SPLITOVERLAY"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/split-autosave > obj/gui-tests/split-autosave.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/split-autosave.log; then echo "SPLITAUTOSAVE FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/split-autosave.log | grep -E "^FAIL|^UNSUPPORTED|SPLITAUTOSAVE"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/split-autosave -GSScaleFactor 2 > obj/gui-tests/split-autosave-2x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/split-autosave-2x.log | grep -E "^FAIL|^UNSUPPORTED|SPLITAUTOSAVE" | sed 's/^/2x: /'; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/paint-effects > obj/gui-tests/paint-effects.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/paint-effects.log; then echo "PAINTEFFECTS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/paint-effects.log | grep -E "^FAIL|PAINTEFFECTS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/pulse-unseen > obj/gui-tests/pulse-unseen.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/pulse-unseen.log; then echo "PULSEUNSEEN FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/pulse-unseen.log | grep -E "^FAIL|PULSEUNSEEN"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/canvas-connector > obj/gui-tests/canvas-connector.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/canvas-connector.log; then echo "CANVASCONNECTOR FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/canvas-connector.log | grep -E "^FAIL|CANVASCONNECTOR"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/hover-states > obj/gui-tests/hover-states.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/hover-states.log; then echo "HOVERSTATES FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/hover-states.log | grep -E "^FAIL|HOVERSTATES"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/transitions > obj/gui-tests/transitions.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/transitions.log; then echo "TRANSITIONS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/transitions.log | grep -E "^FAIL|TRANSITIONS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/flat-press > obj/gui-tests/flat-press.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/flat-press.log; then echo "FLATPRESS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/flat-press.log | grep -E "^FAIL|FLATPRESS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/activating-click > obj/gui-tests/activating-click.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/activating-click.log; then echo "ACTIVATINGCLICK FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/activating-click.log | grep -E "^FAIL|ACTIVATINGCLICK"; \
	  if $(call tr_not_required,RENDERTILES); then { status=0; LD_LIBRARY_PATH=$(CURDIR)/obj:$$LD_LIBRARY_PATH RENDER=obj/trellis-render PNGNEAR=obj/gui-tests/png-near bash Tests/View/render-tiles.sh || status=1; } 2>&1 | sed "s/^/[not required here: RENDERTILES] /"; else \
	  LD_LIBRARY_PATH=$(CURDIR)/obj:$$LD_LIBRARY_PATH RENDER=obj/trellis-render PNGNEAR=obj/gui-tests/png-near bash Tests/View/render-tiles.sh || status=1; \
	  true; fi; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/header > obj/gui-tests/header.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/header.log; then echo "HEADER FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/header.log | grep -E "^FAIL|HEADER"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/toast > obj/gui-tests/toast.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/toast.log; then echo "TOAST FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/toast.log | grep -E "^FAIL|TOAST"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/dialog > obj/gui-tests/dialog.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/dialog.log; then echo "DIALOG FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/dialog.log | grep -E "^FAIL|DIALOG"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/dialog -GSScaleFactor 2 > obj/gui-tests/dialog-2x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/dialog-2x.log | grep -E "^FAIL|DIALOG" | sed 's/^/2x: /'; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/dialog-modal > obj/gui-tests/dialog-modal.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/dialog-modal.log; then echo "DIALOGMODAL FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/dialog-modal.log | grep -E "^FAIL|DIALOGMODAL"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/dialog-focus > obj/gui-tests/dialog-focus.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/dialog-focus.log; then echo "DIALOGFOCUS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/dialog-focus.log | grep -E "^FAIL|DIALOGFOCUS"; \
	  NSZombieEnabled=YES TRSCALE=2 timeout 60 scripts/run-headless.sh obj/gui-tests/dialog-focus > obj/gui-tests/dialog-focus-2x.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/dialog-focus-2x.log; then echo "DIALOGFOCUS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/dialog-focus-2x.log | grep -E "^FAIL|DIALOGFOCUS"; \
	  NSZombieEnabled=YES timeout 90 scripts/run-headless.sh obj/gui-tests/dialog-follow > obj/gui-tests/dialog-follow.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/dialog-follow.log; then echo "DIALOGFOLLOW FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/dialog-follow.log | grep -E "^FAIL|^UNSUPPORTED|DIALOGFOLLOW"; \
	  timeout 90 scripts/run-headless.sh obj/gui-tests/dialog-follow -GSScaleFactor 2 > obj/gui-tests/dialog-follow-2x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/dialog-follow-2x.log | grep -E "^FAIL|^UNSUPPORTED|DIALOGFOLLOW" | sed 's/^/2x: /'; \
	  $(LINT) obj/gui-tests/tokens-bad.trellis --tokens-only > obj/gui-tests/linttokens.log 2>&1; \
	  if [ "$$(grep -c "error \[token\]" obj/gui-tests/linttokens.log)" = 3 ]; then echo "LINTTOKENS OK"; \
	  else echo "LINTTOKENS FAIL"; cat obj/gui-tests/linttokens.log; status=1; fi; \
	  $(LINT) obj/gui-tests/registry-bad.trellis --schema obj/gui-tests/registry-schema.json > obj/gui-tests/lintschema.log 2>&1; \
	  if [ "$$(grep -c -E "error \[(prop|element)\]" obj/gui-tests/lintschema.log)" = 3 ]; then echo "LINTSCHEMA OK"; \
	  else echo "LINTSCHEMA FAIL"; cat obj/gui-tests/lintschema.log; status=1; fi; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/disabled > obj/gui-tests/disabled.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/disabled.log; then echo "DISABLED FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/disabled.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-bar > obj/gui-tests/header-bar.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-bar.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-kinds > obj/gui-tests/header-kinds.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-kinds.log | grep -E "^FAIL|HEADERKINDS"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-overflow > obj/gui-tests/header-overflow.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-overflow.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-narrow > obj/gui-tests/header-narrow.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-narrow.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-toolbar-overflow > obj/gui-tests/header-toolbar-overflow.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-toolbar-overflow.log | grep -E "^FAIL|HEADERTOOLBAR"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-keep-primaries > obj/gui-tests/header-keep-primaries.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-keep-primaries.log | grep -E "^FAIL|HEADERKEEP"; \
	  timeout 180 scripts/run-headless.sh obj/gui-tests/header-search-shrink > obj/gui-tests/header-search-shrink.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-search-shrink.log | grep -E "^FAIL|HEADERSHRINK"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-min-width > obj/gui-tests/header-min-width.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-min-width.log | grep -E "^FAIL|HEADERMINWIDTH"; \
	  TRSCALE=2 timeout 60 scripts/run-headless.sh obj/gui-tests/header-min-width > obj/gui-tests/header-min-width-2x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-min-width-2x.log | grep -E "^FAIL|HEADERMINWIDTH"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-search-overflow > obj/gui-tests/header-search-overflow.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-search-overflow.log | grep -E "^FAIL|HEADERSEARCHMENU"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-search-keys > obj/gui-tests/header-search-keys.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-search-keys.log | grep -E "^FAIL|^UNSUP|HEADERSEARCHKEYS"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-search-keys -GSScaleFactor 2 > obj/gui-tests/header-search-keys-2x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-search-keys-2x.log | grep -E "^FAIL|^UNSUP|HEADERSEARCHKEYS"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-search-keys -GSScaleFactor 1.5 > obj/gui-tests/header-search-keys-15x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-search-keys-15x.log | grep -E "^FAIL|^UNSUP|HEADERSEARCHKEYS"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-presentation > obj/gui-tests/header-presentation.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-presentation.log | grep -E "^FAIL|HEADERPRESENTATION"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-presentation -GSScaleFactor 2 > obj/gui-tests/header-presentation-2x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-presentation-2x.log | grep -E "^FAIL|HEADERPRESENTATION"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-presentation -GSScaleFactor 1.5 > obj/gui-tests/header-presentation-15x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-presentation-15x.log | grep -E "^FAIL|HEADERPRESENTATION"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-overflow-route > obj/gui-tests/header-overflow-route.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-overflow-route.log | grep -E "^FAIL|HEADEROVERFLOWROUTE"; \
	  grep -q '^HEADEROVERFLOWROUTE OK' obj/gui-tests/header-overflow-route.log || status=1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/focus-scroll > obj/gui-tests/focus-scroll.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/focus-scroll.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/surface-style > obj/gui-tests/surface-style.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/surface-style.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/fold-slide > obj/gui-tests/fold-slide.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/fold-slide.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/dialog-transient > obj/gui-tests/dialog-transient.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/dialog-transient.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/toast-overpaint > obj/gui-tests/toast-overpaint.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/toast-overpaint.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/tag-narrow > obj/gui-tests/tag-narrow.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/tag-narrow.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/label-ellipsis > obj/gui-tests/label-ellipsis.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/label-ellipsis.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/icon-colour-change > obj/gui-tests/icon-colour-change.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/icon-colour-change.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/token-controls > obj/gui-tests/token-controls.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/token-controls.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/dynamic-colours > obj/gui-tests/dynamic-colours.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/dynamic-colours.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/placeholder-colour > obj/gui-tests/placeholder-colour.log 2>&1 || status=1; \
	  grep -E "^FAIL|^PLACEHOLDERCOLOUR" obj/gui-tests/placeholder-colour.log; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/icon-roundtrip > obj/gui-tests/icon-roundtrip.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/icon-roundtrip.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/link-decoration > obj/gui-tests/link-decoration.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/link-decoration.log | grep -E "^FAIL|^LINKDECO"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/tone-roles > obj/gui-tests/tone-roles.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/tone-roles.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/dim-contrast > obj/gui-tests/dim-contrast.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/dim-contrast.log | grep -E "^FAIL|DIMCONTRAST"; \
	  bash Tests/Scripts/have-theme.sh; have=$$?; \
	  if [ $$have -eq 0 ]; then \
	    timeout 60 scripts/run-headless.sh obj/gui-tests/dim-contrast -GSTheme Adwaita > obj/gui-tests/dim-contrast-adwaita.log 2>&1 || status=1; \
	    grep -v _NET_WORKAREA obj/gui-tests/dim-contrast-adwaita.log | grep -E "^FAIL|^Adwaita|DIMCONTRAST"; \
	  elif [ $$have -eq 1 ]; then echo "DIMCONTRAST OK (Adwaita run skipped: Adwaita theme not installed)"; \
	  else status=1; fi; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/status-mark > obj/gui-tests/status-mark.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/status-mark.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/role-added-view > obj/gui-tests/role-added-view.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/role-added-view.log | grep -E "^FAIL|ROLEADDED"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/binding-conditions > obj/gui-tests/binding-conditions.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/binding-conditions.log | grep -E "^FAIL|CONDITIONS"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/open-action > obj/gui-tests/open-action.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/open-action.log | grep -E "^FAIL|OPEN-ACTION"; \
	  timeout 90 scripts/run-headless.sh obj/gui-tests/disabled-row > obj/gui-tests/disabled-row.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/disabled-row.log | grep -E "^FAIL|DISABLED-ROW"; \
	  NSZombieEnabled=YES timeout 90 scripts/run-headless.sh obj/gui-tests/list-selection > obj/gui-tests/list-selection.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/list-selection.log; then echo "LIST-SELECTION FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/list-selection.log | grep -E "^FAIL|LIST-SELECTION"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/visible-action > obj/gui-tests/visible-action.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/visible-action.log; then echo "VISIBLE FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/visible-action.log | grep -E "^FAIL|VISIBLE"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/open-menu > obj/gui-tests/open-menu.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/open-menu.log; then echo "OPENMENU FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/open-menu.log | grep -E "^FAIL|OPENMENU"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/size-window > obj/gui-tests/size-window.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/size-window.log; then echo "SIZEWINDOW FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/size-window.log | grep -E "^FAIL|SIZEWINDOW"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/role-prop-layout > obj/gui-tests/role-prop-layout.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/role-prop-layout.log | grep -E "^FAIL|ROLEPROPLAYOUT"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/card-parts > obj/gui-tests/card-parts.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/card-parts.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/pane-sheet > obj/gui-tests/pane-sheet.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/pane-sheet.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/reparent-colours > obj/gui-tests/reparent-colours.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/reparent-colours.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/button-colour-reset > obj/gui-tests/button-colour-reset.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/button-colour-reset.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/roles-parse-once > obj/gui-tests/roles-parse-once.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/roles-parse-once.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/direction > obj/gui-tests/direction.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/direction.log; then echo "DIRECTION FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/direction.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/rtl-mirror > obj/gui-tests/rtl-mirror.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/rtl-mirror.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/placed-notes > obj/gui-tests/placed-notes.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/placed-notes.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/return-documents > obj/gui-tests/return-documents.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/return-documents.log | grep -E "^FAIL|RETURNDOCUMENTS"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/rtl-scroller > obj/gui-tests/rtl-scroller.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/rtl-scroller.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/scroll-pixel-grid > obj/gui-tests/scroll-pixel-grid.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/scroll-pixel-grid.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/whole-pixels > obj/gui-tests/whole-pixels.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/whole-pixels.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/scroll-follow-end > obj/gui-tests/scroll-follow-end.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/scroll-follow-end.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/popup-empty > obj/gui-tests/popup-empty.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/popup-empty.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/popup-arrows > obj/gui-tests/popup-arrows.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/popup-arrows.log | tail -1; \
	  TRSCALE=2 timeout 60 scripts/run-headless.sh obj/gui-tests/popup-arrows > obj/gui-tests/popup-arrows-2x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/popup-arrows-2x.log | tail -1; \
	  timeout 300 scripts/run-headless.sh obj/gui-tests/virtual-bench > obj/gui-tests/vbench.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/vbench.log | tail -3; \
	  if $(call tr_not_required,APPEARANCE); then { status=0; Tests/View/appearance.sh || status=1; } 2>&1 | sed "s/^/[not required here: APPEARANCE] /"; else \
	  Tests/View/appearance.sh || status=1; \
	  true; fi; \
	  if $(call tr_not_required,SCROLLQUERY); then { status=0; Tests/View/scroll-container-query.sh || status=1; } 2>&1 | sed "s/^/[not required here: SCROLLQUERY] /"; else \
	  Tests/View/scroll-container-query.sh || status=1; \
	  true; fi; \
	  if $(call tr_not_required,PREVIEWEXPORT); then { status=0; Tests/View/preview-export.sh || status=1; } 2>&1 | sed "s/^/[not required here: PREVIEWEXPORT] /"; else \
	  Tests/View/preview-export.sh || status=1; \
	  true; fi; \
	  if $(call tr_not_required,HEADLESS-TMPDIR); then { status=0; bash Tests/Scripts/headless-long-tmpdir.sh > obj/gui-tests/headless-tmpdir.log 2>&1 || status=1; grep -E "^FAIL|^     |OK$$" obj/gui-tests/headless-tmpdir.log; } 2>&1 | sed "s/^/[not required here: HEADLESS-TMPDIR] /"; else \
	  bash Tests/Scripts/headless-long-tmpdir.sh > obj/gui-tests/headless-tmpdir.log 2>&1 || status=1; \
	  grep -E "^FAIL|^     |OK$$" obj/gui-tests/headless-tmpdir.log; \
	  true; fi; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/canvas-veil > obj/gui-tests/canvas-veil.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/canvas-veil.log | grep -E "^FAIL|CANVASVEIL"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/label-cache > obj/gui-tests/label-cache.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/label-cache.log | grep -E "^FAIL|LABELCACHE"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/selectable-label > obj/gui-tests/selectable-label.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/selectable-label.log | grep -E "^FAIL|SELECTABLELABEL"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/focus-ring-overlay > obj/gui-tests/focus-ring-overlay.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/focus-ring-overlay.log | grep -E "^FAIL|FOCUSOVERLAY"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/focus-ring-follows > obj/gui-tests/focus-ring-follows.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/focus-ring-follows.log; then echo "FOCUSRINGFOLLOWS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/focus-ring-follows.log | grep -E "^FAIL|FOCUSRINGFOLLOWS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/focus-ring-follows -GSScaleFactor 1.5 > obj/gui-tests/focus-ring-follows-15x.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/focus-ring-follows-15x.log; then echo "FOCUSRINGFOLLOWS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/focus-ring-follows-15x.log | grep -E "^FAIL|FOCUSRINGFOLLOWS"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/table > obj/gui-tests/table.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/table.log | grep -E "^FAIL|TABLE"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/table-fill > obj/gui-tests/table-fill.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/table-fill.log | grep -E "^FAIL|TABLEFILL"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/progress-motion > obj/gui-tests/progress-motion.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/progress-motion.log | grep -E "^FAIL|PROGRESSMOTION"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/escape-steps > obj/gui-tests/escape-steps.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/escape-steps.log | grep -E "^FAIL|ESCAPESTEPS"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/virtual-keys > obj/gui-tests/virtual-keys.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-keys.log | grep -E "^FAIL|VIRTUALKEYS"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/slider-marks > obj/gui-tests/slider-marks.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/slider-marks.log | grep -E "^FAIL|SLIDERMARKS"; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/table-edit > obj/gui-tests/table-edit.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/table-edit.log; then echo "TABLEEDIT FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/table-edit.log | grep -E "^FAIL|TABLEEDIT"; \
	  NSZombieEnabled=YES timeout 120 scripts/run-headless.sh obj/gui-tests/edit-rows > obj/gui-tests/edit-rows.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/edit-rows.log; then echo "EDITROWS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/edit-rows.log | grep -E "^FAIL|EDITROWS"; \
	  NSZombieEnabled=YES timeout 120 scripts/run-headless.sh obj/gui-tests/field-rows > obj/gui-tests/field-rows.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/field-rows.log; then echo "FIELDROWS FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/field-rows.log | grep -E "^FAIL|FIELDROWS"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/editable-label > obj/gui-tests/editable-label.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/editable-label.log | grep -E "^FAIL|EDITABLELABEL"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/notifications > obj/gui-tests/notifications.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/notifications.log | grep -E "^FAIL|NOTIFICATIONS"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/preview > obj/gui-tests/preview.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/preview.log | grep -E "^FAIL|PREVIEW"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/menu-button > obj/gui-tests/menu-button.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/menu-button.log | grep -E "^FAIL|MENUBUTTON"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/popup-narrow > obj/gui-tests/popup-narrow.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/popup-narrow.log | grep -E "^FAIL|POPUPNARROW"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/popup-narrow -GSScaleFactor 2 > obj/gui-tests/popup-narrow-2x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/popup-narrow-2x.log | grep -E "^FAIL|POPUPNARROW"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/rect-in > obj/gui-tests/rect-in.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/rect-in.log | grep -E "^FAIL|RECTIN"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/press-lost > obj/gui-tests/press-lost.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/press-lost.log | grep -E "^FAIL|PRESSLOST"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/menu-edge > obj/gui-tests/menu-edge.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/menu-edge.log | grep -E "^FAIL|MENUEDGE"; \
	  timeout 120 scripts/run-headless.sh obj/gui-tests/textview-leak > obj/gui-tests/textview-leak.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/textview-leak.log | grep -E "^FAIL|TEXTVIEWLEAK"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/rich-text-element > obj/gui-tests/rich-text-element.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/rich-text-element.log | grep -E "^FAIL|RICHTEXTEL"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/rich-text-element -GSTheme Adwaita > obj/gui-tests/rich-text-element-adwaita.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/rich-text-element-adwaita.log | grep -E "^FAIL|RICHTEXTEL"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/scroll-fit > obj/gui-tests/scroll-fit.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/scroll-fit.log | grep -E "^FAIL|SCROLLFIT"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/scroll-fit -GSTheme Adwaita > obj/gui-tests/scroll-fit-adwaita.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/scroll-fit-adwaita.log | grep -E "^FAIL|SCROLLFIT"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/focus-every-control > obj/gui-tests/focus-every-control.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/focus-every-control.log | grep -E "^FAIL|FOCUSALL|Segmentation"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/focus-every-control -GSTheme Adwaita > obj/gui-tests/focus-every-control-adwaita.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/focus-every-control-adwaita.log | grep -E "^FAIL|FOCUSALL|Segmentation"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/template-icon-cache > obj/gui-tests/template-icon-cache.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/template-icon-cache.log | grep -E "^FAIL|ICONCACHE|Segmentation"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/template-icon-cache -GSTheme Adwaita > obj/gui-tests/template-icon-cache-adwaita.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/template-icon-cache-adwaita.log | grep -E "^FAIL|ICONCACHE|Segmentation"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/textarea-paste > obj/gui-tests/textarea-paste.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/textarea-paste.log | grep -E "^FAIL|TAPASTE|Segmentation"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/textarea-paste -GSTheme Adwaita > obj/gui-tests/textarea-paste-adwaita.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/textarea-paste-adwaita.log | grep -E "^FAIL|TAPASTE|Segmentation"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-autosave > obj/gui-tests/header-autosave.log 2>&1 || status=1; \
	  grep -E "^FAIL|HEADERAUTOSAVE|Segmentation" obj/gui-tests/header-autosave.log; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-autosave -GSTheme Adwaita > obj/gui-tests/header-autosave-adwaita.log 2>&1 || status=1; \
	  grep -E "^FAIL|HEADERAUTOSAVE|Segmentation" obj/gui-tests/header-autosave-adwaita.log; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/divider-style > obj/gui-tests/divider-style.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/divider-style.log; then echo "DIVIDERSTYLE FAIL: message sent to a freed object"; status=1; fi; \
	  grep -E "^FAIL|DIVIDERSTYLE|Segmentation" obj/gui-tests/divider-style.log; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/split-grip > obj/gui-tests/split-grip.log 2>&1 || status=1; \
	  grep -E "^FAIL|SPLITGRIP|Segmentation" obj/gui-tests/split-grip.log; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/split-grip -GSTheme Adwaita > obj/gui-tests/split-grip-adwaita.log 2>&1 || status=1; \
	  grep -E "^FAIL|SPLITGRIP|Segmentation" obj/gui-tests/split-grip-adwaita.log; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/launch-focus > obj/gui-tests/launch-focus.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/launch-focus.log | grep -E "^FAIL|LAUNCHFOCUS"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/footprint > obj/gui-tests/footprint.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/footprint.log | grep -E "^FAIL|FOOTPRINT"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/source-lifetime > obj/gui-tests/source-lifetime.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/source-lifetime.log | grep -E "^FAIL|SOURCELIFE"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/hide-show > obj/gui-tests/hide-show.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/hide-show.log | grep -E "^FAIL|HIDESHOW"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/app-properties > obj/gui-tests/app-properties.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/app-properties.log | grep -E "^FAIL|APPPROPERTIES"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/textarea-return > obj/gui-tests/textarea-return.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/textarea-return.log | grep -E "^FAIL|TEXTAREARETURN"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/scroll-border > obj/gui-tests/scroll-border.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/scroll-border.log | grep -E "^FAIL|SCROLLBORDER"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/scroll-border -GSTheme Adwaita > obj/gui-tests/scroll-border-adwaita.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/scroll-border-adwaita.log | grep -E "^FAIL|SCROLLBORDER"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/scroll-overlay > obj/gui-tests/scroll-overlay.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/scroll-overlay.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/virtual-scroller-width > obj/gui-tests/virtual-scroller-width.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-scroller-width.log | tail -1; \
	  NSZombieEnabled=YES timeout 60 scripts/run-headless.sh obj/gui-tests/scroll-rest > obj/gui-tests/scroll-rest.log 2>&1 || status=1; \
	  if grep -q "deallocated instance" obj/gui-tests/scroll-rest.log; then echo "SCROLLREST FAIL: message sent to a freed object"; status=1; fi; \
	  grep -v _NET_WORKAREA obj/gui-tests/scroll-rest.log | grep -E "^FAIL|SCROLLREST"; \
	  timeout 120 scripts/run-headless.sh obj/gui-tests/virtual-autohide-fit > obj/gui-tests/virtual-autohide-fit.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-autohide-fit.log | grep -E "^FAIL|VAUTOHIDE"; \
	  timeout 120 scripts/run-headless.sh obj/gui-tests/virtual-scroller-explicit > obj/gui-tests/virtual-scroller-explicit.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-scroller-explicit.log | grep -E "^FAIL|VSCROLLEXPLICIT"; \
	  timeout 120 scripts/run-headless.sh obj/gui-tests/virtual-autohide-fit -GSScaleFactor 1.25 > obj/gui-tests/virtual-autohide-fit-125x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-autohide-fit-125x.log | grep -E "^FAIL|VAUTOHIDE"; \
	  timeout 120 scripts/run-headless.sh obj/gui-tests/virtual-autohide-fit -GSScaleFactor 1.5 > obj/gui-tests/virtual-autohide-fit-15x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-autohide-fit-15x.log | grep -E "^FAIL|VAUTOHIDE"; \
	  timeout 120 scripts/run-headless.sh obj/gui-tests/virtual-autohide-fit -GSScaleFactor 1.1 > obj/gui-tests/virtual-autohide-fit-11x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-autohide-fit-11x.log | grep -E "^FAIL|VAUTOHIDE"; \
	  timeout 120 scripts/run-headless.sh obj/gui-tests/virtual-autohide-fit -GSScaleFactor 1.33 > obj/gui-tests/virtual-autohide-fit-133x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-autohide-fit-133x.log | grep -E "^FAIL|VAUTOHIDE"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/field-edge-scale > obj/gui-tests/field-edge-scale.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/field-edge-scale.log | grep -E "^FAIL|FIELDEDGE"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/field-edge-scale -GSScaleFactor 1.25 > obj/gui-tests/field-edge-scale-125x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/field-edge-scale-125x.log | grep -E "^FAIL|FIELDEDGE"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/field-edge-scale -GSScaleFactor 1.5 > obj/gui-tests/field-edge-scale-15x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/field-edge-scale-15x.log | grep -E "^FAIL|FIELDEDGE"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/field-edge-scale -GSScaleFactor 2 > obj/gui-tests/field-edge-scale-2x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/field-edge-scale-2x.log | grep -E "^FAIL|FIELDEDGE"; \
	  timeout 120 scripts/run-headless.sh obj/gui-tests/virtual-autohide-fit -GSScaleFactor 1.75 > obj/gui-tests/virtual-autohide-fit-175x.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/virtual-autohide-fit-175x.log | grep -E "^FAIL|VAUTOHIDE"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/split-rtl > obj/gui-tests/split-rtl.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/split-rtl.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-keep-row > obj/gui-tests/header-keep-row.log 2>&1 || status=1; \
	  grep -E "^FAIL|HEADERKEEPROW|Segmentation" obj/gui-tests/header-keep-row.log; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-keep-row -GSScaleFactor 1.5 > obj/gui-tests/header-keep-row-15.log 2>&1 || status=1; \
	  grep -E "^FAIL|HEADERKEEPROW|Segmentation" obj/gui-tests/header-keep-row-15.log; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/header-replace -GSScaleFactor 2 > obj/gui-tests/header-replace.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/header-replace.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/split-edge-line > obj/gui-tests/split-edge-line.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/split-edge-line.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/focus-ring-quiet > obj/gui-tests/focus-ring-quiet.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/focus-ring-quiet.log | tail -1; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/focus-visible > obj/gui-tests/focus-visible.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/focus-visible.log | grep -E "^FAIL|FOCUSVISIBLE"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/keyboard-sweep > obj/gui-tests/keyboard-sweep.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/keyboard-sweep.log | tail -1; \
	  bash Tests/Scripts/have-theme.sh; have=$$?; \
	  if [ $$have -eq 0 ]; then \
	    timeout 60 scripts/run-headless.sh obj/gui-tests/scroll-overlay -GSTheme Adwaita > obj/gui-tests/scroll-overlay-adwaita.log 2>&1 || status=1; \
	    grep -v _NET_WORKAREA obj/gui-tests/scroll-overlay-adwaita.log | tail -1; \
	  elif [ $$have -eq 1 ]; then echo "SCROLLOVERLAY OK (Adwaita run skipped: Adwaita theme not installed)"; \
	  else status=1; fi; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/segmented-frame > obj/gui-tests/segmented-frame.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/segmented-frame.log | grep -E "^FAIL|SEGFRAME"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/segmented-frame -GSTheme Adwaita > obj/gui-tests/segmented-frame-adwaita.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/segmented-frame-adwaita.log | grep -E "^FAIL|SEGFRAME"; \
	  if bash Tests/Scripts/have-theme.sh Gumdrop; then \
	    timeout 60 scripts/run-headless.sh obj/gui-tests/segmented-frame -GSTheme Gumdrop > obj/gui-tests/segmented-frame-gumdrop.log 2>&1 || status=1; \
	    grep -v _NET_WORKAREA obj/gui-tests/segmented-frame-gumdrop.log | grep -E "^FAIL|SEGFRAME"; \
	  else echo "SEGFRAME OK (Gumdrop run skipped: Gumdrop theme not installed)"; fi; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/segmented-height 2>&1 | head -c 20000 > obj/gui-tests/segmented-height.log; \
	  grep -q "SEGHEIGHT OK" obj/gui-tests/segmented-height.log || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/segmented-height.log | grep -E "^FAIL|SEGHEIGHT"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/segmented-height -GSTheme Adwaita 2>&1 | head -c 20000 > obj/gui-tests/segmented-height-adwaita.log; \
	  grep -q "SEGHEIGHT OK" obj/gui-tests/segmented-height-adwaita.log || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/segmented-height-adwaita.log | grep -E "^FAIL|SEGHEIGHT"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/word-keys > obj/gui-tests/word-keys.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/word-keys.log | grep -E "^FAIL|WORDKEYS"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/fallback-recursion > obj/gui-tests/fallback-recursion.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/fallback-recursion.log | grep -E "^FAIL|FALLBACKRECURSION" || { echo "FAIL fallback-recursion: no result line (crashed?)"; status=1; }; \
	  scripts/check-run-headless.sh 4 2 > obj/gui-tests/run-headless.log 2>&1 || status=1; \
	  grep -E "FAIL|check-run-headless" obj/gui-tests/run-headless.log | tail -2; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/textarea-dealloc > obj/gui-tests/textarea-dealloc.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/textarea-dealloc.log | grep -E "^FAIL|TEXTAREADEALLOC"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/tab-view 2>&1 | head -c 20000 > obj/gui-tests/tab-view.log; \
	  grep -q "^TABVIEW OK" obj/gui-tests/tab-view.log || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/tab-view.log | grep -E "^FAIL|^UNSUPPORTED|^TABVIEW"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/tab-view -GSTheme Adwaita 2>&1 | head -c 20000 > obj/gui-tests/tab-view-adwaita.log; \
	  grep -q "^TABVIEW OK" obj/gui-tests/tab-view-adwaita.log || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/tab-view-adwaita.log | grep -E "^FAIL|^UNSUPPORTED|^TABVIEW"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/pack-newer 2>&1 | head -c 20000 > obj/gui-tests/pack-newer.log; \
	  grep -q "^PACKNEWER OK" obj/gui-tests/pack-newer.log || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/pack-newer.log | grep -E "^FAIL|^UNSUPPORTED|^PACKNEWER"; \
	  timeout 120 scripts/run-headless.sh obj/gui-tests/tab-area 2>&1 | head -c 60000 > obj/gui-tests/tab-area.log; \
	  grep -q "^TABAREA OK" obj/gui-tests/tab-area.log || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/tab-area.log | grep -E "^FAIL|^UNSUPPORTED|^TABAREA"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/tab-reorder 2>&1 | head -c 30000 > obj/gui-tests/tab-reorder.log; \
	  grep -q "^TABREORDER OK" obj/gui-tests/tab-reorder.log || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/tab-reorder.log | grep -E "^FAIL|^UNSUPPORTED|^TABREORDER"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/tab-setframe 2>&1 | head -c 20000 > obj/gui-tests/tab-setframe.log; \
	  grep -q "^TABSETFRAME OK" obj/gui-tests/tab-setframe.log || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/tab-setframe.log | grep -E "^FAIL|^UNSUPPORTED|^TABSETFRAME"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/tab-setframe -GSTheme Adwaita 2>&1 | head -c 20000 > obj/gui-tests/tab-setframe-adwaita.log; \
	  grep -q "^TABSETFRAME OK" obj/gui-tests/tab-setframe-adwaita.log || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/tab-setframe-adwaita.log | grep -E "^FAIL|^UNSUPPORTED|^TABSETFRAME"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/tab-parts 2>&1 | head -c 20000 > obj/gui-tests/tab-parts.log; \
	  grep -q "^TABPARTS OK" obj/gui-tests/tab-parts.log || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/tab-parts.log | grep -E "^FAIL|^UNSUPPORTED|^TABPARTS"; \
	  timeout 60 scripts/run-headless.sh obj/gui-tests/tab-parts -GSTheme Adwaita 2>&1 | head -c 20000 > obj/gui-tests/tab-parts-adwaita.log; \
	  grep -q "^TABPARTS OK" obj/gui-tests/tab-parts-adwaita.log || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/tab-parts-adwaita.log | grep -E "^FAIL|^UNSUPPORTED|^TABPARTS"; \
	  timeout 120 scripts/run-headless.sh obj/gui-tests/draw-leaks > obj/gui-tests/draw-leaks.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/draw-leaks.log | grep -E "^FAIL|DRAWLEAKS"; \
	  if $(call tr_not_required,DRAWLEAKS-ADWAITA); then { status=0; timeout 120 scripts/run-headless.sh obj/gui-tests/draw-leaks -GSTheme Adwaita > obj/gui-tests/draw-leaks-adwaita.log 2>&1 || status=1; grep -v _NET_WORKAREA obj/gui-tests/draw-leaks-adwaita.log | grep -E "^FAIL|DRAWLEAKS"; } 2>&1 | sed "s/^/[not required here: DRAWLEAKS-ADWAITA] /"; else \
	  timeout 120 scripts/run-headless.sh obj/gui-tests/draw-leaks -GSTheme Adwaita > obj/gui-tests/draw-leaks-adwaita.log 2>&1 || status=1; \
	  grep -v _NET_WORKAREA obj/gui-tests/draw-leaks-adwaita.log | grep -E "^FAIL|DRAWLEAKS"; \
	  true; fi; \
	  exit $$status
