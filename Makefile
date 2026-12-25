# Public play workers supply EVALFILE at build time. DATAGEN loads it at run time.
FPC ?= fpc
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

# OpenBench play experiment on f7892e1. Keep DATAGEN on its original build.
# Original measured bundle including P-23.
AUDIT_PLAY_FLAGS := -dATOMIC_P01_RFP -dATOMIC_P01_QUIET \
    -dATOMIC_P02_ROOT -dATOMIC_P02_PV -dATOMIC_P02_SECOND -dATOMIC_P02_CUT \
    -dATOMIC_P03_I16 -dATOMIC_P05_NOPATH -dATOMIC_P09_AGE -dATOMIC_P09_QS -dATOMIC_P23_SEECAPTURES

.PHONY: all
all:
ifeq ($(OPENBENCH_DATAGEN),1)
	$(FPC) $(FPC_PLATFORM_FLAGS) -B -Mdelphi -Rintel -O2 -o"$(EXE)" booot_atomic.dpr
else
ifneq ($(strip $(EVALFILE)),)
	$(PYTHON) embed_nnue.py "$(EVALFILE)"
	$(FPC) $(FPC_PLATFORM_FLAGS) -B -Mdelphi -Rintel -O2 -dBOOOT_EMBEDDED_NNUE $(AUDIT_PLAY_FLAGS) -o"$(EXE)" booot_atomic.dpr
else
	$(error OpenBench play requires EVALFILE. Use OPENBENCH_DATAGEN=1 for generic DATAGEN)
endif
endif
