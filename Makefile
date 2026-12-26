# Public play workers supply EVALFILE at build time. DATAGEN loads it at run time.
FPC ?= fpc
# Match OpenBench #24 for play. Use NNUE_I16=0 for wider networks.
NNUE_I16 ?= 1
GUARDED_FLAGS := -dATOMIC_GUARDED_PLAY
ifeq ($(NNUE_I16),1)
GUARDED_FLAGS += -dATOMIC_NNUE_I16
EMBED_FLAGS := --i16
endif
# Magic bitboards are the default. PEXT is microcoded on AMD before Zen 3,
# where it costs a third of the search speed. Both give the same tree.
ifeq ($(PEXT),1)
GUARDED_FLAGS += -dBOOOT_PEXT
endif
PLAY_FLAGS := -dBOOOT_EMBEDDED_NNUE $(GUARDED_FLAGS)
ifeq ($(OS),Windows_NT)
PYTHON ?= python
else
PYTHON ?= python3
endif
EXE ?= $(if $(filter 1,$(OPENBENCH_DATAGEN)),booot_openbench_datagen,booot_atomic)

# Free Pascal may not search the GCC runtime directory on Linux. Keep the
# Windows build unchanged and add the directory only when GCC provides it.
ifneq ($(OS),Windows_NT)
FPC_GCC_CRT := $(shell gcc -print-file-name=crtbeginS.o 2>/dev/null)
ifneq ($(wildcard $(FPC_GCC_CRT)),)
FPC_PLATFORM_FLAGS := -Fl$(dir $(FPC_GCC_CRT))
endif
endif

.PHONY: all
all:
ifeq ($(OPENBENCH_DATAGEN),1)
	$(FPC) $(FPC_PLATFORM_FLAGS) -B -Mdelphi -Rintel -O2 $(GUARDED_FLAGS) -o"$(EXE)" booot_atomic.dpr
else
ifneq ($(strip $(EVALFILE)),)
	$(PYTHON) embed_nnue.py "$(EVALFILE)" $(EMBED_FLAGS)
	$(FPC) $(FPC_PLATFORM_FLAGS) -B -Mdelphi -Rintel -O2 $(PLAY_FLAGS) -o"$(EXE)" booot_atomic.dpr
else
	$(error OpenBench play requires EVALFILE. Use OPENBENCH_DATAGEN=1 for generic DATAGEN)
endif
endif

# Units go to a private folder so that a checked build never mixes with -O2.
# Overflow checks stay off because hashing and seeding rely on wraparound.
DEBUG_UNITS ?= debug_units
.PHONY: debug
debug:
ifeq ($(strip $(EVALFILE)),)
	$(error The debug build requires EVALFILE)
endif
	$(PYTHON) -c "import os; os.makedirs('$(DEBUG_UNITS)', exist_ok=True)"
	$(PYTHON) embed_nnue.py "$(EVALFILE)" $(EMBED_FLAGS)
	$(FPC) $(FPC_PLATFORM_FLAGS) -B -Mdelphi -Rintel -O1 -gl -Cr -Sa $(PLAY_FLAGS) -FU"$(DEBUG_UNITS)" -o"$(EXE)" booot_atomic.dpr

# Compile the Pascal tests with the defines of the release, not without any.
.PHONY: test
test:
ifeq ($(strip $(EVALFILE)),)
	$(error The Pascal tests require EVALFILE)
endif
	$(PYTHON) tests/run_pascal.py "$(EVALFILE)" --fpc "$(FPC)" --flags="$(GUARDED_FLAGS)"
